use super::{
    Downloader,
    config::DownloadConfig,
    meta::{DownloadMeta, META_VERSION, build_chunks, sidecar},
    request::DownloadRequest,
};
use std::{
    io::{Read, Seek, SeekFrom, Write},
    net::{SocketAddr, TcpListener},
    path::PathBuf,
    sync::{Arc as StdArc, Mutex as StdMutex},
    thread,
    time::Duration,
};

const CHUNK_SIZE: u64 = 64 * 1024;

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn stream_progress_retries_probe_and_keeps_old_file_until_complete() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/stream", listener.local_addr().unwrap());
    let (release, wait) = std::sync::mpsc::channel();
    let server = thread::spawn(move || {
        for attempt in 0..3 {
            let (mut socket, _) = listener.accept().unwrap();
            let mut request = [0; 2048];
            assert!(socket.read(&mut request).unwrap() > 0);
            match attempt {
                0 => socket
                    .write_all(
                        b"HTTP/1.1 503 Busy\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                    )
                    .unwrap(),
                1 => socket
                    .write_all(
                        b"HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\nabcdef",
                    )
                    .unwrap(),
                _ => {
                    socket
                        .write_all(
                            b"HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\nabc",
                        )
                        .unwrap();
                    wait.recv_timeout(Duration::from_secs(5)).unwrap();
                    socket.write_all(b"def").unwrap();
                }
            }
        }
    });
    let dir = test_dir("stream");
    let destination = dir.join("中文.bin");
    std::fs::write(&destination, b"original").unwrap();
    let downloader = Downloader::new(DownloadConfig {
        overwrite: true,
        ..test_config()
    })
    .unwrap();
    let (tx, mut rx) = tokio::sync::watch::channel(super::DownloadProgress::default());
    let request = DownloadRequest::new(url, &destination);
    let handle = tokio::spawn(async move { downloader.download_with_progress(request, tx).await });
    let halfway = *tokio::time::timeout(Duration::from_secs(5), rx.wait_for(|p| p.written == 3))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(halfway.total, 6);
    assert_eq!(std::fs::read(&destination).unwrap(), b"original");
    release.send(()).unwrap();
    handle.await.unwrap().unwrap();
    server.join().unwrap();
    assert_eq!(rx.borrow().written, 6);
    assert_eq!(std::fs::read(&destination).unwrap(), b"abcdef");
    std::fs::remove_dir_all(dir).unwrap();
}

#[tokio::test]
async fn failed_overwrite_keeps_the_existing_file() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/missing", listener.local_addr().unwrap());
    let server = thread::spawn(move || {
        let (mut socket, _) = listener.accept().unwrap();
        let mut request = [0; 2048];
        assert!(socket.read(&mut request).unwrap() > 0);
        socket
            .write_all(b"HTTP/1.1 404 Missing\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .unwrap();
    });
    let dir = test_dir("overwrite");
    let destination = dir.join("file.png");
    std::fs::write(&destination, b"original").unwrap();
    let downloader = Downloader::new(DownloadConfig {
        overwrite: true,
        ..test_config()
    })
    .unwrap();
    let result = downloader
        .download(DownloadRequest::new(url, &destination))
        .await;
    server.join().unwrap();
    assert!(matches!(
        result,
        Err(super::DownloadError::HttpStatus { status: 404, .. })
    ));
    assert_eq!(std::fs::read(&destination).unwrap(), b"original");
    std::fs::remove_dir_all(dir).unwrap();
}

fn payload() -> Vec<u8> {
    (0..256 * 1024).map(|index| (index % 251) as u8).collect()
}

fn test_dir(name: &str) -> PathBuf {
    let mut path = std::env::temp_dir();
    path.push(format!(
        "collection-down-rs-downloader-test-{}-{name}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&path);
    std::fs::create_dir_all(&path).unwrap();
    path
}

fn test_config() -> DownloadConfig {
    DownloadConfig {
        connections_per_file: 4,
        max_concurrent_files: 2,
        chunk_size: CHUNK_SIZE,
        max_retries: 1,
        retry_base_delay: Duration::from_millis(1),
        overwrite: false,
    }
}

struct TestServer {
    addr: SocketAddr,
    requests: StdArc<StdMutex<Vec<(u64, u64)>>>,
}

impl TestServer {
    fn start(payload: Vec<u8>) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let payload = StdArc::new(payload);
        let requests = StdArc::new(StdMutex::new(Vec::new()));
        let requests_for_server = StdArc::clone(&requests);

        thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let payload = StdArc::clone(&payload);
                let requests = StdArc::clone(&requests_for_server);

                thread::spawn(move || {
                    let mut request = Vec::new();
                    let mut buffer = [0u8; 1024];

                    loop {
                        let Ok(read) = stream.read(&mut buffer) else {
                            return;
                        };
                        if read == 0 {
                            return;
                        }
                        request.extend_from_slice(&buffer[..read]);
                        if request.windows(4).any(|window| window == b"\r\n\r\n") {
                            break;
                        }
                    }

                    let request = String::from_utf8_lossy(&request);
                    let range = request.lines().find_map(|line| {
                        let lower = line.to_ascii_lowercase();
                        let value = lower.strip_prefix("range: bytes=")?;
                        let (start, end) = value.split_once('-')?;
                        Some((
                            start.trim().parse::<u64>().ok()?,
                            end.trim().parse::<u64>().ok()?,
                        ))
                    });

                    let total = payload.len() as u64;

                    if let Some((start, end)) = range {
                        requests.lock().unwrap().push((start, end));

                        if start >= total {
                            let _ = write!(
                                stream,
                                "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{total}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                            );
                            return;
                        }

                        let end = end.min(total - 1);
                        let body = &payload[start as usize..=end as usize];
                        let headers = format!(
                            "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {start}-{end}/{total}\r\nAccept-Ranges: bytes\r\nETag: \"test-etag\"\r\nConnection: close\r\n\r\n",
                            body.len()
                        );

                        let _ = stream.write_all(headers.as_bytes());
                        let _ = stream.write_all(body);
                    } else {
                        let headers = format!(
                            "HTTP/1.1 200 OK\r\nContent-Length: {total}\r\nAccept-Ranges: bytes\r\nETag: \"test-etag\"\r\nConnection: close\r\n\r\n"
                        );

                        let _ = stream.write_all(headers.as_bytes());
                        let _ = stream.write_all(&payload);
                    }

                    let _ = stream.flush();
                });
            }
        });

        Self { addr, requests }
    }

    fn url(&self, name: &str) -> String {
        format!("http://{}/{name}", self.addr)
    }

    fn ranges(&self) -> Vec<(u64, u64)> {
        self.requests.lock().unwrap().clone()
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn mirror_switch_restarts_a_partial_transfer_and_honors_existing_files() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let primary = format!("http://{}/broken", listener.local_addr().unwrap());
    let failed = thread::spawn(move || {
        for _ in 0..2 {
            let (mut socket, _) = listener.accept().unwrap();
            let mut request = [0; 2048];
            assert!(socket.read(&mut request).unwrap() > 0);
            socket
                .write_all(
                    b"HTTP/1.1 200 OK\r\nContent-Length: 10\r\nConnection: close\r\n\r\nbad!",
                )
                .unwrap();
        }
    });
    let mirror = TestServer::start(b"0123456789".to_vec());
    let unused = TestServer::start(b"wrong file".to_vec());
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("视频.mp4");
    let mut request = DownloadRequest::new(primary, &file);
    request.mirrors = vec![mirror.url("video"), unused.url("video")];
    let downloader = Downloader::new(DownloadConfig {
        max_retries: 0,
        ..test_config()
    })
    .unwrap();
    let (tx, rx) = tokio::sync::watch::channel(super::DownloadProgress::default());
    let summary = downloader
        .download_with_progress(request.clone(), tx)
        .await
        .unwrap();
    failed.join().unwrap();
    assert_eq!(summary.resumed_bytes, 0);
    assert_eq!(rx.borrow().written, 10);
    assert_eq!(std::fs::read(&file).unwrap(), b"0123456789");
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    let ranges = mirror.ranges();
    assert!(!ranges.is_empty());
    assert!(matches!(
        downloader.download(request).await,
        Err(super::DownloadError::AlreadyExists(_))
    ));
    assert_eq!(mirror.ranges(), ranges);
    assert!(unused.ranges().is_empty());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn parallel_lottie_downloads_share_one_note_and_preserve_user_text() {
    let data = br#"{"v":"5.6.4","layers":[]}"#;
    let server = TestServer::start(data.to_vec());
    let dir = tempfile::tempdir().unwrap();
    let note = dir.path().join("readme.txt");
    let downloader = Downloader::new(DownloadConfig {
        overwrite: true,
        ..test_config()
    })
    .unwrap();
    let requests = ["playicon.json", "playicon_1.json"].map(|name| {
        let mut request = DownloadRequest::new(server.url(name), dir.path().join(name));
        request.format = super::DownloadFormat::LottieJson;
        request
    });
    for result in downloader.download_all(requests.to_vec()).await {
        assert_eq!(std::fs::read(result.unwrap().destination).unwrap(), data);
    }
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 3);
    assert!(std::fs::read_to_string(&note).unwrap().contains("Lottie"));
    std::fs::write(&note, "保留我的说明").unwrap();
    downloader.download(requests[0].clone()).await.unwrap();
    assert_eq!(std::fs::read_to_string(note).unwrap(), "保留我的说明");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn svga_exports_atomically_and_skips_an_existing_apng() {
    let data = crate::svga::tests::fixture();
    let server = TestServer::start(data.clone());
    let dir = tempfile::tempdir().unwrap();
    let destination = dir.path().join("点赞.png");
    let mut request = DownloadRequest::new(server.url("thumbup.bin"), &destination);
    request.format = super::DownloadFormat::SvgaToApng;
    let downloader = Downloader::new(test_config()).unwrap();
    let (tx, rx) = tokio::sync::watch::channel(super::DownloadProgress::default());
    let summary = downloader
        .download_with_progress(request.clone(), tx)
        .await
        .unwrap();
    assert_eq!(summary.total_bytes, data.len() as u64);
    let frames = rx.borrow().render.unwrap();
    assert_eq!((frames.written, frames.total), (2, 2));
    let mut expected = Vec::new();
    crate::svga::render_apng(&data, &mut expected).unwrap();
    assert_eq!(std::fs::read(&destination).unwrap(), expected);
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    let before = server.ranges();
    assert!(matches!(
        downloader.download(request).await,
        Err(super::DownloadError::AlreadyExists(_))
    ));
    assert_eq!(server.ranges(), before);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn failed_svga_overwrite_retains_old_file_and_retry_fetches_fresh_input() {
    let bad = TestServer::start(b"invalid svga".to_vec());
    let good = TestServer::start(crate::svga::tests::fixture());
    let dir = tempfile::tempdir().unwrap();
    let destination = dir.path().join("动画.png");
    std::fs::write(&destination, b"existing").unwrap();
    let mut request = DownloadRequest::new(bad.url("animation.svga"), &destination);
    request.format = super::DownloadFormat::SvgaToApng;
    let downloader = Downloader::new(DownloadConfig {
        overwrite: true,
        ..test_config()
    })
    .unwrap();
    assert!(matches!(
        downloader.download(request.clone()).await,
        Err(super::DownloadError::Svga(_))
    ));
    assert_eq!(std::fs::read(&destination).unwrap(), b"existing");
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    request.url = good.url("animation.svga");
    let result = downloader.download(request).await.unwrap();
    assert_eq!(result.resumed_bytes, 0);
    let exported = std::fs::read(destination).unwrap();
    assert!(exported.starts_with(b"\x89PNG\r\n\x1a\n"));
    assert!(exported.windows(4).any(|w| w == b"acTL"));
    assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn downloads_file_with_parallel_ranges() {
    let payload = payload();
    let server = TestServer::start(payload.clone());
    let dir = test_dir("ranges");
    let destination = dir.join("file.bin");
    let downloader = Downloader::new(test_config()).unwrap();

    let summary = downloader
        .download(DownloadRequest::new(server.url("file.bin"), &destination))
        .await
        .unwrap();

    assert_eq!(summary.total_bytes, payload.len() as u64);
    assert_eq!(summary.resumed_bytes, 0);
    assert_eq!(std::fs::read(&destination).unwrap(), payload);
    assert!(!sidecar(&destination, ".part").exists());
    assert!(!sidecar(&destination, ".part.json").exists());

    let data_ranges: Vec<_> = server
        .ranges()
        .into_iter()
        .filter(|range| *range != (0, 0))
        .collect();

    assert!(
        data_ranges.len() >= 2,
        "expected multiple range requests, got {data_ranges:?}"
    );

    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn downloads_multiple_files_concurrently() {
    let payload = payload();
    let server = TestServer::start(payload.clone());
    let dir = test_dir("multiple");
    let first = dir.join("first.bin");
    let second = dir.join("second.bin");
    let downloader = Downloader::new(test_config()).unwrap();

    let results = downloader
        .download_all(vec![
            DownloadRequest::new(server.url("first.bin"), &first),
            DownloadRequest::new(server.url("second.bin"), &second),
        ])
        .await;

    assert_eq!(results.len(), 2);
    for result in results {
        let summary = result.unwrap();
        assert_eq!(summary.total_bytes, payload.len() as u64);
    }

    assert_eq!(std::fs::read(&first).unwrap(), payload);
    assert_eq!(std::fs::read(&second).unwrap(), payload);

    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn resumes_from_saved_chunk_progress() {
    let payload = payload();
    let server = TestServer::start(payload.clone());
    let dir = test_dir("resume");
    let destination = dir.join("file.bin");
    let part_path = sidecar(&destination, ".part");
    let meta_path = sidecar(&destination, ".part.json");
    let url = server.url("file.bin");
    let total = payload.len() as u64;
    let mut chunks = build_chunks(total, CHUNK_SIZE);
    let first_chunk = chunks[0].end - chunks[0].start;
    chunks[0].downloaded = first_chunk;

    let mut file = std::fs::File::create(&part_path).unwrap();
    file.set_len(total).unwrap();
    file.seek(SeekFrom::Start(0)).unwrap();
    file.write_all(&payload[..first_chunk as usize]).unwrap();
    file.flush().unwrap();
    drop(file);

    let meta = DownloadMeta {
        version: META_VERSION,
        url: url.clone(),
        total_size: total,
        etag: Some("\"test-etag\"".into()),
        last_modified: None,
        chunks,
    };
    std::fs::write(&meta_path, serde_json::to_vec(&meta).unwrap()).unwrap();

    let downloader = Downloader::new(test_config()).unwrap();
    let (progress, snapshot) = tokio::sync::watch::channel(super::DownloadProgress::default());
    let summary = downloader
        .download_with_progress(DownloadRequest::new(url, &destination), progress)
        .await
        .unwrap();

    let latest = *snapshot.borrow();
    assert_eq!(latest.resumed, first_chunk);
    assert_eq!(latest.written, total);
    assert_eq!(latest.total, total);
    assert_eq!(summary.resumed_bytes, first_chunk);
    assert_eq!(std::fs::read(&destination).unwrap(), payload);
    assert!(!part_path.exists());
    assert!(!meta_path.exists());

    let data_ranges: Vec<_> = server
        .ranges()
        .into_iter()
        .filter(|range| *range != (0, 0))
        .collect();

    assert!(!data_ranges.is_empty());
    assert!(
        data_ranges.iter().all(|(start, _)| *start >= first_chunk),
        "already completed chunk was requested again: {data_ranges:?}"
    );

    let _ = std::fs::remove_dir_all(&dir);
}
