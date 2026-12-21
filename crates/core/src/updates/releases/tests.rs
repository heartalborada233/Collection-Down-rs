use super::*;
use crate::updates::Service;
use chrono::{Days, Local};
use std::io::{Read, Write};

fn release(tag: &str) -> Release {
    Release {
        tag_name: tag.into(),
        html_url: format!("{PROJECT}/releases/tag/{tag}"),
        draft: false,
        prerelease: false,
        body: Some("版本说明\n修复\u{1b}问题".into()),
        assets: Vec::new(),
    }
}

fn catalog() -> Catalog {
    let mut c = Catalog::default();
    for tag in [
        "v1.10.0",
        "v1.9.9",
        "v1.11.0-rc.10",
        "v1.11.0-rc.2",
        "bad-tag",
    ] {
        c.add(release(tag));
    }
    c.add(Release {
        draft: true,
        ..release("v3.0.0")
    });
    c.add(Release {
        prerelease: true,
        ..release("v1.10.1")
    });
    c
}

#[test]
fn release_precedence_channels_and_drafts() {
    let c = catalog();
    let select = |current: &str, prereleases| {
        c.select(prereleases, &Version::parse(current).unwrap(), Client::Gui)
            .1
    };
    assert_eq!(select("1.9.9", false).unwrap().version, "1.10.0");
    assert_eq!(select("1.10.0-rc.1", false).unwrap().version, "1.10.0");
    assert!(select("1.10.0+9", false).is_none());
    assert!(select("1.11.0-rc.2", false).is_none());
    assert_eq!(select("1.11.0-rc.2", true).unwrap().version, "1.11.0-rc.10");
    assert_eq!(select("1.9.9", true).unwrap().notes, "版本说明\n修复问题");
    assert!(select("3.2.0", true).is_none());
}

#[test]
fn every_published_target_has_the_right_attachment() {
    use Client::*;
    let mut names = std::collections::BTreeSet::new();
    for (client, os, arch, musl, sim, expected) in [
        (Gui, "windows", "x86_64", false, false, "windows-x64.zip"),
        (Gui, "windows", "aarch64", false, false, "windows-arm64.zip"),
        (Gui, "macos", "aarch64", false, false, "macos-universal.zip"),
        (Gui, "ios", "aarch64", false, true, "ios-simulator.zip"),
        (
            Gui,
            "ios",
            "aarch64",
            false,
            false,
            "ios-arm64-unsigned.zip",
        ),
        (Gui, "android", "aarch64", false, false, "android-arm64.apk"),
        (Gui, "android", "x86_64", false, false, "android-x64.apk"),
        (
            Gui,
            "linux",
            "x86_64",
            false,
            false,
            "linux-x64.AppImage linux-x64.tar.gz",
        ),
        (
            Gui,
            "linux",
            "aarch64",
            false,
            false,
            "linux-arm64.AppImage linux-arm64.tar.gz",
        ),
        (
            Tui,
            "windows",
            "x86_64",
            false,
            false,
            "tui-windows-x64.zip",
        ),
        (
            Tui,
            "windows",
            "aarch64",
            false,
            false,
            "tui-windows-arm64.zip",
        ),
        (
            Tui,
            "macos",
            "aarch64",
            false,
            false,
            "tui-macos-arm64.tar.gz",
        ),
        (Tui, "macos", "x86_64", false, false, "tui-macos-x64.tar.gz"),
        (
            Tui,
            "linux",
            "x86_64",
            false,
            false,
            "tui-linux-x64-gnu.tar.gz",
        ),
        (
            Tui,
            "linux",
            "aarch64",
            false,
            false,
            "tui-linux-arm64-gnu.tar.gz",
        ),
        (
            Tui,
            "linux",
            "x86_64",
            true,
            false,
            "tui-linux-x64-musl.tar.gz",
        ),
        (
            Tui,
            "linux",
            "aarch64",
            true,
            false,
            "tui-linux-arm64-musl.tar.gz",
        ),
        (
            Tui,
            "android",
            "aarch64",
            false,
            false,
            "tui-android-termux-arm64.tar.gz",
        ),
    ] {
        let suffixes = targets(client, os, arch, musl, sim);
        assert_eq!(suffixes.join(" "), expected);
        names.extend(suffixes);
    }
    assert_eq!(names.len(), 20);
    let mut r = release("v1.0.0-rc.1");
    let version = Version::parse("1.0.0-rc.1").unwrap();
    for suffix in names {
        let name = format!("Collection-Down-{version}-{suffix}");
        r.assets.push(Asset {
            browser_download_url: format!("{PROJECT}/releases/download/v{version}/{name}"),
            name,
        });
    }
    let gui = || targets(Gui, "windows", "x86_64", false, false);
    assert_eq!(
        r.matching(&version, gui())[0].name,
        "Collection-Down-1.0.0-rc.1-windows-x64.zip"
    );
    let asset = r
        .assets
        .iter_mut()
        .find(|a| a.name.ends_with("rc.1-windows-x64.zip"))
        .unwrap();
    asset.browser_download_url = "https://example.org/wrong.zip".into();
    assert!(r.matching(&version, gui()).is_empty());
    assert!(targets(Tui, "linux", "arm", true, false).is_empty());
    assert!(targets(Tui, "android", "x86_64", false, false).is_empty());
}

async fn offline() -> Result<Catalog, Failure> {
    panic!("unexpected network check")
}

#[tokio::test]
async fn concurrent_clients_share_daily_check_but_not_reminders() {
    let dir = tempfile::tempdir().unwrap();
    let config = dir.path().join("config.toml");
    let gui = Service::new(&config, Client::Gui, "1.0.0").unwrap();
    let tui = Service::new(&config, Client::Tui, "1.0.1").unwrap();
    let now = Local::now();
    let tomorrow = now.checked_add_days(Days::new(1)).unwrap();
    let requests = std::sync::atomic::AtomicUsize::new(0);
    let check = || async {
        requests.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        tokio::time::sleep(Duration::from_millis(10)).await;
        Ok(catalog())
    };
    let (a, b) = tokio::join!(
        gui.check_with(false, now, check()),
        tui.check_with(false, now, check())
    );
    assert!(a.unwrap().notify && b.unwrap().notify);
    assert_eq!(requests.load(std::sync::atomic::Ordering::SeqCst), 1);
    assert!(!tui.check_with(false, now, offline()).await.unwrap().notify);
    gui.skip("1.10.0").unwrap();
    assert!(
        !gui.check_with(false, tomorrow, check())
            .await
            .unwrap()
            .notify
    );
    assert!(
        tui.check_with(false, tomorrow, offline())
            .await
            .unwrap()
            .notify
    );
    assert!(
        gui.check_with(true, tomorrow, check())
            .await
            .unwrap()
            .update
            .is_some()
    );
    tui.preferences(Some(false), Some(true)).unwrap();
    let snapshot = gui.check_with(false, tomorrow, offline()).await.unwrap();
    assert!(!snapshot.automatic);
    assert_eq!(snapshot.update.unwrap().version, "1.11.0-rc.10");
    assert!(
        gui.check_with(true, tomorrow, check())
            .await
            .unwrap()
            .update
            .is_some()
    );
    assert!(!config.exists());
}

#[tokio::test]
async fn failure_counts_once_but_manual_retry_recovers() {
    let dir = tempfile::tempdir().unwrap();
    let service = Service::new(&dir.path().join("config.toml"), Client::Gui, "0.1.0").unwrap();
    let now = Local::now();
    let initial = service.load().unwrap();
    assert!(initial.automatic && !initial.prereleases);
    assert!(
        service
            .check_with(false, now, async { Err("offline".into()) })
            .await
            .is_err()
    );
    assert!(
        !service
            .check_with(false, now, offline())
            .await
            .unwrap()
            .notify
    );
    assert_eq!(
        service
            .check_with(true, now, async { Ok(Catalog::default()) })
            .await
            .unwrap()
            .status,
        "当前渠道暂无公开版本"
    );
    let limited = async {
        Err(Failure {
            message: "limited".into(),
            retry_at: now.timestamp() + 120,
        })
    };
    assert!(
        service
            .check_with(true, now, limited)
            .await
            .unwrap_err()
            .contains("受限")
    );
    assert!(
        service
            .check_with(true, now, offline())
            .await
            .unwrap_err()
            .contains("受限")
    );
    std::fs::write(dir.path().join("updates/state.json"), "broken").unwrap();
    assert!(
        service
            .check_with(false, now, offline())
            .await
            .unwrap_err()
            .contains("损坏")
    );
}

async fn mock(responses: Vec<(&'static str, String)>) -> Result<Catalog, Failure> {
    let server = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/releases", server.local_addr().unwrap());
    let worker = std::thread::spawn(move || {
        for (i, (status, body)) in responses.into_iter().enumerate() {
            let (mut stream, _) = server.accept().unwrap();
            let mut buf = [0; 4096];
            let n = stream.read(&mut buf).unwrap();
            let request = String::from_utf8_lossy(&buf[..n]);
            assert!(request.contains(&format!("?per_page=100&page={} ", i + 1)));
            assert!(
                request
                    .to_lowercase()
                    .contains("user-agent: collection-down/")
            );
            write!(
                stream,
                "HTTP/1.1 {status}\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{body}",
                body.len()
            )
            .unwrap();
        }
    });
    let result = fetch_from(&Version::new(0, 1, 0), &url).await;
    worker.join().unwrap();
    result
}

#[tokio::test]
async fn http_pagination_errors_and_empty_response() {
    let c = mock(vec![
        (
            "200 OK\r\nLink: <https://example.invalid>; rel=\"next\"",
            "[]".into(),
        ),
        (
            "200 OK",
            serde_json::to_string(&[release("v1.0.0")]).unwrap(),
        ),
    ])
    .await
    .ok()
    .unwrap();
    assert!(c.stable.is_some());
    assert!(
        mock(vec![("200 OK", "[]".into())])
            .await
            .ok()
            .unwrap()
            .stable
            .is_none()
    );
    assert!(mock(vec![("200 OK", "oops".into())]).await.is_err());
    assert!(
        mock(vec![("404 Not Found", "".into())])
            .await
            .unwrap_err()
            .message
            .contains("404")
    );
    assert!(
        mock(vec![("429 Limited\r\nRetry-After: 120", "".into())])
            .await
            .unwrap_err()
            .retry_at
            > chrono::Utc::now().timestamp()
    );
}
