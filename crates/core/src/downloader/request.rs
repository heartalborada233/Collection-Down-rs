use std::path::PathBuf;

#[derive(serde::Serialize, serde::Deserialize, Debug, Clone, Copy, PartialEq, Eq)]
pub enum DownloadFormat {
    Original,
    SvgaToApng,
    LottieJson,
}

#[derive(serde::Serialize, serde::Deserialize, Debug, Clone)]
pub struct DownloadRequest {
    pub url: String,
    /// 与主地址指向同一份文件的备用下载地址，按接口返回顺序尝试。
    pub mirrors: Vec<String>,
    pub destination: PathBuf,
    pub format: DownloadFormat,
}

impl DownloadRequest {
    pub fn new(url: impl Into<String>, destination: impl Into<PathBuf>) -> Self {
        Self {
            url: url.into(),
            mirrors: Vec::new(),
            destination: destination.into(),
            format: DownloadFormat::Original,
        }
    }
}
