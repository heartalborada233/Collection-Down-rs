use std::time::Duration;

#[derive(Debug, Clone)]
pub struct DownloadConfig {
    /// 单个文件同时下载的分片数
    pub connections_per_file: usize,
    /// 同时处于下载状态的文件数
    pub max_concurrent_files: usize,
    /// 单个分片的目标大小
    pub chunk_size: u64,
    /// 网络错误、5xx、429 等情况下的重试次数
    pub max_retries: u32,
    /// 重试的初始退避时间，之后每次翻倍
    pub retry_base_delay: Duration,
    /// 目标文件已存在时是否覆盖；未完成的分片仍会继续续传
    pub overwrite: bool,
}

impl Default for DownloadConfig {
    fn default() -> Self {
        Self {
            connections_per_file: 4,
            max_concurrent_files: 4,
            chunk_size: 8 * 1024 * 1024,
            max_retries: 3,
            retry_base_delay: Duration::from_millis(500),
            overwrite: false,
        }
    }
}
