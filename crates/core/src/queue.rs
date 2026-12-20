//! Durable queue shared by the desktop frontend and the Android service.
//! SQLite stores identity and transitions. Byte offsets belong to the downloader's sidecars.
use crate::{
    bili::core::BiliSimpleClient,
    downloader::{DownloadRequest, meta::sidecar},
    resource::video::VideoSource,
    settings::Settings,
    task::{Job, Phase, Queue},
};
use anyhow::{Result, ensure};
use rusqlite::{Connection, params};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashSet,
    path::Path,
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Serialize, Deserialize, Debug)]
struct Record {
    request: DownloadRequest,
    source: Option<VideoSource>,
    relative: String,
    tree: String,
    overwrite: bool,
    created: u64,
    state: String,
    uri: String,
    error: String,
    total: u64,
    written: u64,
}

#[derive(Clone, Serialize, Debug, PartialEq)]
pub struct Snapshot {
    pub id: i64,
    pub path: String,
    pub relative: String,
    pub uri: String,
    pub state: String,
    pub error: String,
    pub created: u64,
    pub speed: u64,
    pub total: u64,
    pub written: u64,
    pub frame: u32,
    pub frames: u32,
    pub fraction: f64,
}

#[derive(Serialize)]
pub struct Export {
    pub id: i64,
    pub path: String,
    pub relative: String,
    pub tree: String,
    pub overwrite: bool,
    pub lottie: bool,
}

fn state(job: &Job) -> &'static str {
    match job.phase {
        Phase::Waiting => "waiting",
        Phase::Running { .. } if job.bytes.render.is_some() => "rendering",
        Phase::Running { .. } => "running",
        Phase::Exporting => "exporting",
        Phase::Done => "done",
        Phase::Failed(_) => "failed",
        Phase::Skipped => "skipped",
        Phase::Paused => "paused",
        Phase::Cancelled => "cancelled",
    }
}

struct Entry {
    id: i64,
    record: Record,
    job: Job,
    // Check the public destination again after every process restart.
    checked: bool,
}

impl Entry {
    fn restore(id: i64, record: Record, mobile: bool) -> Self {
        let mut job = Job::new(record.request.clone(), record.source.clone());
        job.phase = match record.state.as_str() {
            "done" => Phase::Done,
            "skipped" => Phase::Skipped,
            "failed" => Phase::Failed(record.error.clone()),
            "cancelled" => Phase::Cancelled,
            "paused" => Phase::Paused,
            "exporting" if mobile && record.request.destination.is_file() => Phase::Exporting,
            _ => Phase::Waiting,
        };
        job.bytes.total = record.total;
        job.bytes.written = record.written;
        let checked = !mobile || record.overwrite;
        Self {
            id,
            record,
            job,
            checked,
        }
    }

    fn export(&self) -> Export {
        Export {
            id: self.id,
            relative: self.record.relative.clone(),
            tree: self.record.tree.clone(),
            overwrite: self.record.overwrite,
            path: self.job.request.destination.to_string_lossy().into_owned(),
            lottie: self.job.request.format == crate::downloader::DownloadFormat::LottieJson,
        }
    }

    fn snapshot(&self) -> Snapshot {
        let j = &self.job;
        Snapshot {
            id: self.id,
            state: state(j).into(),
            created: self.record.created,
            path: j.request.destination.to_string_lossy().into_owned(),
            relative: self.record.relative.clone(),
            uri: self.record.uri.clone(),
            error: if let Phase::Failed(reason) = &j.phase {
                reason.clone()
            } else {
                String::new()
            },
            speed: j.speed as u64,
            total: j.bytes.total,
            written: j.bytes.written,
            frame: j.bytes.render.map_or(0, |r| r.written),
            frames: j.bytes.render.map_or(0, |r| r.total),
            fraction: j.fraction().clamp(0., 1.),
        }
    }

    async fn stop(&mut self, cancel: bool, mobile: bool) -> Result<()> {
        if let Phase::Running { task, progress } = &mut self.job.phase {
            task.abort();
            let result = task.await;
            self.job.bytes = *progress.borrow_and_update();
            if let Ok(result) = result {
                // Finishing the transfer wins a race with a pause/cancel.
                self.job.finish(result);
                if mobile && matches!(self.job.phase, Phase::Done | Phase::Skipped) {
                    self.job.phase = Phase::Exporting;
                }
                return Ok(());
            }
            if let Err(err) = self.job.checkpoint.flush().await {
                self.job.phase = Phase::Failed(format!("保存断点失败 · {err}"));
                self.job.speed = 0.;
                return Ok(());
            }
        } else if !matches!(self.job.phase, Phase::Waiting | Phase::Paused) {
            return Ok(());
        }
        self.job.speed = 0.;
        self.job.phase = if cancel {
            Phase::Cancelled
        } else {
            Phase::Paused
        };
        if cancel {
            let path = &self.job.request.destination;
            let mut paths = vec![
                sidecar(path, ".part"),
                sidecar(path, ".part.json"),
                sidecar(path, ".part.tmp"),
            ];
            if mobile {
                paths.push(path.clone());
            }
            for file in paths {
                crate::downloader::meta::remove_if_exists(&file).await?;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests;

pub type FileSpec = (DownloadRequest, Option<VideoSource>);

pub struct Manager {
    db: Connection,
    pool: Queue,
    client: BiliSimpleClient,
    entries: Vec<Entry>,
    pub settings: Settings,
    pub tree: String,
    mobile: bool,
    enabled: bool,
}

impl Manager {
    pub fn open(path: &Path, settings: Settings, mobile: bool, tree: String) -> Result<Self> {
        let db = Connection::open(path)?;
        db.execute_batch("PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, data TEXT NOT NULL);")?;
        let mut entries = Vec::new();
        {
            let mut stmt = db.prepare("SELECT id, data FROM tasks ORDER BY id")?;
            let mut rows = stmt.query([])?;
            while let Some(row) = rows.next()? {
                let rec: Record = serde_json::from_str(&row.get::<_, String>(1)?)?;
                entries.push(Entry::restore(row.get(0)?, rec, mobile));
            }
        }
        Ok(Self {
            db,
            entries,
            client: BiliSimpleClient::new(),
            pool: Queue::new()?,
            mobile,
            enabled: !mobile,
            settings,
            tree,
        })
    }

    pub fn enqueue(&mut self, files: Vec<FileSpec>) -> Result<usize> {
        let mut occupied: HashSet<_> = self
            .entries
            .iter()
            .filter(|e| e.job.active() || matches!(e.job.phase, Phase::Paused))
            .map(|e| e.job.request.destination.clone())
            .collect();
        let tx = self.db.transaction()?;
        let mut incoming = Vec::new();
        for (mut request, source) in files {
            ensure!(
                !request.destination.as_os_str().is_empty()
                    && request
                        .destination
                        .components()
                        .all(|c| matches!(c, std::path::Component::Normal(_))),
                "无效的资源路径"
            );
            let relative = request.destination.to_string_lossy().replace('\\', "/");
            request.destination = self.settings.directory.join(&request.destination);
            if !occupied.insert(request.destination.clone()) {
                continue;
            }
            let record = Record {
                request,
                source,
                relative,
                overwrite: self.settings.overwrite,
                tree: self.tree.clone(),
                created: SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs(),
                state: "waiting".into(),
                uri: String::new(),
                error: String::new(),
                total: 0,
                written: 0,
            };
            tx.execute(
                "INSERT INTO tasks(data) VALUES (?1)",
                [serde_json::to_string(&record)?],
            )?;
            incoming.push(Entry::restore(tx.last_insert_rowid(), record, self.mobile));
        }
        tx.commit()?;
        let count = incoming.len();
        self.entries.extend(incoming);
        Ok(count)
    }

    pub fn snapshots(&self) -> Vec<Snapshot> {
        self.entries.iter().rev().map(Entry::snapshot).collect()
    }

    pub fn active(&self) -> bool {
        self.entries.iter().any(|e| e.job.active())
    }

    /// Android can see MediaStore and SAF targets. Probe in bounded groups
    /// before spending network traffic on a file that is already present.
    pub fn pending_checks(&self) -> Vec<Export> {
        self.entries
            .iter()
            .filter(|entry| {
                !entry.checked
                    && matches!(entry.job.phase, Phase::Waiting)
                    && !entry.job.request.destination.is_file()
            })
            .take(12)
            .map(Entry::export)
            .collect()
    }

    pub fn checked(&mut self, id: i64, uri: String, size: u64, error: String) {
        let Some(entry) = self.entries.iter_mut().find(|entry| {
            entry.id == id && !entry.checked && matches!(entry.job.phase, Phase::Waiting)
        }) else {
            return;
        };
        entry.checked = true;
        if !error.is_empty() {
            entry.job.phase = Phase::Failed(error);
        } else if !uri.is_empty() {
            entry.record.uri = uri;
            entry.job.bytes.total = size;
            entry.job.bytes.written = size;
            entry.job.phase = Phase::Skipped;
        }
    }

    pub fn next_export(&self) -> Option<Export> {
        self.entries
            .iter()
            .find(|e| matches!(e.job.phase, Phase::Exporting))
            .map(Entry::export)
    }

    pub fn finish_export(
        &mut self,
        id: i64,
        uri: String,
        skipped: bool,
        error: String,
    ) -> Result<()> {
        let entry = self
            .entries
            .iter_mut()
            .find(|e| e.id == id && matches!(e.job.phase, Phase::Exporting))
            .ok_or_else(|| anyhow::anyhow!("导出任务不存在"))?;
        let path = entry.job.request.destination.clone();
        let success = error.is_empty();
        if success {
            entry.record.uri = uri;
            entry.job.phase = if skipped { Phase::Skipped } else { Phase::Done };
        } else {
            entry.job.phase = Phase::Failed(error);
        }
        self.flush()?;
        if success {
            let _ = std::fs::remove_file(path);
        }
        Ok(())
    }

    /// System-driven stops must not resume jobs explicitly paused by the user.
    pub async fn suspend_mobile(&mut self) -> Result<()> {
        if self.mobile {
            self.suspend_scheduler().await?;
        }
        Ok(())
    }

    /// Stop scheduling without changing the destination or export policy.
    pub async fn suspend_scheduler(&mut self) -> Result<()> {
        self.enabled = false;
        for entry in &mut self.entries {
            if matches!(entry.job.phase, Phase::Running { .. }) {
                entry.stop(false, self.mobile).await?;
                if matches!(entry.job.phase, Phase::Paused) {
                    entry.job.phase = Phase::Waiting;
                    entry.checked = !self.mobile || entry.record.overwrite;
                }
            }
        }
        self.flush()
    }

    pub fn resume_scheduler(&mut self) {
        self.enabled = true;
    }

    pub fn mobile_enabled(&mut self, enabled: bool) {
        self.enabled = enabled || !self.mobile;
    }

    pub fn needs_poll(&self) -> bool {
        if self.enabled {
            self.active()
        } else {
            self.entries
                .iter()
                .any(|e| matches!(e.job.phase, Phase::Running { .. }))
        }
    }

    /// Wake from the service runtime, independent of widget or activity lifecycle.
    pub fn advance(&mut self) -> Result<()> {
        let mut running = 0;
        for e in &mut self.entries {
            if matches!(e.job.phase, Phase::Running { .. }) {
                e.job.poll();
                if self.mobile && matches!(e.job.phase, Phase::Done | Phase::Skipped) {
                    e.job.phase = Phase::Exporting;
                }
            }
            if matches!(e.job.phase, Phase::Running { .. } | Phase::Exporting) {
                running += 1
            }
        }
        if self.enabled {
            let slots = self.settings.concurrent_files.saturating_sub(running);
            for e in self
                .entries
                .iter_mut()
                .filter(|e| {
                    matches!(e.job.phase, Phase::Waiting)
                        && (e.checked || e.job.request.destination.is_file())
                })
                .take(slots)
            {
                if self.mobile && e.job.request.destination.is_file() {
                    e.job.phase = Phase::Exporting;
                    continue;
                }
                let mut config = self.settings.config();
                config.overwrite = e.record.overwrite;
                let worker =
                    crate::downloader::Downloader::with_client(self.pool.client.clone(), config);
                e.job.start(
                    worker,
                    self.client.clone(),
                    self.pool.videos.clone(),
                    e.record.overwrite,
                );
            }
        }
        self.flush()
    }

    fn flush(&mut self) -> Result<()> {
        let mut changed = vec![];
        for (i, e) in self.entries.iter().enumerate() {
            if state(&e.job) == e.record.state {
                continue;
            }
            let mut rec = e.record.clone();
            rec.state = state(&e.job).into();
            rec.total = e.job.bytes.total;
            rec.written = e.job.bytes.written;
            rec.error = if let Phase::Failed(reason) = &e.job.phase {
                reason.clone()
            } else {
                String::new()
            };
            changed.push((i, rec));
        }
        if changed.is_empty() {
            return Ok(());
        }
        let tx = self.db.transaction()?;
        for (i, rec) in &changed {
            tx.execute(
                "UPDATE tasks SET data=?1 WHERE id=?2",
                params![serde_json::to_string(rec)?, self.entries[*i].id],
            )?;
        }
        tx.commit()?;
        for (i, rec) in changed {
            self.entries[i].record = rec;
        }
        Ok(())
    }

    pub async fn control(&mut self, action: &str, id: Option<i64>) -> Result<usize> {
        ensure!(
            matches!(action, "pause" | "resume" | "retry" | "cancel" | "clear"),
            "未知任务操作"
        );
        let mut count = 0;
        let mut busy: HashSet<_> = self
            .entries
            .iter()
            .filter(|e| {
                e.job.active() || (action == "retry" && matches!(e.job.phase, Phase::Paused))
            })
            .map(|e| e.job.request.destination.clone())
            .collect();
        if action == "retry" {
            self.pool.videos = Arc::default();
        }
        let mut remove = HashSet::new();
        for e in self
            .entries
            .iter_mut()
            .rev()
            .filter(|e| id.is_none_or(|v| v == e.id))
        {
            match (action, &e.job.phase) {
                ("pause" | "cancel", Phase::Running { .. } | Phase::Waiting)
                | ("cancel", Phase::Paused) => {
                    e.stop(action == "cancel", self.mobile).await?;
                }
                ("resume", Phase::Paused) | ("retry", Phase::Failed(_))
                    if busy.insert(e.job.request.destination.clone()) =>
                {
                    e.job = Job::new(e.record.request.clone(), e.record.source.clone());
                    e.checked = !self.mobile || e.record.overwrite;
                }
                ("clear", Phase::Done | Phase::Skipped | Phase::Failed(_) | Phase::Cancelled) => {
                    remove.insert(e.id);
                }
                _ => continue,
            }
            count += 1;
        }
        if !remove.is_empty() {
            let tx = self.db.transaction()?;
            for id in &remove {
                tx.execute("DELETE FROM tasks WHERE id=?1", [id])?;
            }
            tx.commit()?;
            self.entries.retain(|e| !remove.contains(&e.id));
        }
        self.flush()?;
        Ok(count)
    }
}
