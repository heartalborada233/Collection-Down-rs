use super::*;
use std::{
    fs,
    io::{Read, Write},
    net::TcpListener,
    time::Duration,
};
use tempfile::TempDir;

fn queue(dir: &TempDir, mobile: bool) -> Manager {
    Manager::open(
        &dir.path().join("tasks.db"),
        Settings {
            directory: dir.path().to_owned(),
            concurrent_files: 1,
            retries: 0,
            ..Default::default()
        },
        mobile,
        "content://test/tree".into(),
    )
    .unwrap()
}
fn file(path: &str) -> FileSpec {
    (DownloadRequest::new("file:///invalid", path), None)
}

#[tokio::test]
async fn pause_survives_reopen_and_cancel_cleans_only_sidecars() -> Result<()> {
    let dir = TempDir::new()?;
    let mut first = queue(&dir, false);
    assert_eq!(first.enqueue(vec![file("任务.png"), file("任务.png")])?, 1);
    let id = first.snapshots()[0].id;
    let out = dir.path().join("任务.png");
    fs::write(&out, "already here")?;
    for suffix in [".part", ".part.json", ".part.tmp"] {
        fs::write(sidecar(&out, suffix), "temp")?;
    }
    assert_eq!(first.control("pause", Some(id)).await?, 1);
    assert_eq!(first.enqueue(vec![file("任务.png")])?, 0);
    drop(first);
    let mut next = queue(&dir, false);
    assert_eq!(next.snapshots()[0].state, "paused");
    assert!(sidecar(&out, ".part").exists());
    assert_eq!(next.control("clear", None).await?, 0);
    assert_eq!(next.control("cancel", Some(id)).await?, 1);
    for suffix in [".part", ".part.json", ".part.tmp"] {
        assert!(!sidecar(&out, suffix).exists());
    }
    assert_eq!(fs::read_to_string(out)?, "already here");
    assert_eq!(next.control("clear", None).await?, 1);
    drop(next);
    assert!(queue(&dir, false).snapshots().is_empty());
    Ok(())
}

#[tokio::test]
async fn export_recovery_keeps_private_copy_until_acknowledged() -> Result<()> {
    let dir = TempDir::new()?;
    let mut q = queue(&dir, true);
    q.enqueue(vec![file("star.webp")])?;
    let path = dir.path().join("star.webp");
    fs::write(&path, b"rendered")?;
    q.advance()?;
    assert_eq!(q.snapshots()[0].state, "waiting");
    q.mobile_enabled(true);
    q.advance()?;
    let item = q.next_export().unwrap();
    assert_eq!(item.tree, "content://test/tree");
    drop(q);
    let mut restored = queue(&dir, true);
    restored.mobile_enabled(true);
    assert_eq!(restored.next_export().unwrap().id, item.id);
    restored.finish_export(item.id, String::new(), false, "permission".into())?;
    assert!(path.exists());
    restored.control("retry", Some(item.id)).await?;
    restored.advance()?;
    assert_eq!(restored.snapshots()[0].state, "exporting");
    restored.finish_export(item.id, "content://saved".into(), false, String::new())?;
    assert!(!path.exists());
    drop(restored);
    let row = queue(&dir, true).snapshots().pop().unwrap();
    assert_eq!(row.uri, "content://saved");
    assert_eq!(row.state, "done");
    Ok(())
}

#[tokio::test]
async fn invalid_batch_rolls_back_and_running_task_recovers() -> Result<()> {
    let dir = TempDir::new()?;
    let mut q = queue(&dir, false);
    assert!(q.enqueue(vec![file("valid"), file("../bad")]).is_err());
    assert!(q.snapshots().is_empty());
    q.enqueue(vec![file("ok1"), file("ok2")])?;
    q.advance()?;
    assert_eq!(q.snapshots()[1].state, "running");
    assert_eq!(q.snapshots()[0].state, "waiting");
    drop(q);
    let mut q = queue(&dir, false);
    assert_eq!(q.snapshots().len(), 2);
    assert!(q.snapshots().iter().all(|t| t.state == "waiting"));
    for _ in 0..6 {
        q.advance()?;
        tokio::task::yield_now().await;
    }
    assert!(q.snapshots().iter().all(|t| t.state == "failed"));
    assert_eq!(q.control("retry", None).await?, 2);
    Ok(())
}

#[tokio::test]
async fn worker_reaches_done_and_does_not_redownload_existing_files() -> Result<()> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let url = format!("http://{}/raw", listener.local_addr()?);
    let server = std::thread::spawn(move || {
        for _ in 0..2 {
            let (mut socket, _) = listener.accept().unwrap();
            assert!(socket.read(&mut [0u8; 2048]).unwrap() > 0);
            socket
                .write_all(
                    b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhello",
                )
                .unwrap();
        }
    });
    let dir = TempDir::new()?;
    let mut q = queue(&dir, false);
    for state in ["done", "skipped"] {
        q.enqueue(vec![(DownloadRequest::new(&url, "dir/hello.png"), None)])?;
        tokio::time::timeout(Duration::from_secs(6), async {
            while q.active() {
                q.advance().unwrap();
                tokio::time::sleep(Duration::from_millis(15)).await;
            }
        })
        .await?;
        assert_eq!(q.snapshots()[0].state, state);
    }
    server.join().unwrap();
    assert_eq!(
        fs::read_to_string(dir.path().join("dir/hello.png"))?,
        "hello"
    );
    Ok(())
}

#[tokio::test]
async fn android_skips_public_file_before_opening_network_and_ignores_stale_checks() -> Result<()> {
    let dir = TempDir::new()?;
    let mut q = queue(&dir, true);
    q.enqueue(vec![file("old.png"), file("new.png")])?;
    q.mobile_enabled(true);
    q.advance()?;
    let checks = q.pending_checks();
    assert_eq!(checks.len(), 2);
    assert!(q.snapshots().iter().all(|item| item.state == "waiting"));
    q.checked(
        checks[0].id,
        "content://public/123".into(),
        123,
        String::new(),
    );
    q.control("pause", Some(checks[1].id)).await?;
    q.checked(checks[1].id, "content://ignored".into(), 93, String::new());
    q.advance()?;
    drop(q);
    let mut q = queue(&dir, true);
    let rows = q.snapshots();
    assert_eq!(
        (&rows[1].state[..], rows[1].written, &rows[1].uri[..]),
        ("skipped", 123, "content://public/123")
    );
    assert_eq!(rows[0].state, "paused");
    assert_eq!(q.control("resume", None).await?, 1);
    q.checked(checks[1].id, String::new(), 0, String::new());
    q.mobile_enabled(true);
    q.advance()?;
    assert_eq!(q.snapshots()[0].state, "running");
    Ok(())
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn pause_checkpoints_even_a_partial_chunk_and_reopens_at_exact_offset() -> Result<()> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let url = format!("http://{}/raw", listener.local_addr()?);
    let (release, wait) = std::sync::mpsc::channel::<()>();
    let server = std::thread::spawn(move || {
        for (n, (range, bytes)) in [("0-0", "a"), ("0-5", "abc"), ("0-0", "a"), ("3-5", "def")]
            .into_iter()
            .enumerate()
        {
            let (mut socket, _) = listener.accept().unwrap();
            let mut buf = [0u8; 4096];
            let count = socket.read(&mut buf).unwrap();
            let request = String::from_utf8_lossy(&buf[..count]).to_lowercase();
            assert!(
                request.contains(&format!("range: bytes={range}\r\n")),
                "{request}"
            );
            let length = if n == 1 { 6 } else { bytes.len() };
            write!(socket,"HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {range}/6\r\nContent-Length: {length}\r\nETag: \"stable\"\r\nConnection: close\r\n\r\n{bytes}").unwrap();
            if n == 1 {
                wait.recv_timeout(Duration::from_secs(7)).unwrap();
            }
        }
    });
    let dir = TempDir::new()?;
    let mut q = queue(&dir, false);
    q.enqueue(vec![(DownloadRequest::new(&url, "resume.png"), None)])?;
    tokio::time::timeout(Duration::from_secs(6), async {
        loop {
            q.advance().unwrap();
            if q.snapshots()[0].written == 3 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
    })
    .await?;
    q.control("pause", None).await?;
    release.send(())?;
    assert!(dir.path().join("resume.png.part.json").exists());
    drop(q);
    let mut q = queue(&dir, false);
    assert_eq!(q.snapshots()[0].written, 3);
    q.control("resume", None).await?;
    tokio::time::timeout(Duration::from_secs(6), async {
        while q.active() {
            q.advance().unwrap();
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
    })
    .await?;
    assert_eq!(q.snapshots()[0].state, "done");
    server.join().unwrap();
    assert_eq!(fs::read_to_string(dir.path().join("resume.png"))?, "abcdef");
    Ok(())
}

#[tokio::test]
async fn scheduler_interruption_never_resumes_a_user_paused_task() -> Result<()> {
    let dir = TempDir::new()?;
    let mut q = queue(&dir, true);
    q.enqueue(vec![file("manual.webp"), file("network.png")])?;
    let manual = q.snapshots()[1].id;
    q.control("pause", Some(manual)).await?;
    q.mobile_enabled(true);
    let check = q.pending_checks().pop().unwrap();
    q.checked(check.id, String::new(), 0, String::new());
    q.advance()?;
    assert_eq!(q.snapshots()[0].state, "running");
    q.suspend_mobile().await?;
    assert!(!q.needs_poll());
    drop(q);
    let mut q = queue(&dir, true);
    q.mobile_enabled(true);
    q.advance()?;
    let rows = q.snapshots();
    assert_eq!(rows[0].state, "waiting");
    assert_eq!(rows[1].state, "paused");
    assert_eq!(q.pending_checks().len(), 1);
    assert_eq!(q.pending_checks()[0].id, check.id);
    Ok(())
}

#[tokio::test]
async fn direct_storage_can_suspend_without_android_export_checks() -> Result<()> {
    let dir = TempDir::new()?;
    let mut q = queue(&dir, false);
    q.enqueue(vec![file("manual.webp"), file("network.png")])?;
    let manual = q.snapshots()[1].id;
    q.control("pause", Some(manual)).await?;
    q.suspend_scheduler().await?;
    q.advance()?;
    assert_eq!(q.snapshots()[0].state, "waiting");
    assert!(!q.needs_poll());
    q.resume_scheduler();
    q.advance()?;
    assert_eq!(q.snapshots()[0].state, "running");
    q.suspend_scheduler().await?;
    assert_eq!(q.snapshots()[1].state, "paused");
    assert!(q.pending_checks().is_empty());
    Ok(())
}
