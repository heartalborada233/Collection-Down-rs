use std::path::PathBuf;

use thiserror::Error;

#[derive(Debug, Error)]
pub enum DownloadError {
    #[error(transparent)]
    Request(#[from] reqwest::Error),
    #[error(transparent)]
    Json(#[from] serde_json::Error),
    #[error(transparent)]
    Url(#[from] url::ParseError),
    #[error(transparent)]
    Svga(#[from] crate::svga::Error),
    #[error("I/O error at {path}: {source}")]
    Io {
        path: PathBuf,
        #[source]
        source: std::io::Error,
    },
    #[error("destination already exists: {0}")]
    AlreadyExists(PathBuf),
    #[error("unsupported URL scheme: {0}")]
    UnsupportedScheme(String),
    #[error("server did not provide Content-Length for {url}")]
    MissingContentLength { url: String },
    #[error("server returned HTTP {status} for {url}")]
    HttpStatus { status: u16, url: String },
    #[error("invalid range response for {url}: {details}")]
    InvalidRangeResponse { url: String, details: String },
    #[error("server does not support range requests for {url}")]
    RangeNotSupported { url: String },
    #[error("remote file changed while downloading {url}")]
    RemoteChanged { url: String },
    #[error("incomplete response body for {url}")]
    IncompleteBody { url: String },
    #[error("download task failed: {0}")]
    Join(#[from] tokio::task::JoinError),
    #[error("downloader semaphore closed")]
    SemaphoreClosed,
    #[error("{0}")]
    Other(String),
}

impl DownloadError {
    pub(crate) fn io(path: impl Into<PathBuf>, source: std::io::Error) -> Self {
        Self::Io {
            path: path.into(),
            source,
        }
    }

    pub(crate) fn is_retryable(&self) -> bool {
        match self {
            Self::Request(error) => {
                error.is_timeout() || error.is_connect() || error.is_request() || error.is_body()
            }
            Self::HttpStatus { status, .. } => {
                *status == 408 || *status == 429 || (500..600).contains(status)
            }
            Self::IncompleteBody { .. } => true,
            _ => false,
        }
    }

    pub(crate) fn can_try_mirror(&self) -> bool {
        matches!(
            self,
            Self::Request(_)
                | Self::Url(_)
                | Self::UnsupportedScheme(_)
                | Self::MissingContentLength { .. }
                | Self::HttpStatus { .. }
                | Self::InvalidRangeResponse { .. }
                | Self::RangeNotSupported { .. }
                | Self::RemoteChanged { .. }
                | Self::IncompleteBody { .. }
        )
    }
}
