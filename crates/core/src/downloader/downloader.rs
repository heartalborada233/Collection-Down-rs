use std::{io::SeekFrom, path::Path, sync::Arc, time::Duration};

use reqwest::{
    StatusCode,
    header::{
        ACCEPT_ENCODING, CONTENT_LENGTH, CONTENT_RANGE, ETAG, IF_RANGE, LAST_MODIFIED, RANGE,
    },
};
use tokio::{
    fs::{File, OpenOptions},
    io::{AsyncSeekExt, AsyncWriteExt},
    sync::{Mutex, OwnedSemaphorePermit, Semaphore, watch},
    task::JoinSet,
};
use url::Url;

use super::{
    config::DownloadConfig,
    error::DownloadError,
    meta::{
        DownloadMeta, FileState, META_SAVE_INTERVAL, chunks_valid, metadata_matches, read_metadata,
        remove_if_exists, save_state, sidecar,
    },
    protocol::{Probe, header_to_string, parse_content_range, parse_unsatisfied_total},
    request::{DownloadFormat, DownloadRequest},
    result::{DownloadResult, DownloadSummary},
};

#[derive(Clone, Copy, Debug)]
pub struct RenderProgress {
    pub written: u32,
    pub total: u32,
}

/// 仅保留最新快照，不为每个网络块排队，也不把续传字节计入实时速度。
#[derive(Clone, Copy, Debug, Default)]
pub struct DownloadProgress {
    pub total: u64,
    pub written: u64,
    pub resumed: u64,
    pub render: Option<RenderProgress>,
}

// A GUI job owns one handle. When its task is aborted, the ranged
// downloader leaves its last consistent chunk map here for a final flush.
#[cfg(feature = "gui")]
#[derive(Clone, Default)]
pub(crate) struct Checkpoint(Arc<std::sync::Mutex<Option<Arc<Mutex<FileState>>>>>);

#[cfg(feature = "gui")]
impl Checkpoint {
    pub(crate) async fn flush(&self) -> Result<(), DownloadError> {
        let pending = self.0.lock().unwrap().take();
        if let Some(state) = pending {
            let mut guard = state.lock().await;
            save_state(&mut guard).await?;
        }
        Ok(())
    }
}

#[derive(Clone)]
pub struct Downloader {
    #[cfg(feature = "gui")]
    checkpoint: Option<Checkpoint>,
    client: reqwest::Client,
    config: DownloadConfig,
    file_slots: Arc<Semaphore>,
    progress: Option<watch::Sender<DownloadProgress>>,
}

impl Downloader {
    pub fn new(config: DownloadConfig) -> Result<Self, DownloadError> {
        let client = crate::http_builder()
            .user_agent(concat!("collection-down-rs/", env!("CARGO_PKG_VERSION")))
            .build()?;

        Ok(Self::with_client(client, config))
    }

    pub fn with_client(client: reqwest::Client, config: DownloadConfig) -> Self {
        let file_slots = Arc::new(Semaphore::new(config.max_concurrent_files.max(1)));

        Self {
            client,
            config,
            file_slots,
            progress: None,
            #[cfg(feature = "gui")]
            checkpoint: None,
        }
    }

    #[cfg(feature = "gui")]
    pub(crate) fn with_checkpoint(mut self, checkpoint: Checkpoint) -> Self {
        self.checkpoint = Some(checkpoint);
        self
    }

    pub async fn download_with_progress(
        &self,
        request: DownloadRequest,
        progress: watch::Sender<DownloadProgress>,
    ) -> DownloadResult {
        let mut worker = self.clone();
        worker.progress = Some(progress);
        worker.download(request).await
    }

    fn start_progress(&self, total: u64, resumed: u64) {
        if let Some(tx) = &self.progress {
            tx.send_replace(DownloadProgress {
                total,
                written: resumed,
                resumed,
                render: None,
            });
        }
    }

    fn advance(&self, bytes: usize) {
        if let Some(tx) = &self.progress {
            tx.send_modify(|p| p.written += bytes as u64);
        }
    }

    pub async fn download(&self, mut request: DownloadRequest) -> DownloadResult {
        let _slot = self.acquire_file_slot().await?;
        let mut mirrors = std::mem::take(&mut request.mirrors).into_iter();
        loop {
            match self.download_inner(&request).await {
                Err(error) if error.can_try_mirror() => {
                    let Some(url) = mirrors.next() else {
                        return Err(error);
                    };
                    // 每个地址独立探测和校验断点，不能把不同来源的分片拼在一起。
                    request.url = url;
                    self.start_progress(0, 0);
                }
                result => return result,
            }
        }
    }

    /// 并发执行多个下载请求；返回顺序与输入顺序一致。
    pub async fn download_all(&self, requests: Vec<DownloadRequest>) -> Vec<DownloadResult> {
        let count = requests.len();
        let mut tasks = JoinSet::new();

        for (index, request) in requests.into_iter().enumerate() {
            let downloader = self.clone();
            tasks.spawn(async move { (index, downloader.download(request).await) });
        }

        let mut results: Vec<Option<DownloadResult>> = (0..count).map(|_| None).collect();
        let mut join_error = None;

        while let Some(result) = tasks.join_next().await {
            match result {
                Ok((index, download_result)) => {
                    results[index] = Some(download_result);
                }
                Err(error) => {
                    join_error = Some(error.to_string());
                }
            }
        }

        let fallback = join_error.unwrap_or_else(|| "download task ended unexpectedly".into());
        results
            .into_iter()
            .map(|result| {
                result.unwrap_or_else(|| {
                    Err(DownloadError::Other(format!(
                        "download task terminated unexpectedly: {fallback}"
                    )))
                })
            })
            .collect()
    }

    async fn acquire_file_slot(&self) -> Result<OwnedSemaphorePermit, DownloadError> {
        self.file_slots
            .clone()
            .acquire_owned()
            .await
            .map_err(|_| DownloadError::SemaphoreClosed)
    }

    async fn download_inner(&self, request: &DownloadRequest) -> DownloadResult {
        let url = Url::parse(&request.url)?;
        if !matches!(url.scheme(), "http" | "https") {
            return Err(DownloadError::UnsupportedScheme(url.scheme().to_owned()));
        }

        let destination = request.destination.clone();
        if let Some(parent) = destination.parent()
            && !parent.as_os_str().is_empty()
        {
            tokio::fs::create_dir_all(parent)
                .await
                .map_err(|error| DownloadError::io(parent, error))?;
        }

        // 覆盖时保留旧文件，直到新文件已经完整写入再通过 rename 替换。
        if destination.exists() && !self.config.overwrite {
            return Err(DownloadError::AlreadyExists(destination));
        }

        let part_path = sidecar(&destination, ".part");
        let meta_path = sidecar(&destination, ".part.json");
        let mut attempt = 0;
        let probe = loop {
            match self.probe(&url).await {
                Ok(probe) => break probe,
                Err(error) if attempt < self.config.max_retries && error.is_retryable() => {
                    tokio::time::sleep(self.retry_delay(attempt)).await;
                    attempt += 1;
                }
                Err(error) => return Err(error),
            }
        };

        let total_bytes = probe.total_size;
        if request.format == DownloadFormat::SvgaToApng
            && total_bytes > crate::svga::MAX_INPUT as u64
        {
            return Err(crate::svga::Error::Limit("源文件过大").into());
        }
        let resumed_bytes = if total_bytes == 0 {
            File::create(&part_path)
                .await
                .map_err(|error| DownloadError::io(&part_path, error))?;
            0
        } else if probe.supports_ranges {
            self.download_ranged(&url, &part_path, &meta_path, probe)
                .await?
        } else {
            self.download_single_stream(&url, &part_path, &meta_path, probe)
                .await?;
            0
        };

        // .part 一直保留服务器原始字节，只有成功导出的完整文件才能进入目标路径。
        let result = match request.format {
            DownloadFormat::Original | DownloadFormat::LottieJson => {
                if request.format == DownloadFormat::LottieJson {
                    super::export::lottie_note(&destination).await?;
                }
                tokio::fs::rename(&part_path, &destination)
                    .await
                    .map_err(|error| DownloadError::io(&destination, error))?;
                Ok(())
            }
            DownloadFormat::SvgaToApng => {
                let result = super::export::svga(
                    &part_path,
                    &destination,
                    self.config.overwrite,
                    self.progress.clone(),
                )
                .await;
                // 损坏的源文件不能在重试时当作已完成的分片复用。
                let _ = remove_if_exists(&part_path).await;
                result
            }
        };
        let _ = remove_if_exists(&meta_path).await;
        let _ = remove_if_exists(&meta_path.with_extension("tmp")).await;
        result?;
        Ok(DownloadSummary {
            destination,
            total_bytes,
            resumed_bytes,
        })
    }

    async fn probe(&self, url: &Url) -> Result<Probe, DownloadError> {
        let response = self
            .client
            .get(url.clone())
            .header(ACCEPT_ENCODING, "identity")
            .header(RANGE, "bytes=0-0")
            .send()
            .await?;

        let status = response.status();
        let etag = header_to_string(response.headers(), ETAG);
        let last_modified = header_to_string(response.headers(), LAST_MODIFIED);

        if status == StatusCode::PARTIAL_CONTENT {
            let content_range = response
                .headers()
                .get(CONTENT_RANGE)
                .and_then(|value| value.to_str().ok());

            let Some((_, _, total)) = content_range.and_then(parse_content_range) else {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "missing or invalid Content-Range during probe".into(),
                });
            };

            return Ok(Probe {
                total_size: total,
                supports_ranges: true,
                etag,
                last_modified,
            });
        }

        if status == StatusCode::RANGE_NOT_SATISFIABLE {
            let content_range = response
                .headers()
                .get(CONTENT_RANGE)
                .and_then(|value| value.to_str().ok());

            let Some(total) = content_range.and_then(parse_unsatisfied_total) else {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "missing or invalid Content-Range on HTTP 416".into(),
                });
            };

            return Ok(Probe {
                total_size: total,
                supports_ranges: true,
                etag,
                last_modified,
            });
        }

        if status.is_success() {
            let total_size = response
                .headers()
                .get(CONTENT_LENGTH)
                .and_then(|value| value.to_str().ok())
                .and_then(|value| value.trim().parse::<u64>().ok())
                .ok_or_else(|| DownloadError::MissingContentLength {
                    url: url.to_string(),
                })?;

            return Ok(Probe {
                total_size,
                supports_ranges: false,
                etag,
                last_modified,
            });
        }

        Err(DownloadError::HttpStatus {
            status: status.as_u16(),
            url: url.to_string(),
        })
    }

    async fn download_ranged(
        &self,
        url: &Url,
        part_path: &Path,
        meta_path: &Path,
        probe: Probe,
    ) -> Result<u64, DownloadError> {
        let mut existing_meta = None;
        let mut resumed_bytes = 0;

        if part_path.exists()
            && let Some(meta) = read_metadata(meta_path).await?
            && metadata_matches(&meta, url, &probe)
            && chunks_valid(&meta)
        {
            let file_len = tokio::fs::metadata(part_path)
                .await
                .map_err(|error| DownloadError::io(part_path, error))?
                .len();
            let required_len = meta
                .chunks
                .iter()
                .map(|chunk| chunk.start + chunk.downloaded)
                .max()
                .unwrap_or(0);

            if file_len >= required_len {
                resumed_bytes = meta.chunks.iter().map(|chunk| chunk.downloaded).sum();
                existing_meta = Some(meta);
            }
        }

        self.start_progress(probe.total_size, resumed_bytes);
        let resume = existing_meta.is_some();
        let meta =
            existing_meta.unwrap_or_else(|| DownloadMeta::new(url, &probe, self.config.chunk_size));

        if !resume {
            let _ = remove_if_exists(meta_path).await;
        }

        let file = OpenOptions::new()
            .create(true)
            .read(true)
            .write(true)
            .truncate(!resume)
            .open(part_path)
            .await
            .map_err(|error| DownloadError::io(part_path, error))?;

        file.set_len(probe.total_size)
            .await
            .map_err(|error| DownloadError::io(part_path, error))?;

        let pending: Vec<usize> = meta
            .chunks
            .iter()
            .enumerate()
            .filter_map(|(index, chunk)| {
                (chunk.downloaded < chunk.end - chunk.start).then_some(index)
            })
            .collect();

        let state = Arc::new(Mutex::new(FileState {
            file,
            meta,
            meta_path: meta_path.to_path_buf(),
            part_path: part_path.to_path_buf(),
            bytes_since_save: 0,
        }));

        #[cfg(feature = "gui")]
        if let Some(pause) = &self.checkpoint {
            *pause.0.lock().unwrap() = Some(state.clone());
        }

        let if_range = probe
            .etag
            .as_ref()
            .filter(|value| !value.starts_with("W/"))
            .cloned()
            .or_else(|| probe.last_modified.clone());

        let chunk_slots = Arc::new(Semaphore::new(self.config.connections_per_file.max(1)));
        let mut tasks = JoinSet::new();
        let mut first_error = None;

        for index in pending {
            let permit = chunk_slots
                .clone()
                .acquire_owned()
                .await
                .map_err(|_| DownloadError::SemaphoreClosed)?;

            let downloader = self.clone();
            let url = url.clone();
            let state = Arc::clone(&state);
            let if_range = if_range.clone();

            tasks.spawn(async move {
                let _permit = permit;
                download_chunk(downloader, url, state, index, if_range).await
            });
        }

        while let Some(result) = tasks.join_next().await {
            match result {
                Ok(Ok(())) => {}
                Ok(Err(error)) => {
                    if first_error.is_none() {
                        first_error = Some(error);
                    }
                }
                Err(error) => {
                    if first_error.is_none() {
                        first_error = Some(DownloadError::Join(error));
                    }
                }
            }
        }

        #[cfg(feature = "gui")]
        if let Some(pause) = &self.checkpoint {
            pause.0.lock().unwrap().take();
        }
        let state = Arc::try_unwrap(state).map_err(|_| {
            DownloadError::Other("download state is still referenced by a task".into())
        })?;
        let mut state = state.into_inner();

        save_state(&mut state).await?;

        if let Some(error) = first_error {
            return Err(error);
        }

        if state
            .meta
            .chunks
            .iter()
            .any(|chunk| chunk.downloaded != chunk.end - chunk.start)
        {
            return Err(DownloadError::IncompleteBody {
                url: url.to_string(),
            });
        }

        state
            .file
            .flush()
            .await
            .map_err(|error| DownloadError::io(&state.part_path, error))?;

        Ok(resumed_bytes)
    }

    async fn download_single_stream(
        &self,
        url: &Url,
        part_path: &Path,
        meta_path: &Path,
        probe: Probe,
    ) -> Result<(), DownloadError> {
        let _ = remove_if_exists(meta_path).await;
        let mut attempt = 0u32;

        loop {
            match self
                .single_stream_once(url, part_path, probe.total_size)
                .await
            {
                Ok(()) => break,
                Err(error) if attempt < self.config.max_retries && error.is_retryable() => {
                    tokio::time::sleep(self.retry_delay(attempt)).await;
                    attempt += 1;
                }
                Err(error) => return Err(error),
            }
        }

        Ok(())
    }

    async fn single_stream_once(
        &self,
        url: &Url,
        part_path: &Path,
        expected_size: u64,
    ) -> Result<(), DownloadError> {
        self.start_progress(expected_size, 0);
        let mut response = self
            .client
            .get(url.clone())
            .header(ACCEPT_ENCODING, "identity")
            .send()
            .await?;

        let status = response.status();
        if !status.is_success() {
            return Err(DownloadError::HttpStatus {
                status: status.as_u16(),
                url: url.to_string(),
            });
        }

        let mut file = File::create(part_path)
            .await
            .map_err(|error| DownloadError::io(part_path, error))?;
        let mut written = 0u64;

        while let Some(bytes) = response.chunk().await? {
            if bytes.is_empty() {
                continue;
            }

            written += bytes.len() as u64;
            if written > expected_size {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "response body is larger than Content-Length".into(),
                });
            }

            file.write_all(&bytes)
                .await
                .map_err(|error| DownloadError::io(part_path, error))?;
            self.advance(bytes.len());
        }

        file.flush()
            .await
            .map_err(|error| DownloadError::io(part_path, error))?;

        if written != expected_size {
            return Err(DownloadError::IncompleteBody {
                url: url.to_string(),
            });
        }

        Ok(())
    }

    fn retry_delay(&self, attempt: u32) -> Duration {
        self.config
            .retry_base_delay
            .saturating_mul(1u32 << attempt.min(16))
    }
}

async fn download_chunk(
    downloader: Downloader,
    url: Url,
    state: Arc<Mutex<FileState>>,
    index: usize,
    if_range: Option<String>,
) -> Result<(), DownloadError> {
    let mut attempt = 0u32;

    loop {
        match downloader
            .try_download_chunk(&url, &state, index, if_range.as_deref())
            .await
        {
            Ok(()) => return Ok(()),
            Err(error) if attempt < downloader.config.max_retries && error.is_retryable() => {
                {
                    let mut guard = state.lock().await;
                    save_state(&mut guard).await?;
                }
                tokio::time::sleep(downloader.retry_delay(attempt)).await;
                attempt += 1;
            }
            Err(error) => return Err(error),
        }
    }
}

impl Downloader {
    async fn try_download_chunk(
        &self,
        url: &Url,
        state: &Arc<Mutex<FileState>>,
        index: usize,
        if_range: Option<&str>,
    ) -> Result<(), DownloadError> {
        let (start, end, total_size) = {
            let guard = state.lock().await;
            let chunk = guard
                .meta
                .chunks
                .get(index)
                .ok_or_else(|| DownloadError::Other(format!("invalid chunk index: {index}")))?;
            let length = chunk.end - chunk.start;

            if chunk.downloaded >= length {
                return Ok(());
            }

            (
                chunk.start + chunk.downloaded,
                chunk.end - 1,
                guard.meta.total_size,
            )
        };

        let mut request = self
            .client
            .get(url.clone())
            .header(ACCEPT_ENCODING, "identity")
            .header(RANGE, format!("bytes={start}-{end}"));

        if let Some(validator) = if_range {
            request = request.header(IF_RANGE, validator);
        }

        let mut response = request.send().await?;
        let status = response.status();

        let response_end = if status == StatusCode::PARTIAL_CONTENT {
            let content_range = response
                .headers()
                .get(CONTENT_RANGE)
                .and_then(|value| value.to_str().ok());

            let Some((range_start, range_end, range_total)) =
                content_range.and_then(parse_content_range)
            else {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "missing or invalid Content-Range".into(),
                });
            };

            if range_start != start || range_end > end || range_total != total_size {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: format!(
                        "expected bytes {start}-{end}/{total_size}, got {content_range_text}",
                        content_range_text = content_range.unwrap_or("missing")
                    ),
                });
            }

            range_end
        } else if status == StatusCode::OK {
            if if_range.is_some() {
                return Err(DownloadError::RemoteChanged {
                    url: url.to_string(),
                });
            }
            return Err(DownloadError::RangeNotSupported {
                url: url.to_string(),
            });
        } else if status == StatusCode::RANGE_NOT_SATISFIABLE {
            return Err(DownloadError::InvalidRangeResponse {
                url: url.to_string(),
                details: format!("HTTP 416 for bytes={start}-{end}"),
            });
        } else {
            return Err(DownloadError::HttpStatus {
                status: status.as_u16(),
                url: url.to_string(),
            });
        };

        let mut received = 0u64;
        let response_len = response_end - start + 1;

        while let Some(bytes) = response.chunk().await? {
            if bytes.is_empty() {
                continue;
            }

            received += bytes.len() as u64;
            if received > response_len {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "response body exceeded Content-Range".into(),
                });
            }

            let mut guard = state.lock().await;
            let part_path = guard.part_path.clone();
            let (offset, remaining) = {
                let chunk = &guard.meta.chunks[index];
                (
                    chunk.start + chunk.downloaded,
                    (chunk.end - chunk.start) - chunk.downloaded,
                )
            };

            if bytes.len() as u64 > remaining {
                return Err(DownloadError::InvalidRangeResponse {
                    url: url.to_string(),
                    details: "response body exceeded the requested range".into(),
                });
            }

            guard
                .file
                .seek(SeekFrom::Start(offset))
                .await
                .map_err(|error| DownloadError::io(&part_path, error))?;
            guard
                .file
                .write_all(&bytes)
                .await
                .map_err(|error| DownloadError::io(&part_path, error))?;

            let chunk = &mut guard.meta.chunks[index];
            chunk.downloaded += bytes.len() as u64;
            guard.bytes_since_save += bytes.len() as u64;
            self.advance(bytes.len());

            if guard.bytes_since_save >= META_SAVE_INTERVAL {
                save_state(&mut guard).await?;
            }
        }

        let mut guard = state.lock().await;
        let complete = {
            let chunk = &guard.meta.chunks[index];
            chunk.downloaded == chunk.end - chunk.start
        };

        if !complete {
            return Err(DownloadError::IncompleteBody {
                url: url.to_string(),
            });
        }

        save_state(&mut guard).await?;
        Ok(())
    }
}
