use std::path::PathBuf;

use super::error::DownloadError;

#[derive(Debug, Clone)]
pub struct DownloadSummary {
    pub destination: PathBuf,
    pub total_bytes: u64,
    pub resumed_bytes: u64,
}

pub type DownloadResult = Result<DownloadSummary, DownloadError>;
