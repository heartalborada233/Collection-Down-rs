//! 签名视频按资源身份刷新，下载任务保留选中时的文件名和水印版本。
use super::{Asset, Node};
use crate::{
    bili::{core::BiliSimpleClient, errors::BiliError},
    downloader::{DownloadError, DownloadProgress, DownloadRequest, DownloadResult, Downloader},
};
use std::{
    collections::HashMap,
    sync::Arc,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::{Mutex, OnceCell, watch};

#[derive(serde::Serialize, serde::Deserialize, Debug, Clone, PartialEq, Eq, Hash)]
pub enum VideoSource {
    Card {
        act_id: u64,
        pool_id: u64,
        card_id: u64,
        marked: bool,
    },
    Skin {
        item_id: u64,
        path: String,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Page {
    Pool(u64, u64),
    Skin(u64),
}

impl VideoSource {
    fn page(&self) -> Page {
        match *self {
            Self::Card {
                act_id, pool_id, ..
            } => Page::Pool(act_id, pool_id),
            Self::Skin { item_id, .. } => Page::Skin(item_id),
        }
    }
}

type Links = HashMap<VideoSource, Vec<String>>;

fn collect_links(node: &Node, links: &mut Links) {
    node.visit_files(&mut |_, file| {
        if let Some(source) = &file.source {
            let urls = std::iter::once(&file.url)
                .chain(&file.mirrors)
                .map(ToString::to_string);
            links
                .entry(source.clone())
                .or_insert_with(|| urls.collect());
        }
    });
}

impl Page {
    async fn fetch(self, client: &BiliSimpleClient) -> Result<Links, BiliError> {
        let mut links = Links::new();
        match self {
            Self::Pool(act_id, pool_id) => {
                let items = client.get_lottery_items(act_id, pool_id).await?;
                let rewards = items.collect_list.into_iter().filter_map(|r| r.card);
                for card in items.card_list.into_iter().chain(rewards) {
                    collect_links(&Node::card("", card, act_id, pool_id), &mut links);
                }
            }
            Self::Skin(id) => {
                let root = Node::suit(id, client.get_component_detail(id).await?)?;
                collect_links(&root, &mut links);
            }
        }
        Ok(links)
    }
}

struct CachedPage {
    fetched: Instant,
    links: Links,
}

#[derive(Default)]
pub struct VideoCache {
    pages: Mutex<HashMap<Page, Arc<OnceCell<CachedPage>>>>,
}

impl VideoCache {
    // 同一卡池的多个视频同时过期时，只发一次获取详情的请求。
    async fn entry(&self, page: Page) -> Arc<OnceCell<CachedPage>> {
        let mut pages = self.pages.lock().await;
        pages.retain(|_, cell| {
            cell.get()
                .is_none_or(|entry| entry.fetched.elapsed() < Duration::from_secs(60))
        });
        pages.entry(page).or_default().clone()
    }

    pub(crate) async fn refresh(
        &self,
        client: &BiliSimpleClient,
        source: &VideoSource,
        request: &mut DownloadRequest,
    ) -> Result<(), DownloadError> {
        let page = source.page();
        let cell = self.entry(page).await;
        let entry = cell
            .get_or_try_init(|| async {
                let links = page.fetch(client).await?;
                Ok::<_, BiliError>(CachedPage {
                    fetched: Instant::now(),
                    links,
                })
            })
            .await
            .map_err(|_| DownloadError::Other("视频地址刷新失败，请重试".into()))?;
        let Some(urls) = entry.links.get(source) else {
            return Err(DownloadError::Other("未找到原视频，请重新获取详情".into()));
        };
        if !use_live_urls(request, urls.iter().cloned(), now()) {
            return Err(DownloadError::Other(
                "接口返回的视频链接已过期，请稍后重试".into(),
            ));
        }
        Ok(())
    }

    pub async fn download(
        &self,
        client: &BiliSimpleClient,
        source: VideoSource,
        mut request: DownloadRequest,
        worker: Downloader,
        progress: watch::Sender<DownloadProgress>,
    ) -> DownloadResult {
        let urls = std::iter::once(request.url.clone()).chain(std::mem::take(&mut request.mirrors));
        if !use_live_urls(&mut request, urls, now()) {
            self.refresh(client, &source, &mut request).await?;
        } else {
            // 签名也可能在下载途中失效，各线路都失败后只刷新一次。
            match worker
                .download_with_progress(request.clone(), progress.clone())
                .await
            {
                Err(DownloadError::HttpStatus {
                    status: 401 | 403 | 410,
                    ..
                }) => {
                    self.refresh(client, &source, &mut request).await?;
                    progress.send_replace(DownloadProgress::default());
                }
                result => return result,
            }
        }
        worker.download_with_progress(request, progress).await
    }
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

fn use_live_urls(
    request: &mut DownloadRequest,
    urls: impl IntoIterator<Item = String>,
    now: u64,
) -> bool {
    let mut live = urls.into_iter().filter(|raw| {
        Asset::url(raw).is_some_and(|url| {
            !url.query_pairs().any(|(key, value)| {
                key == "deadline" && value.parse::<u64>().is_ok_and(|deadline| deadline <= now)
            })
        })
    });
    let Some(url) = live.next() else { return false };
    request.url = url;
    request.mirrors = live.collect();
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bili::data::CardItem;
    use std::{
        io::{Read, Write},
        net::TcpListener,
        thread,
    };

    #[test]
    fn fresh_mirror_becomes_primary_without_changing_the_path() {
        let mut request = DownloadRequest::new("https://expired/v.mp4", "原名.mp4");
        let urls = [
            "https://expired/v.mp4?deadline=100",
            "https://cdn/v.mp4?deadline=101",
            "file:///not-remote",
            "https://backup/v.mp4",
        ]
        .map(String::from);
        assert!(use_live_urls(&mut request, urls, 100));
        assert_eq!(request.url, "https://cdn/v.mp4?deadline=101");
        assert_eq!(request.mirrors, ["https://backup/v.mp4"]);
        assert!(request.destination.ends_with("原名.mp4"));
    }

    #[tokio::test]
    async fn expired_and_rejected_video_links_refresh_from_the_same_pool_without_swapping_variants()
    {
        let server = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", server.local_addr().unwrap());
        let service = thread::spawn(move || {
            for path in ["/plain", "/plain", "/reject", "/marked", "/marked"] {
                let (mut socket, _) = server.accept().unwrap();
                let mut buf = [0; 2048];
                let n = socket.read(&mut buf).unwrap();
                assert!(String::from_utf8_lossy(&buf[..n]).starts_with(&format!("GET {path} ")));
                let status = if path == "/reject" {
                    "403 Forbidden"
                } else {
                    "200 OK"
                };
                write!(
                    socket,
                    "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{path}",
                    path.len()
                )
                .unwrap();
            }
        });
        let card = Node::card(
            "卡池",
            CardItem {
                id: 123,
                name: "卡".into(),
                video: Some(vec![format!("{base}/plain")]),
                watermark_video: Some(vec![format!("{base}/marked")]),
                ..Default::default()
            },
            42,
            56,
        );
        let cache = VideoCache::default();
        let cell = cache.entry(Page::Pool(42, 56)).await;
        let mut links = Links::new();
        collect_links(&card, &mut links);
        assert!(
            cell.set(CachedPage {
                fetched: Instant::now(),
                links
            })
            .is_ok()
        );
        let dir = tempfile::tempdir().unwrap();
        let worker = Downloader::new(Default::default()).unwrap();
        let client = BiliSimpleClient::new();
        for (marked, old, name, expected) in [
            (false, "/expired?deadline=1", "原版.mp4", "/plain"),
            (true, "/reject", "水印版.mp4", "/marked"),
        ] {
            let source = VideoSource::Card {
                act_id: 42,
                pool_id: 56,
                card_id: 123,
                marked,
            };
            assert!(Arc::ptr_eq(&cell, &cache.entry(source.page()).await));
            let path = dir.path().join(name);
            let request = DownloadRequest::new(format!("{base}{old}"), &path);
            let (tx, rx) = watch::channel(DownloadProgress::default());
            cache
                .download(&client, source, request, worker.clone(), tx)
                .await
                .unwrap();
            assert_eq!(std::fs::read_to_string(path).unwrap(), expected);
            assert_eq!(rx.borrow().written, expected.len() as u64);
        }
        service.join().unwrap();
    }
}
