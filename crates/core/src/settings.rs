use crate::downloader::DownloadConfig;
use directories::BaseDirs;
use serde::{Deserialize, Serialize};
use std::{fs, io, path::PathBuf};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub directory: PathBuf,
    pub concurrent_files: usize,
    pub connections_per_file: usize,
    pub retries: u32,
    pub overwrite: bool,
}

impl Default for Settings {
    fn default() -> Self {
        let config = DownloadConfig::default();
        Self {
            directory: PathBuf::from("downloads"),
            concurrent_files: config.max_concurrent_files,
            connections_per_file: config.connections_per_file,
            retries: config.max_retries,
            overwrite: config.overwrite,
        }
    }
}

impl Settings {
    pub fn path() -> io::Result<PathBuf> {
        BaseDirs::new()
            .map(|base| {
                base.config_dir()
                    .join("collection-down-rs")
                    .join("config.toml")
            })
            .ok_or_else(|| io::Error::other("找不到用户配置目录"))
    }

    pub fn load() -> io::Result<Self> {
        Self::load_at(&Self::path()?)
    }

    pub fn load_at(path: &std::path::Path) -> io::Result<Self> {
        match fs::read_to_string(path) {
            Ok(raw) => {
                let settings: Self = toml::from_str(&raw).map_err(io::Error::other)?;
                settings.validate()?;
                Ok(settings)
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Self::default()),
            Err(e) => Err(e),
        }
    }

    pub fn save(&self) -> io::Result<()> {
        self.save_at(&Self::path()?)
    }

    pub fn save_at(&self, path: &std::path::Path) -> io::Result<()> {
        self.validate()?;
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        let tmp = path.with_extension("toml.tmp");
        fs::write(
            &tmp,
            toml::to_string_pretty(self).map_err(io::Error::other)?,
        )?;
        fs::rename(tmp, path)
    }

    pub fn validate(&self) -> io::Result<()> {
        let bad = |msg| io::Error::new(io::ErrorKind::InvalidInput, msg);
        if self.directory.as_os_str().is_empty() || self.directory.is_file() {
            return Err(bad("请输入有效的目录路径"));
        }
        if !(1..=32).contains(&self.concurrent_files)
            || !(1..=16).contains(&self.connections_per_file)
            || self.retries > 10
        {
            return Err(bad("并发文件 1–32，单文件连接 1–16，重试 0–10"));
        }
        Ok(())
    }

    pub fn config(&self) -> DownloadConfig {
        DownloadConfig {
            connections_per_file: self.connections_per_file,
            max_concurrent_files: self.concurrent_files,
            max_retries: self.retries,
            overwrite: self.overwrite,
            ..DownloadConfig::default()
        }
    }
}
