//! Media previews never write into user downloads. Video URLs are streamed by the player.
use crate::{
    bili::{core::BiliSimpleClient, transport::CHROME160_UA},
    downloader::DownloadFormat,
    queue::FileSpec,
    resource::video::VideoCache,
    task::Queue,
};
use anyhow::{Result, bail, ensure};
use image::{AnimationDecoder, ImageDecoder, codecs::png::PngDecoder};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    sync::{Arc, mpsc},
    time::SystemTime,
};
use tokio::{
    io::AsyncWriteExt,
    sync::{Mutex, Semaphore, oneshot},
};

const CAPACITY: u64 = 512 * 1024 * 1024;
const MAX_BYTES: usize = 64 * 1024 * 1024;

fn absolute_url(raw: &str) -> String {
    let url = raw.trim();
    if url.starts_with("//") {
        format!("https:{url}")
    } else {
        url.to_owned()
    }
}

/// Bilibili's image hosts fit the image inside the requested box, without
/// cropping. Keep this local to thumbnails: a download or the full viewer
/// must always use the exact URL recorded in the catalog.
fn thumbnail_url(raw: &str, width: u32) -> Option<String> {
    let mut url = url::Url::parse(&absolute_url(raw)).ok()?;
    let (host, domain) = url.host_str()?.split_once('.')?;
    let index = host.strip_prefix('i')?;
    if !matches!(url.scheme(), "http" | "https")
        || !matches!(domain, "hdslb.com" | "biliimg.com")
        || index.is_empty()
        || !index.bytes().all(|b| b.is_ascii_digit())
        || !url.username().is_empty()
        || url.password().is_some()
        || !url.path().starts_with("/bfs/")
    {
        return None;
    }
    let (dir, name) = url.path().rsplit_once('/')?;
    let base = match name.split_once('@') {
        Some((base, suffix)) if matches!(suffix.as_bytes().first(), Some(b'.' | b'0'..=b'9')) => {
            base
        }
        Some(_) => return None,
        None => name,
    };
    let ext = base.rsplit_once('.')?.1.to_ascii_lowercase();
    if !matches!(
        ext.as_str(),
        "png" | "jpeg" | "jpg" | "webp" | "gif" | "apng"
    ) {
        return None;
    }
    let w = width.clamp(64, 960);
    let h = w * 3 / 2;
    url.set_path(&format!("{dir}/{base}@{w}w_{h}h.webp"));
    Some(url.into())
}

#[derive(Debug, thiserror::Error)]
#[error("图片服务器不支持缩略图")]
struct UnsupportedThumbnail;

pub struct Previews {
    root: PathBuf,
    http: reqwest::Client,
    videos: Arc<VideoCache>,
    slots: Semaphore,
    locks: Vec<Mutex<()>>,
    used: std::sync::Mutex<u64>,
}

pub fn user_agent() -> &'static str {
    CHROME160_UA
}

impl Previews {
    pub fn new(root: PathBuf) -> Result<Self> {
        fs::create_dir_all(&root)?;
        let pool = Queue::new()?;
        let store = Self {
            root,
            http: pool.client,
            videos: pool.videos,
            slots: Semaphore::new(5),
            locks: (0..32).map(|_| Mutex::new(())).collect(),
            used: std::sync::Mutex::new(0),
        };
        store.trim(CAPACITY)?;
        Ok(store)
    }

    pub fn trim(&self, limit: u64) -> Result<u64> {
        let mut used = self.used.lock().unwrap();
        *used = self.scan(limit)?;
        Ok(*used)
    }

    fn scan(&self, limit: u64) -> Result<u64> {
        let mut files = vec![];
        let mut size = 0;
        for item in fs::read_dir(&self.root)? {
            let entry = item?;
            if !entry.file_name().to_string_lossy().starts_with("media-") {
                continue;
            }
            let Ok(info) = entry.metadata() else { continue };
            if !info.is_file() {
                continue;
            }
            size += info.len();
            files.push((
                info.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                info.len(),
                entry.path(),
            ));
        }
        if size > limit {
            files.sort_unstable();
            for (_, len, path) in files {
                if size <= limit {
                    break;
                }
                if fs::remove_file(path).is_ok() {
                    size -= len
                }
            }
        }
        Ok(size)
    }

    pub async fn thumbnail(&self, url: &str, width: u32) -> Result<PathBuf> {
        if let Some(scaled) = thumbnail_url(url, width) {
            match self.fetch(&scaled, DownloadFormat::Original, "thumb").await {
                // Only retry if this particular transformation is unsupported.
                // A network outage or rate limiting must not fan out into
                // another batch of full-sized downloads.
                Err(e) if e.is::<UnsupportedThumbnail>() => {}
                result => return result,
            }
        }
        self.fetch(url, DownloadFormat::Original, "img").await
    }

    pub async fn fetch(
        &self,
        url: &str,
        format: DownloadFormat,
        extension: &str,
    ) -> Result<PathBuf> {
        let url = absolute_url(url);
        let parsed = url::Url::parse(&url)?;
        ensure!(matches!(parsed.scheme(), "https" | "http"), "无效预览地址");
        let digest = Sha256::digest(format!("{format:?}|{url}").as_bytes());
        // Transformed thumbnails have their own URL and cache entry. An
        // untransformed fallback can safely share the original bytes.
        let ext = if format == DownloadFormat::Original
            && matches!(
                extension,
                "img" | "png" | "jpg" | "jpeg" | "gif" | "bmp" | "webp" | "apng"
            ) {
            "img"
        } else if extension.len() <= 10 && extension.bytes().all(|c| c.is_ascii_alphanumeric()) {
            extension
        } else {
            "bin"
        };
        let out = self.root.join(format!("media-{digest:x}.{ext}"));
        let _lock = self.locks[usize::from(digest[0]) % self.locks.len()]
            .lock()
            .await;
        if out.is_file() {
            if let Ok(file) = File::options().write(true).open(&out) {
                let _ = file.set_modified(SystemTime::now());
            }
            return Ok(out);
        }
        let _permit = self.slots.acquire().await?;
        let mut resp = self
            .http
            .get(parsed)
            .send()
            .await
            .map_err(|e| e.without_url())?;
        if ext == "thumb" && matches!(resp.status().as_u16(), 400 | 403 | 404 | 415 | 422) {
            return Err(UnsupportedThumbnail.into());
        }
        ensure!(
            resp.status().is_success(),
            "预览请求失败 · HTTP {}",
            resp.status()
        );
        ensure!(
            resp.content_length().unwrap_or(0) <= MAX_BYTES as u64,
            "文件过大，请下载后查看"
        );
        let temp = tempfile::NamedTempFile::new_in(&self.root)?;
        let (file, path) = temp.into_parts();
        let mut file = tokio::fs::File::from_std(file);
        let mut length = 0;
        let mut signature = [0; 12];
        while let Some(chunk) = resp.chunk().await.map_err(|e| e.without_url())? {
            if ext == "thumb" && length < signature.len() {
                let n = chunk.len().min(signature.len() - length);
                signature[length..length + n].copy_from_slice(&chunk[..n]);
            }
            length += chunk.len();
            ensure!(length <= MAX_BYTES, "文件过大，请下载后查看");
            file.write_all(&chunk).await?;
        }
        if ext == "thumb" && (&signature[..4] != b"RIFF" || &signature[8..] != b"WEBP") {
            return Err(UnsupportedThumbnail.into());
        }
        ensure!(length > 0, "预览内容为空");
        file.flush().await?;
        drop(file);
        let path = if format == DownloadFormat::SvgaToApng {
            tokio::task::spawn_blocking(move || -> Result<_> {
                let mut converted = tempfile::NamedTempFile::new_in(path.parent().unwrap())?;
                crate::svga::render_apng(
                    &fs::read(&path)?,
                    BoundedWriter(converted.as_file_mut(), CAPACITY),
                )?;
                Ok(converted.into_temp_path())
            })
            .await??
        } else {
            path
        };
        let mut used = self.used.lock().unwrap();
        let size = fs::metadata(&path)?.len();
        if *used + size > CAPACITY {
            *used = self.scan(CAPACITY.saturating_sub(size))?;
            ensure!(*used + size <= CAPACITY, "预览缓存空间不足");
        }
        path.persist(&out)?;
        *used += size;
        Ok(out)
    }

    pub async fn video(
        &self,
        client: &BiliSimpleClient,
        spec: FileSpec,
        refresh: bool,
    ) -> Result<Vec<String>> {
        let (mut req, source) = spec;
        let now = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)?
            .as_secs();
        let mut links: Vec<_> = std::iter::once(&req.url)
            .chain(&req.mirrors)
            .filter(|url| {
                url::Url::parse(url).is_ok_and(|url| {
                    !url.query_pairs()
                        .any(|(k, v)| k == "deadline" && v.parse::<u64>().is_ok_and(|v| v <= now))
                })
            })
            .cloned()
            .collect();
        if (refresh || links.is_empty())
            && let Some(source) = source
        {
            self.videos.refresh(client, &source, &mut req).await?;
            links = std::iter::once(req.url).chain(req.mirrors).collect();
        }
        ensure!(!links.is_empty(), "视频已过期，请刷新详情");
        Ok(links)
    }
}

// Limit converted previews as well as input size. The full export is unaffected.
struct BoundedWriter<'a>(&'a mut File, u64);
impl Write for BoundedWriter<'_> {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        if bytes.len() as u64 > self.1 {
            return Err(std::io::Error::other("预览超出缓存限制"));
        }
        let len = self.0.write(bytes)?;
        self.1 -= len as u64;
        Ok(len)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        self.0.flush()
    }
}

pub struct Pixels {
    pub width: u32,
    pub height: u32,
    pub millis: u32,
    pub rgba: Vec<u8>,
}
type Reply = oneshot::Sender<Result<Pixels>>;

/// Keep the non-Send decoder on one thread. Dart requests exactly one frame at a time.
pub struct Animation(mpsc::Sender<Reply>);
impl Animation {
    pub fn open(path: &Path) -> Result<Option<Self>> {
        let mut reader = BufReader::new(File::open(path)?);
        if !reader.fill_buf()?.starts_with(b"\x89PNG\r\n\x1a\n") {
            return Ok(None);
        }
        let path = path.to_owned();
        let open = move || -> Result<_> {
            let decoder = PngDecoder::new(BufReader::new(File::open(&path)?))?;
            Ok(decoder)
        };
        let decoder = PngDecoder::new(reader)?;
        if !decoder.is_apng()? {
            return Ok(None);
        }
        let (width, height) = decoder.dimensions();
        ensure!(
            u64::from(width) * u64::from(height) <= 16 * 1024 * 1024,
            "动画分辨率过大，请下载后查看"
        );
        let (tx, rx) = mpsc::channel::<Reply>();
        std::thread::Builder::new()
            .name("apng-preview".into())
            .spawn(move || {
                let mut next = Some(decoder);
                while let Some(dec) = next.take() {
                    let Ok(apng) = dec.apng() else { break };
                    let mut empty = true;
                    for frame in apng.into_frames() {
                        empty = false;
                        let Ok(reply) = rx.recv() else { return };
                        let result = frame
                            .map(|frame| {
                                let (n, d) = frame.delay().numer_denom_ms();
                                let mut buffer = frame.into_buffer();
                                // dart:ui PixelFormat.rgba8888 expects premultiplied alpha.
                                for rgba in buffer.as_chunks_mut::<4>().0 {
                                    let a = u16::from(rgba[3]);
                                    if a != 255 {
                                        for channel in &mut rgba[..3] {
                                            *channel =
                                                ((u16::from(*channel) * a + 127) / 255) as u8;
                                        }
                                    }
                                }
                                Pixels {
                                    width: buffer.width(),
                                    height: buffer.height(),
                                    millis: n / d.max(1),
                                    rgba: buffer.into_raw(),
                                }
                            })
                            .map_err(Into::into);
                        if reply.send(result).is_err() {
                            return;
                        }
                    }
                    if empty {
                        break;
                    }
                    next = open().ok();
                }
            })?;
        Ok(Some(Self(tx)))
    }
    pub async fn next(&self) -> Result<Pixels> {
        let (tx, rx) = oneshot::channel();
        if self.0.send(tx).is_err() {
            bail!("动画已结束或文件已损坏")
        }
        rx.await?
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thumbnail_transform_only_touches_known_bfs_image_paths() {
        assert_eq!(
            thumbnail_url(" //i0.hdslb.com/bfs/garb/open/card.png ", 96).as_deref(),
            Some("https://i0.hdslb.com/bfs/garb/open/card.png@96w_144h.webp")
        );
        assert_eq!(
            thumbnail_url(
                "https://i2.biliimg.com/bfs/a%20b.JPG@800w_1c.webp?a=@abc%2F#x",
                320
            )
            .as_deref(),
            Some("https://i2.biliimg.com/bfs/a%20b.JPG@320w_480h.webp?a=@abc%2F#x")
        );
        let url = "http://i1.hdslb.com/bfs/poster.webp";
        assert_eq!(thumbnail_url(url, 0), Some(format!("{url}@64w_96h.webp")));
        assert_eq!(
            thumbnail_url(url, u32::MAX),
            Some(format!("{url}@960w_1440h.webp"))
        );
        for skip in [
            "https://i0.hdslb.com.example.org/bfs/garb/a.jpg",
            "https://i0.hdslb.com/not-bfs/a.jpg",
            "https://api.bilibili.com/bfs/a.jpg",
            "https://i0.hdslb.com/bfs/video.mp4",
            "https://i0.hdslb.com/bfs/dir/name@user.png",
            "https://user@i0.hdslb.com/bfs/photo.png",
            "file:///bfs/photo.jpg",
            "not a url",
        ] {
            assert_eq!(thumbnail_url(skip, 96), None, "{skip}");
        }
    }

    #[tokio::test]
    async fn thumbnail_requests_coalesce_and_never_replace_the_original() -> Result<()> {
        use std::{io::Read, net::TcpListener, time::Duration};
        let dir = tempfile::tempdir()?;
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let addr = listener.local_addr()?;
        let mut previews = Previews::new(dir.path().to_owned())?;
        previews.http = reqwest::Client::builder()
            .no_proxy()
            .resolve("i0.hdslb.com", addr)
            .timeout(Duration::from_secs(4))
            .build()?;
        let url = format!("http://i0.hdslb.com:{}/bfs/item.png?q=1", addr.port());
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            for (status, bytes) in [
                ("200 OK", "RIFF1234WEBPsmall"),
                ("403 Forbidden", ""),
                ("200 OK", "original"),
                ("200 OK", "<html>no thumbnail</html>"),
                ("429 Too Many Requests", ""),
            ] {
                let (mut socket, _) = listener.accept().unwrap();
                let mut req = [0; 4096];
                let n = socket.read(&mut req).unwrap();
                let path = std::str::from_utf8(&req[..n])
                    .unwrap()
                    .split_whitespace()
                    .nth(1)
                    .unwrap();
                tx.send(path.to_owned()).unwrap();
                write!(
                    socket,
                    "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{bytes}",
                    bytes.len()
                )
                .unwrap();
            }
        });
        let (a, b) = tokio::join!(previews.thumbnail(&url, 96), previews.thumbnail(&url, 96));
        let small = a?;
        assert_eq!(small, b?);
        let fallback = previews.thumbnail(&url, 128).await?;
        assert_ne!(small, fallback);
        assert_eq!(fs::read(&fallback)?, b"original");
        assert_eq!(
            fallback,
            previews
                .fetch(&url, DownloadFormat::Original, "png")
                .await?
        );
        assert_eq!(fallback, previews.thumbnail(&url, 160).await?);
        assert!(
            previews
                .thumbnail(&url, 192)
                .await
                .unwrap_err()
                .to_string()
                .contains("429")
        );
        assert_eq!(
            rx.try_iter().collect::<Vec<_>>(),
            [
                "/bfs/item.png@96w_144h.webp?q=1",
                "/bfs/item.png@128w_192h.webp?q=1",
                "/bfs/item.png?q=1",
                "/bfs/item.png@160w_240h.webp?q=1",
                "/bfs/item.png@192w_288h.webp?q=1",
            ]
        );
        assert_eq!(previews.trim(CAPACITY)?, 25);
        assert_eq!(previews.trim(0)?, 0);
        Ok(())
    }

    #[tokio::test]
    async fn animated_png_loops_with_premultiplied_alpha_and_timing() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("art.img");
        let mut encoder = png::Encoder::new(File::create(&path)?, 1, 1);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_animated(2, 0)?;
        encoder.set_frame_delay(1, 25)?;
        let mut writer = encoder.write_header()?;
        writer.write_image_data(&[255, 0, 12, 128])?;
        writer.write_image_data(&[0, 10, 5, 255])?;
        writer.finish()?;
        let animation = Animation::open(&path)?.unwrap();
        let first = animation.next().await?;
        assert_eq!((first.width, first.height, first.millis), (1, 1, 40));
        assert_eq!(first.rgba, [128, 0, 6, 128]);
        assert_eq!(animation.next().await?.rgba, [0, 10, 5, 255]);
        assert_eq!(animation.next().await?.rgba, first.rgba);
        Ok(())
    }

    #[tokio::test]
    async fn cover_cache_is_shared_trimmed_and_never_deletes_user_files() -> Result<()> {
        use std::{io::Read, net::TcpListener};
        let dir = tempfile::tempdir()?;
        let root = dir.path();
        fs::write(root.join("keep.png"), b"keep")?;
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let url = format!("http://{}/picture", listener.local_addr()?);
        let server = std::thread::spawn(move || {
            let (mut socket, _) = listener.accept().unwrap();
            assert!(socket.read(&mut [0u8; 4096]).unwrap() > 0);
            socket
                .write_all(
                    b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\ncover",
                )
                .unwrap();
        });
        let previews = Previews::new(root.to_owned())?;
        let (a, b) = tokio::join!(
            previews.fetch(&url, DownloadFormat::Original, "img"),
            previews.fetch(&url, DownloadFormat::Original, "png")
        );
        assert_eq!(a?, b?);
        server.join().unwrap();
        assert_eq!(previews.trim(CAPACITY)?, 5);
        assert_eq!(previews.trim(0)?, 0);
        assert!(root.join("keep.png").exists());
        Ok(())
    }
}
