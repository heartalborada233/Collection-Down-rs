//! 支持多线程分片、多任务并发和断点续传的下载器。
//!
//! 同一个文件会按 Range 拆分为多个分片并行下载，多个文件也可以同时下载。
//! 下载过程中会在目标文件旁生成 `.part` 和 `.part.json` 文件，进程退出后
//! 再次调用 [`Downloader::download`] 会读取这些文件继续下载。
//! 要真正跨线程执行，请在 multi-thread Tokio runtime 中运行。

mod config;
#[allow(clippy::module_inception)]
mod downloader;
pub mod error;
mod export;
pub(crate) mod meta;
mod protocol;
mod request;
mod result;

pub use config::DownloadConfig;
#[cfg(feature = "gui")]
pub(crate) use downloader::Checkpoint;
pub use downloader::{DownloadProgress, Downloader, RenderProgress};
pub use error::DownloadError;
pub use request::{DownloadFormat, DownloadRequest};
pub use result::{DownloadResult, DownloadSummary};

#[cfg(test)]
mod tests;
