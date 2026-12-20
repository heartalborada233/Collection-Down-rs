use futures_util::FutureExt;
use reqwest::header::{HeaderMap, HeaderValue, REFERER};
use std::{
    collections::HashSet,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{sync::watch, task::JoinHandle};

use super::{
    resource::video::{VideoCache, VideoSource},
    settings::Settings,
};
use crate::{
    bili::{core::BiliSimpleClient, transport::CHROME160_UA},
    downloader::{
        DownloadError, DownloadFormat, DownloadProgress, DownloadRequest, DownloadResult,
        Downloader,
    },
};

pub enum Phase {
    Waiting,
    Paused,
    Cancelled,
    Exporting,
    Running {
        progress: watch::Receiver<DownloadProgress>,
        task: JoinHandle<DownloadResult>,
    },
    Done,
    Skipped,
    Failed(String),
}

pub struct Job {
    pub request: DownloadRequest,
    pub(crate) source: Option<VideoSource>,
    pub phase: Phase,
    pub bytes: DownloadProgress,
    pub speed: f64,
    sample: (Instant, u64),
    #[cfg(feature = "gui")]
    pub(crate) checkpoint: crate::downloader::Checkpoint,
}

impl Job {
    pub(crate) fn new(request: DownloadRequest, source: Option<VideoSource>) -> Self {
        Self {
            request,
            source,
            phase: Phase::Waiting,
            bytes: DownloadProgress::default(),
            speed: 0.,
            sample: (Instant::now(), 0),
            #[cfg(feature = "gui")]
            checkpoint: Default::default(),
        }
    }

    pub fn active(&self) -> bool {
        matches!(
            self.phase,
            Phase::Waiting | Phase::Running { .. } | Phase::Exporting
        )
    }

    pub fn fraction(&self) -> f64 {
        match self.phase {
            Phase::Done | Phase::Skipped => 1.,
            _ if let Some(render) = self.bytes.render => {
                0.2 + 0.8 * f64::from(render.written) / f64::from(render.total.max(1))
            }
            _ if self.bytes.total > 0 => {
                let transfer = (self.bytes.written as f64 / self.bytes.total as f64).min(1.);
                if self.request.format == DownloadFormat::SvgaToApng {
                    transfer * 0.2
                } else {
                    transfer
                }
            }
            _ => 0.,
        }
    }

    pub(crate) fn start(
        &mut self,
        worker: Downloader,
        client: BiliSimpleClient,
        cache: Arc<VideoCache>,
        overwrite: bool,
    ) {
        #[cfg(feature = "gui")]
        let worker = worker.with_checkpoint(self.checkpoint.clone());
        let (tx, progress) = watch::channel(DownloadProgress::default());
        let request = self.request.clone();
        let source = self.source.clone();
        let task = tokio::spawn(async move {
            if let Some(source) = source {
                if !overwrite && request.destination.exists() {
                    return Err(DownloadError::AlreadyExists(request.destination));
                }
                cache.download(&client, source, request, worker, tx).await
            } else {
                worker.download_with_progress(request, tx).await
            }
        });
        self.sample = (Instant::now(), 0);
        self.phase = Phase::Running { progress, task };
    }

    pub(crate) fn poll(&mut self) {
        let Phase::Running { progress, task } = &mut self.phase else {
            return;
        };
        self.bytes = *progress.borrow_and_update();
        let elapsed = self.sample.0.elapsed().as_secs_f64();
        if self.bytes.render.is_some() {
            self.speed = 0.;
        } else if elapsed >= 0.5 {
            let network = self.bytes.written.saturating_sub(self.bytes.resumed);
            self.speed = network.saturating_sub(self.sample.1) as f64 / elapsed;
            self.sample = (Instant::now(), network);
        }
        if let Some(result) = task.now_or_never() {
            self.finish(result.unwrap_or_else(|e| Err(DownloadError::Join(e))));
        }
    }

    pub(crate) fn finish(&mut self, result: DownloadResult) {
        self.speed = 0.;
        self.phase = match result {
            Ok(summary) => {
                self.bytes = DownloadProgress {
                    total: summary.total_bytes,
                    written: summary.total_bytes,
                    resumed: summary.resumed_bytes,
                    render: None,
                };
                Phase::Done
            }
            Err(DownloadError::AlreadyExists(path)) if path.is_file() => Phase::Skipped,
            Err(e) => Phase::Failed(message(e)),
        };
    }
}

fn message(error: DownloadError) -> String {
    match error {
        DownloadError::HttpStatus { status, .. } => {
            format!("HTTP {status} · 请重试，若链接过期请重新获取详情")
        }
        DownloadError::Request(e) if e.is_timeout() => "连接或读取超时".into(),
        DownloadError::Request(e) => e.without_url().to_string(),
        DownloadError::Io { source, .. } => format!("文件读写失败 · {source}"),
        DownloadError::InvalidRangeResponse { details, .. } => format!("分片响应异常 · {details}"),
        DownloadError::AlreadyExists(_) => "目标路径已被目录占用".into(),
        other => other
            .to_string()
            .split('?')
            .next()
            .unwrap_or_default()
            .into(),
    }
}

pub struct Queue {
    pub(crate) client: reqwest::Client,
    pub(crate) videos: Arc<VideoCache>,
    pub jobs: Vec<Job>,
}

impl Queue {
    pub fn new() -> Result<Self, reqwest::Error> {
        let mut headers = HeaderMap::new();
        headers.insert(
            REFERER,
            HeaderValue::from_static("https://www.bilibili.com/"),
        );
        let client = crate::http_builder()
            .user_agent(CHROME160_UA)
            .default_headers(headers)
            .connect_timeout(Duration::from_secs(15))
            .read_timeout(Duration::from_secs(30))
            .build()?;
        Ok(Self {
            client,
            videos: Arc::default(),
            jobs: vec![],
        })
    }

    pub fn enqueue(&mut self, files: Vec<(DownloadRequest, Option<VideoSource>)>) -> usize {
        let mut busy: HashSet<_> = self
            .jobs
            .iter()
            .filter(|job| job.active())
            .map(|job| job.request.destination.clone())
            .collect();
        let before = self.jobs.len();
        for (request, source) in files {
            if busy.insert(request.destination.clone()) {
                self.jobs.push(Job::new(request, source));
            }
        }
        self.jobs.len() - before
    }

    pub fn retry(&mut self, selected: Option<usize>) -> usize {
        let mut busy: HashSet<_> = self
            .jobs
            .iter()
            .filter(|job| job.active())
            .map(|job| job.request.destination.clone())
            .collect();
        let mut count = 0;
        for (index, job) in self.jobs.iter_mut().enumerate().rev() {
            if selected.is_none_or(|i| i == index)
                && matches!(job.phase, Phase::Failed(_))
                && busy.insert(job.request.destination.clone())
            {
                *job = Job::new(job.request.clone(), job.source.clone());
                count += 1;
            }
        }
        if count != 0 {
            self.videos = Arc::default();
        }
        count
    }

    pub fn tick(&mut self, settings: &Settings, client: &BiliSimpleClient) {
        for job in &mut self.jobs {
            job.poll();
        }
        self.schedule(settings, client);
    }

    pub(crate) fn schedule(&mut self, settings: &Settings, client: &BiliSimpleClient) {
        let running = self
            .jobs
            .iter()
            .filter(|job| matches!(job.phase, Phase::Running { .. }))
            .count();
        let free = settings.concurrent_files.saturating_sub(running);
        if free == 0 {
            return;
        }
        let mut worker = None;
        for job in self
            .jobs
            .iter_mut()
            .filter(|job| matches!(job.phase, Phase::Waiting))
            .take(free)
        {
            let downloader = worker.get_or_insert_with(|| {
                Downloader::with_client(self.client.clone(), settings.config())
            });
            job.start(
                downloader.clone(),
                client.clone(),
                self.videos.clone(),
                settings.overwrite,
            );
        }
    }

    pub fn pending(&self) -> usize {
        self.jobs.iter().filter(|job| job.active()).count()
    }
    pub fn failed(&self) -> usize {
        self.jobs
            .iter()
            .filter(|job| matches!(job.phase, Phase::Failed(_)))
            .count()
    }
}
