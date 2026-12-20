use std::{
    io::ErrorKind,
    path::{Path, PathBuf},
};

use serde::{Deserialize, Serialize};
use tokio::fs::File;
use url::Url;

use super::{error::DownloadError, protocol::Probe};

pub(crate) const META_VERSION: u32 = 1;
pub(crate) const META_SAVE_INTERVAL: u64 = 1024 * 1024;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct DownloadMeta {
    pub(crate) version: u32,
    pub(crate) url: String,
    pub(crate) total_size: u64,
    pub(crate) etag: Option<String>,
    pub(crate) last_modified: Option<String>,
    pub(crate) chunks: Vec<ChunkMeta>,
}

impl DownloadMeta {
    pub(crate) fn new(url: &Url, probe: &Probe, chunk_size: u64) -> Self {
        Self {
            version: META_VERSION,
            url: url.to_string(),
            total_size: probe.total_size,
            etag: probe.etag.clone(),
            last_modified: probe.last_modified.clone(),
            chunks: build_chunks(probe.total_size, chunk_size),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct ChunkMeta {
    pub(crate) start: u64,
    pub(crate) end: u64,
    pub(crate) downloaded: u64,
}

#[derive(Debug)]
pub(crate) struct FileState {
    pub(crate) file: File,
    pub(crate) meta: DownloadMeta,
    pub(crate) meta_path: PathBuf,
    pub(crate) part_path: PathBuf,
    pub(crate) bytes_since_save: u64,
}

pub(crate) async fn save_state(state: &mut FileState) -> Result<(), DownloadError> {
    // Never commit a byte offset before flushing the associated data.
    use tokio::io::AsyncWriteExt;
    state
        .file
        .flush()
        .await
        .map_err(|e| DownloadError::io(&state.part_path, e))?;
    let bytes = serde_json::to_vec(&state.meta)?;
    let temp_path = state.meta_path.with_extension("tmp");

    tokio::fs::write(&temp_path, bytes)
        .await
        .map_err(|error| DownloadError::io(&temp_path, error))?;
    tokio::fs::rename(&temp_path, &state.meta_path)
        .await
        .map_err(|error| DownloadError::io(&state.meta_path, error))?;

    state.bytes_since_save = 0;
    Ok(())
}

pub(crate) async fn read_metadata(path: &Path) -> Result<Option<DownloadMeta>, DownloadError> {
    match tokio::fs::read(path).await {
        Ok(bytes) => Ok(serde_json::from_slice(&bytes).ok()),
        Err(error) if error.kind() == ErrorKind::NotFound => Ok(None),
        Err(error) => Err(DownloadError::io(path, error)),
    }
}

pub(crate) async fn remove_if_exists(path: &Path) -> Result<(), DownloadError> {
    match tokio::fs::remove_file(path).await {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == ErrorKind::NotFound => Ok(()),
        Err(error) => Err(DownloadError::io(path, error)),
    }
}

pub(crate) fn sidecar(path: &Path, suffix: &str) -> PathBuf {
    let mut value = path.as_os_str().to_os_string();
    value.push(suffix);
    PathBuf::from(value)
}

pub(crate) fn build_chunks(total_size: u64, chunk_size: u64) -> Vec<ChunkMeta> {
    let chunk_size = chunk_size.max(1);
    let mut chunks = Vec::new();
    let mut start = 0u64;

    while start < total_size {
        let end = start.saturating_add(chunk_size).min(total_size);
        chunks.push(ChunkMeta {
            start,
            end,
            downloaded: 0,
        });
        start = end;
    }

    chunks
}

pub(crate) fn chunks_valid(meta: &DownloadMeta) -> bool {
    let mut cursor = 0u64;

    for chunk in &meta.chunks {
        if chunk.start != cursor || chunk.end <= chunk.start {
            return false;
        }

        if chunk.downloaded > chunk.end - chunk.start {
            return false;
        }

        cursor = chunk.end;
    }

    cursor == meta.total_size
}

pub(crate) fn metadata_matches(meta: &DownloadMeta, url: &Url, probe: &Probe) -> bool {
    meta.version == META_VERSION
        && meta.url == url.as_str()
        && meta.total_size == probe.total_size
        && meta.etag == probe.etag
        && meta.last_modified == probe.last_modified
}
