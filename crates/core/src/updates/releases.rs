use super::{Client, Download, PROJECT, Update};
use reqwest::header::{ACCEPT, LINK, RETRY_AFTER};
use semver::Version;
use serde::{Deserialize, Serialize};
use std::time::Duration;

const API: &str = "https://api.github.com/repos/heartalborada233/Collection-Down-rs/releases";
const PAGE_SIZE: usize = 100;
const MAX_BYTES: usize = 8 * 1024 * 1024;

#[derive(Debug, Clone, Deserialize, Serialize)]
pub(super) struct Asset {
    pub name: String,
    pub browser_download_url: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub(super) struct Release {
    pub tag_name: String,
    pub draft: bool,
    pub prerelease: bool,
    pub body: Option<String>,
    pub html_url: String,
    pub assets: Vec<Asset>,
}

impl Release {
    fn version(&self) -> Option<Version> {
        let tag = self.tag_name.strip_prefix('v').unwrap_or(&self.tag_name);
        let version = Version::parse(tag).ok()?;
        (!self.draft && self.html_url == format!("{PROJECT}/releases/tag/{}", self.tag_name))
            .then_some(version)
    }

    fn for_client(&self, version: &Version, client: Client) -> Update {
        let mut downloads = targets(
            client,
            std::env::consts::OS,
            std::env::consts::ARCH,
            cfg!(target_env = "musl"),
            cfg!(target_env = "sim") || cfg!(target_arch = "x86_64"),
        );
        if client == Client::Gui
            && cfg!(target_os = "linux")
            && std::env::var_os("APPIMAGE").is_none()
        {
            downloads.reverse();
        }
        Update {
            version: version.to_string(),
            notes: self
                .body
                .as_deref()
                .unwrap_or("")
                .chars()
                .filter(|c| !c.is_control() || matches!(c, '\n' | '\t'))
                .take(32_768)
                .collect(),
            url: self.html_url.clone(),
            downloads: self.matching(version, downloads),
        }
    }

    fn matching(&self, version: &Version, targets: Vec<String>) -> Vec<Download> {
        targets
            .into_iter()
            .filter_map(|suffix| {
                let name = format!("Collection-Down-{version}-{suffix}");
                let mut matches = self.assets.iter().filter(|a| a.name == name);
                let asset = matches.next()?;
                let url = &asset.browser_download_url;
                if matches.next().is_some()
                    || *url != format!("{PROJECT}/releases/download/{}/{name}", self.tag_name)
                {
                    return None;
                }
                Some(Download {
                    name,
                    url: url.clone(),
                })
            })
            .collect()
    }
}

// Use the compiled target rather than the Flutter theme or the physical host.
// Keep in sync with scripts/stage-release.py, including Termux and musl.
fn targets(client: Client, os: &str, arch: &str, musl: bool, simulator: bool) -> Vec<String> {
    let arch = match arch {
        "aarch64" => "arm64",
        "x86_64" => "x64",
        _ => return vec![],
    };
    match (client, os) {
        (Client::Gui, "windows") => vec![format!("windows-{arch}.zip")],
        (Client::Gui, "macos") => vec!["macos-universal.zip".into()],
        (Client::Gui, "android") => vec![format!("android-{arch}.apk")],
        (Client::Gui, "ios") if simulator => vec!["ios-simulator.zip".into()],
        (Client::Gui, "ios") if arch == "arm64" => vec!["ios-arm64-unsigned.zip".into()],
        (Client::Gui, "linux") => vec![
            format!("linux-{arch}.AppImage"),
            format!("linux-{arch}.tar.gz"),
        ],
        (Client::Tui, "windows") => vec![format!("tui-windows-{arch}.zip")],
        (Client::Tui, "macos") => vec![format!("tui-macos-{arch}.tar.gz")],
        (Client::Tui, "linux") => vec![format!(
            "tui-linux-{arch}-{}.tar.gz",
            if musl { "musl" } else { "gnu" }
        )],
        (Client::Tui, "android") if arch == "arm64" => {
            vec!["tui-android-termux-arm64.tar.gz".into()]
        }
        _ => vec![],
    }
}

// Retain only the two channel winners, not every response or any client-specific decision.
#[derive(Default, Debug, Serialize, Deserialize)]
pub(super) struct Catalog {
    stable: Option<Release>,
    preview: Option<Release>,
}

impl Catalog {
    fn add(&mut self, release: Release) {
        let Some(version) = release.version() else {
            return;
        };
        let slot = if release.prerelease || !version.pre.is_empty() {
            &mut self.preview
        } else {
            &mut self.stable
        };
        if slot
            .as_ref()
            .and_then(Release::version)
            .is_none_or(|current| version.cmp_precedence(&current).is_gt())
        {
            *slot = Some(release);
        }
    }

    pub(super) fn select(
        &self,
        include_preview: bool,
        current: &Version,
        client: Client,
    ) -> (&'static str, Option<Update>) {
        let best = self
            .stable
            .iter()
            .chain(self.preview.iter().filter(|_| include_preview))
            .filter_map(|r| Some((r.version()?, r)))
            .max_by(|(a, _), (b, _)| a.cmp_precedence(b));
        match best {
            None => ("当前渠道暂无公开版本", None),
            Some((version, r)) if version.cmp_precedence(current).is_gt() => {
                ("发现新版本", Some(r.for_client(&version, client)))
            }
            _ => ("已是最新版本", None),
        }
    }
}

pub(super) struct Failure {
    pub message: String,
    pub retry_at: i64,
}
impl From<&str> for Failure {
    fn from(message: &str) -> Self {
        Self {
            message: message.into(),
            retry_at: 0,
        }
    }
}
impl From<reqwest::Error> for Failure {
    fn from(error: reqwest::Error) -> Self {
        if error.is_timeout() {
            "检查更新超时，请稍后重试".into()
        } else {
            "无法连接 GitHub，请检查网络后重试".into()
        }
    }
}

pub(super) async fn fetch(current: &Version) -> Result<Catalog, Failure> {
    tokio::time::timeout(Duration::from_secs(18), fetch_from(current, API))
        .await
        .map_err(|_| Failure::from("检查更新超时，请稍后重试"))?
}

async fn fetch_from(current: &Version, api: &str) -> Result<Catalog, Failure> {
    let client = crate::http_builder()
        .user_agent(format!("Collection-Down/{current}"))
        .timeout(Duration::from_secs(12))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    let mut catalog = Catalog::default();
    let mut remaining = MAX_BYTES;
    let mut published = false;
    for page in 1..=10 {
        let mut response = client
            .get(format!("{api}?per_page={PAGE_SIZE}&page={page}"))
            .header(ACCEPT, "application/vnd.github+json")
            .send()
            .await?;
        let status = response.status().as_u16();
        let headers = response.headers();
        if status == 429
            || (status == 403
                && (headers.contains_key(RETRY_AFTER)
                    || headers
                        .get("x-ratelimit-remaining")
                        .is_some_and(|v| v == "0")))
        {
            let now = chrono::Utc::now().timestamp();
            let seconds = headers
                .get(RETRY_AFTER)
                .and_then(|s| s.to_str().ok()?.parse::<i64>().ok());
            let reset = headers
                .get("x-ratelimit-reset")
                .and_then(|s| s.to_str().ok()?.parse::<i64>().ok());
            let retry_at = seconds
                .map(|v| now.saturating_add(v))
                .or(reset)
                .filter(|&v| v > now)
                .unwrap_or(now + 60);
            return Err(Failure {
                message: "GitHub 请求受限".into(),
                retry_at,
            });
        }
        if status != 200 {
            return Err(Failure {
                message: format!("GitHub 返回 HTTP {status}，请稍后重试"),
                retry_at: 0,
            });
        }
        let more = headers
            .get(LINK)
            .and_then(|v| v.to_str().ok())
            .is_some_and(|v| v.contains("rel=\"next\""));
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await? {
            remaining = remaining
                .checked_sub(chunk.len())
                .ok_or("发布列表过大，无法完成检查")?;
            data.extend_from_slice(&chunk);
        }
        let items: Vec<Release> =
            serde_json::from_slice(&data).map_err(|_| "无法解析 GitHub 发布列表")?;
        for item in items {
            published |= !item.draft;
            catalog.add(item);
        }
        if !more {
            if published && catalog.stable.is_none() && catalog.preview.is_none() {
                return Err("找不到有效的发布版本号或链接".into());
            }
            return Ok(catalog);
        }
    }
    Err("发布列表分页不完整，请前往发布页查看".into())
}

#[cfg(test)]
mod tests;
