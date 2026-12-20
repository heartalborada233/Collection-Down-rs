//! 收藏集名称索引。CSV 只提供名称和活动 ID，资源详情仍从 B 站获取。
use super::{core::BiliSimpleClient, errors::BiliError};
use futures_util::{StreamExt, stream::FuturesUnordered};
use reqwest::{
    StatusCode,
    header::{ETAG, HeaderValue, IF_NONE_MATCH, USER_AGENT},
};
use std::{collections::HashSet, sync::Arc, time::Duration};
use tokio::{io::AsyncReadExt, time::timeout};

#[cfg(test)]
mod tests;

const ARCHIVE_PATH: &str =
    "CaleyGoldue/bilibili-collections-archive/refs/heads/act_id/result_collect-act_id.csv";
const PROXIES: [&str; 3] = ["gh-proxy.org", "gh-proxy.com", "ghproxy.monkeyray.net"];
const MAX_BYTES: usize = 4 * 1024 * 1024;

pub struct Collection {
    pub id: u64,
    pub name: String,
    number: String,
    normalized: String,
}

pub struct Archive {
    pub rows: Vec<Collection>,
    url: Option<reqwest::Url>,
    etag: Option<HeaderValue>,
}

fn normalize(text: &str) -> String {
    text.chars()
        .filter(|c| !c.is_whitespace())
        .flat_map(char::to_lowercase)
        .collect()
}

fn check_size(size: usize) -> Result<(), BiliError> {
    if size > MAX_BYTES {
        return Err(BiliError::Fallback("收藏集 CSV 超过 4 MiB".into()));
    }
    Ok(())
}

impl Archive {
    pub fn source(&self) -> &str {
        self.url
            .as_ref()
            .and_then(|url| url.host_str())
            .unwrap_or("本地文件")
    }

    pub fn parse(data: &[u8]) -> Result<Self, BiliError> {
        check_size(data.len())?;
        let mut reader = csv::ReaderBuilder::new()
            .trim(csv::Trim::All)
            .flexible(true)
            .from_reader(data);
        let invalid =
            |_| BiliError::Fallback("无法解析收藏集 CSV，请检查 UTF-8 编码和文件格式".into());
        let headers = reader.headers().map_err(invalid)?;
        let column = |name: &str| {
            headers
                .iter()
                .position(|h| h.eq_ignore_ascii_case(name))
                .ok_or_else(|| BiliError::Fallback(format!("收藏集 CSV 缺少 {name} 列")))
        };
        let id = column("act_id")?;
        let title = column("act_title")?;
        let status = column("status")?;
        let mut seen = HashSet::new();
        let mut rows = Vec::new();
        for record in reader.records() {
            let record = record.map_err(invalid)?;
            if !record
                .get(status)
                .is_some_and(|s| s.eq_ignore_ascii_case("true"))
            {
                continue;
            }
            let Some(id) = record.get(id).and_then(|s| s.parse::<u64>().ok()) else {
                continue;
            };
            let Some(title) = record.get(title) else {
                continue;
            };
            // 多行标题必须收成一行，避免破坏终端布局。
            let name = title.split_whitespace().collect::<Vec<_>>().join(" ");
            let name = name.replace(char::is_control, "");
            if id == 0 || name.is_empty() || !seen.insert(id) {
                continue;
            }
            rows.push(Collection {
                id,
                number: id.to_string(),
                normalized: normalize(&name),
                name,
            });
        }
        if rows.is_empty() {
            return Err(BiliError::Fallback("CSV 中没有有效的收藏集".into()));
        }
        Ok(Self {
            rows,
            url: None,
            etag: None,
        })
    }

    /// 只保存匹配行号，输入时无需复制整张表。完整 ID 排在部分匹配前面。
    pub fn find(&self, query: &str) -> Vec<usize> {
        let query = normalize(query);
        let number = query.strip_prefix('#').unwrap_or(&query);
        let by_id = !number.is_empty() && number.bytes().all(|c| c.is_ascii_digit());
        let mut matches = Vec::new();
        for (i, row) in self.rows.iter().enumerate() {
            if row.number == number {
                matches.insert(0, i);
            } else if row.normalized.contains(&query) || (by_id && row.number.contains(number)) {
                matches.push(i);
            }
        }
        matches
    }

    pub async fn load(
        client: &BiliSimpleClient,
        cached: Option<Arc<Self>>,
    ) -> Result<Arc<Self>, BiliError> {
        if let Some(path) = std::env::var_os("COLLECTION_DOWN_CSV").filter(|s| !s.is_empty()) {
            let mut data = Vec::new();
            let read = async {
                tokio::fs::File::open(path)
                    .await?
                    .take(MAX_BYTES as u64 + 1)
                    .read_to_end(&mut data)
                    .await
            };
            read.await
                .map_err(|e| BiliError::Fallback(format!("本地 CSV 读取失败 · {e}")))?;
            return Self::parse(&data).map(Arc::new);
        }
        let urls = if let Ok(host) = std::env::var("GITHUB_RAW_ENDPOINT")
            && !host.trim().is_empty()
        {
            vec![format!(
                "{}/{ARCHIVE_PATH}",
                host.trim().trim_end_matches('/')
            )]
        } else {
            let raw = format!("https://raw.githubusercontent.com/{ARCHIVE_PATH}");
            let mut urls: Vec<_> = PROXIES
                .into_iter()
                .map(|host| format!("https://{host}/{raw}"))
                .collect();
            urls.push(raw);
            urls
        };
        Self::first_valid(client, urls, cached).await
    }

    async fn first_valid(
        client: &BiliSimpleClient,
        mut urls: Vec<String>,
        cached: Option<Arc<Self>>,
    ) -> Result<Arc<Self>, BiliError> {
        if let Some(previous) = cached.as_ref().and_then(|index| index.url.as_ref()) {
            urls.sort_by_key(|url| url != previous.as_str());
        }
        let count = urls.len();
        let mut urls = urls.iter();
        let mut attempts = FuturesUnordered::new();
        let mut last_error = None;
        // 快线路只发一次请求。慢线路继续等待，同时让下一条线路有机会先返回。
        loop {
            if let Some(url) = urls.next() {
                let same_source = cached
                    .as_ref()
                    .filter(|index| index.url.as_ref().is_some_and(|old| old.as_str() == url));
                attempts.push(Self::fetch(client, url, same_source));
            }
            let result = if urls.len() == 0 {
                attempts.next().await
            } else {
                let Ok(next) = timeout(Duration::from_millis(900), attempts.next()).await else {
                    continue;
                };
                next
            };
            match result {
                Some(Ok(index)) => return Ok(index),
                Some(Err(error)) => last_error = Some(error),
                None => break,
            }
        }
        let reason = match last_error {
            Some(BiliError::Request(e)) if e.is_timeout() => "连接超时".into(),
            Some(BiliError::Request(_)) => "网络连接失败".into(),
            Some(e) => e.to_string(),
            None => "未配置地址".into(),
        };
        Err(BiliError::Fallback(format!(
            "{count} 条线路均不可用 · {reason}"
        )))
    }

    async fn fetch(
        client: &BiliSimpleClient,
        url: &str,
        cached: Option<&Arc<Self>>,
    ) -> Result<Arc<Self>, BiliError> {
        let url = reqwest::Url::parse(url)?;
        let mut request = client
            .req_c
            .get(url.clone())
            .header(
                USER_AGENT,
                concat!(env!("CARGO_PKG_NAME"), "/", env!("CARGO_PKG_VERSION")),
            )
            .timeout(Duration::from_secs(10));
        if let Some(etag) = cached.and_then(|index| index.etag.as_ref()) {
            request = request.header(IF_NONE_MATCH, etag);
        }
        let mut response = request.send().await?;
        match response.status() {
            StatusCode::NOT_MODIFIED => {
                return cached
                    .filter(|index| index.etag.is_some())
                    .cloned()
                    .ok_or_else(|| BiliError::Fallback("CSV 缓存不可用，请重新加载".into()));
            }
            StatusCode::OK => {}
            status => {
                return Err(BiliError::Fallback(format!(
                    "收藏集 CSV 加载失败 · HTTP {status}"
                )));
            }
        }
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await? {
            check_size(data.len() + chunk.len())?;
            data.extend_from_slice(&chunk);
        }
        let mut index = Self::parse(&data)?;
        index.url = Some(url);
        index.etag = response.headers().get(ETAG).cloned();
        Ok(Arc::new(index))
    }
}
