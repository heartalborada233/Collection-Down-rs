//! Flutter boundary. Domain IDs remain decimal strings, with a generation guard on catalog indices.
use crate::{
    backend::{Selection, bootstrap, engine},
    frb_generated::StreamSink,
};
use anyhow::{Result, anyhow, ensure};
use collection_core::{
    bili::{archive::Archive, data::SearchItemType},
    downloader::DownloadFormat,
    preview::{Animation, user_agent},
    resource::{Catalog, Node, Target},
};
use std::{
    path::PathBuf,
    sync::{Arc, atomic::Ordering},
    time::{Duration, Instant},
};

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

pub struct Preferences {
    pub directory: String,
    pub tree: String,
    pub concurrent: u32,
    pub connections: u32,
    pub retries: u32,
    pub overwrite: bool,
    pub theme: String,
    pub warning: String,
}

pub struct SearchHit {
    pub id: String,
    pub name: String,
    pub suit: bool,
    pub cover: String,
}
pub struct ArchivePage {
    pub source: String,
    pub total: u32,
    pub results: Vec<SearchHit>,
}
pub struct ResourceView {
    pub name: String,
    pub key: String,
    pub depth: u32,
    pub width: u32,
    pub height: u32,
    pub assets: Vec<AssetView>,
}
pub struct AssetView {
    pub index: u32,
    pub kind: u32,
    pub label: String,
    pub format: String,
    pub relative: String,
    pub thumbnail: String,
}
pub struct CatalogView {
    pub version: u32,
    pub title: String,
    pub rows: Vec<ResourceView>,
    pub warnings: Vec<String>,
}
pub struct DownloadPlan {
    pub counts: Vec<u32>,
    pub directory: String,
}
#[derive(Clone, PartialEq)]
pub struct TaskView {
    pub id: String,
    pub path: String,
    pub relative: String,
    pub uri: String,
    pub state: String,
    pub error: String,
    pub speed: i64,
    pub total: i64,
    pub written: i64,
    pub created: i64,
    pub frame: u32,
    pub frames: u32,
    pub fraction: f64,
}
pub struct PreviewView {
    pub location: String,
    pub mirrors: Vec<String>,
    pub agent: String,
}
pub struct AnimationFrame {
    pub width: u32,
    pub height: u32,
    pub millis: u32,
    pub bytes: Vec<u8>,
}

pub async fn initialize(data: String, downloads: String) -> Result<Preferences> {
    Ok(
        bootstrap(data.into(), downloads.into(), cfg!(target_os = "android"))?
            .preferences()
            .await,
    )
}
pub async fn get_settings() -> Result<Preferences> {
    Ok(engine()?.preferences().await)
}
pub async fn save_settings(settings: Preferences) -> Result<()> {
    engine()?.save(settings).await
}

/// Only query operations subscribe here, so cancelling a search never
/// interrupts the independent download runtime or a playing video.
#[flutter_rust_bridge::frb(sync)]
pub fn cancel_query() {
    if let Ok(e) = engine() {
        e.generation.fetch_add(1, Ordering::SeqCst);
        e.interrupt.send_replace(());
    }
}

pub async fn search(keyword: String, page: u32) -> Result<Vec<SearchHit>> {
    ensure!(!keyword.trim().is_empty() && page > 0, "请输入搜索关键词");
    let e = engine()?;
    let mut interrupt = e.interrupt.subscribe();
    let items = tokio::select! {
        result = e.client.search(keyword.trim(), page) => result?,
        _ = interrupt.changed() => anyhow::bail!("已取消搜索"),
    };
    Ok(items
        .into_iter()
        .map(|item| SearchHit {
            id: item.id.to_string(),
            name: item.name,
            suit: item.properties.item_type == SearchItemType::SUIT,
            cover: item.properties.cover,
        })
        .collect())
}

pub async fn load_archive(refresh: bool) -> Result<String> {
    let e = engine()?;
    let mut interrupt = e.interrupt.subscribe();
    let mut cache = e.archive.lock().await;
    if !refresh
        && let Some((age, index)) = cache.as_ref()
        && age.elapsed() < Duration::from_secs(600)
    {
        return Ok(index.source().into());
    }
    let index = tokio::select! {
        result = Archive::load(&e.client, cache.as_ref().map(|(_, index)| index.clone())) => result?,
        _ = interrupt.changed() => anyhow::bail!("已取消索引加载"),
    };
    let source = index.source().to_owned();
    *cache = Some((Instant::now(), index));
    Ok(source)
}

pub async fn search_archive(keyword: String, page: u32) -> Result<ArchivePage> {
    let cache = engine()?.archive.lock().await;
    let (_, archive) = cache.as_ref().ok_or_else(|| anyhow!("请先加载索引"))?;
    let matches = archive.find(&keyword);
    let total = matches.len() as u32;
    let results = matches
        .into_iter()
        .skip(page.saturating_sub(1) as usize * 60)
        .take(60)
        .map(|i| {
            let row = &archive.rows[i];
            SearchHit {
                id: row.id.to_string(),
                name: row.name.clone(),
                suit: false,
                cover: String::new(),
            }
        })
        .collect();
    Ok(ArchivePage {
        source: archive.source().into(),
        total,
        results,
    })
}

pub async fn get_catalog(id: String, name: String, suit: bool) -> Result<CatalogView> {
    let id = id
        .trim()
        .parse::<u64>()
        .ok()
        .filter(|v| *v > 0)
        .ok_or_else(|| anyhow!("请输入有效的数字 ID"))?;
    let e = engine()?;
    let version = e.generation.fetch_add(1, Ordering::SeqCst) + 1;
    let mut interrupt = e.interrupt.subscribe();
    let catalog = tokio::select! {
    result = Catalog::load(
        &e.client,
        Target {
            id,
            name,
            kind: if suit {
                SearchItemType::SUIT
            } else {
                SearchItemType::DLCACT
            },
        },
    ) => result?,
    _ = interrupt.changed() => anyhow::bail!("已取消详情加载"),
    };
    let files = catalog.all_files();
    let mut rows = vec![];
    let mut i = 0;
    fn visit(
        node: &Node,
        depth: u32,
        parent: &str,
        rows: &mut Vec<ResourceView>,
        index: &mut usize,
        files: &[collection_core::queue::FileSpec],
    ) {
        let key = format!(
            "{parent}/{}:{}",
            node.id,
            node.name.replace('%', "%25").replace('/', "%2F")
        );
        let (width, height) = node.dimensions.unwrap_or_default();
        let assets = node
            .files
            .iter()
            .map(|a| {
                let n = *index;
                *index += 1;
                let (req, _) = &files[n];
                let ext = req
                    .destination
                    .extension()
                    .and_then(|s| s.to_str())
                    .unwrap_or_default();
                let thumbnail = if req.format == DownloadFormat::Original
                    && matches!(ext, "png" | "jpeg" | "webp" | "jpg" | "gif")
                {
                    req.url.clone()
                } else {
                    String::new()
                };
                AssetView {
                    index: n as u32,
                    kind: a.kind as u32,
                    label: a.label.clone(),
                    format: a.format_label(),
                    relative: req.destination.to_string_lossy().replace('\\', "/"),
                    thumbnail,
                }
            })
            .collect();
        if depth > 0 || !node.files.is_empty() {
            rows.push(ResourceView {
                name: node.name.clone(),
                key: key.clone(),
                depth: depth.saturating_sub(1),
                width,
                height,
                assets,
            });
        }
        let mut seen = std::collections::HashMap::new();
        for child in &node.children {
            let ordinal = seen.entry((child.id, &child.name)).or_insert(0);
            let path = format!("{key}/{ordinal}");
            visit(child, depth + 1, &path, rows, index, files);
            *ordinal += 1;
        }
    }
    visit(
        &catalog.root,
        u32::from(!catalog.root.files.is_empty()),
        "",
        &mut rows,
        &mut i,
        &files,
    );
    let kinds = rows
        .iter()
        .flat_map(|row| row.assets.iter().map(|a| a.kind))
        .collect::<Vec<_>>();
    ensure!(kinds.len() == files.len(), "资源清单与文件数不匹配");
    let mut stored = e.catalog.write().await;
    ensure!(
        version == e.generation.load(Ordering::SeqCst),
        "已取消旧请求"
    );
    *stored = Selection {
        version,
        files,
        kinds,
    };
    Ok(CatalogView {
        title: catalog.root.name,
        version,
        rows,
        warnings: catalog.warnings,
    })
}

pub async fn prepare_download(version: u32, indices: Vec<u32>) -> Result<DownloadPlan> {
    let e = engine()?;
    let (counts, base) = {
        let catalog = e.catalog.read().await;
        ensure!(catalog.version == version, "详情已更新，请重新选择");
        let mut counts = vec![0; collection_core::resource::Kind::ALL.len()];
        for &index in &indices {
            let kind = *catalog
                .kinds
                .get(index as usize)
                .ok_or_else(|| anyhow!("无效资源"))?;
            counts[kind as usize] += 1;
        }
        let base = indices
            .first()
            .and_then(|&i| catalog.files.get(i as usize))
            .and_then(|f| f.0.destination.components().next())
            .ok_or_else(|| anyhow!("请选择资源"))?;
        (counts, PathBuf::from(base.as_os_str()))
    };
    let q = e.downloads.lock().await;
    let directory = if e.mobile {
        if q.tree.is_empty() {
            format!(
                "Download/Collection Down/{}",
                base.as_os_str().to_string_lossy()
            )
        } else {
            format!("自定义目录/{}", base.as_os_str().to_string_lossy())
        }
    } else {
        q.settings
            .directory
            .join(base)
            .to_string_lossy()
            .into_owned()
    };
    Ok(DownloadPlan { counts, directory })
}

pub async fn enqueue_downloads(version: u32, indices: Vec<u32>) -> Result<u32> {
    let e = engine()?;
    let files = e.files(version, indices).await?;
    let mut q = e.downloads.lock().await;
    let n = q.enqueue(files)?;
    e.publish(&q);
    e.wake.notify_one();
    Ok(n as u32)
}

pub async fn watch_downloads(sink: StreamSink<Vec<TaskView>>) -> Result<()> {
    let mut receiver = engine()?.events.subscribe();
    loop {
        if sink.add(receiver.borrow_and_update().clone()).is_err() {
            break;
        }
        if receiver.changed().await.is_err() {
            break;
        }
    }
    Ok(())
}
pub async fn control(action: String, id: Option<String>) -> Result<u32> {
    engine()?
        .control(&action, id.map(|id| id.parse()).transpose()?)
        .await
}
pub async fn thumbnail(url: String, width: u32) -> Result<String> {
    Ok(engine()?
        .previews
        .thumbnail(&url, width)
        .await?
        .to_string_lossy()
        .into_owned())
}
pub fn cache_size(clear: bool) -> Result<i64> {
    Ok(engine()?
        .previews
        .trim(if clear { 0 } else { 512 * 1024 * 1024 })? as i64)
}
pub async fn get_preview(version: u32, index: u32, refresh: bool) -> Result<PreviewView> {
    let e = engine()?;
    let spec = e.files(version, vec![index]).await?.pop().unwrap();
    let req = &spec.0;
    let rel = req.destination.to_string_lossy().replace('\\', "/");
    let local = e
        .downloads
        .lock()
        .await
        .settings
        .directory
        .join(&req.destination);
    let ext = req
        .destination
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or_default();
    let mut view = PreviewView {
        location: String::new(),
        mirrors: vec![],
        agent: user_agent().into(),
    };
    if !refresh && local.is_file() {
        view.location = local.to_string_lossy().into_owned();
    } else if !refresh
        && let Some(previous) = e.events.borrow().iter().find_map(|row| {
            if row.relative != rel || !matches!(row.state.as_str(), "done" | "skipped") {
                return None;
            }
            if e.mobile {
                (!row.uri.is_empty()).then(|| row.uri.clone())
            } else {
                std::path::Path::new(&row.path)
                    .is_file()
                    .then(|| row.path.clone())
            }
        })
    {
        // The selected download directory can change after an export.
        view.location = previous;
    } else if matches!(ext, "mp4" | "webm" | "mov" | "m4v") {
        let mut links = e
            .previews
            .video(&e.client, spec, refresh)
            .await?
            .into_iter();
        view.location = links.next().unwrap();
        view.mirrors = links.collect();
    } else {
        view.location = e
            .previews
            .fetch(&req.url, req.format, ext)
            .await?
            .to_string_lossy()
            .into_owned();
    }
    Ok(view)
}

pub fn open_animation(path: String, token: u32) -> Result<bool> {
    let Some(anim) = Animation::open(&PathBuf::from(path))? else {
        return Ok(false);
    };
    engine()?
        .animations
        .lock()
        .unwrap()
        .insert(token, Arc::new(anim));
    Ok(true)
}
pub async fn next_frame(token: u32) -> Result<AnimationFrame> {
    let anim = engine()?
        .animations
        .lock()
        .unwrap()
        .get(&token)
        .cloned()
        .ok_or_else(|| anyhow!("预览已关闭"))?;
    let frame = anim.next().await?;
    Ok(AnimationFrame {
        width: frame.width,
        height: frame.height,
        millis: frame.millis,
        bytes: frame.rgba,
    })
}
pub fn close_animation(token: u32) -> Result<()> {
    engine()?.animations.lock().unwrap().remove(&token);
    Ok(())
}

pub struct UpdateView {
    pub current: String,
    pub automatic: bool,
    pub prereleases: bool,
    pub last_checked: String,
    pub status: String,
    pub notify: bool,
    pub release: Option<ReleaseView>,
}

pub struct ReleaseView {
    pub version: String,
    pub notes: String,
    pub url: String,
    pub downloads: Vec<DownloadLink>,
}

pub struct DownloadLink {
    pub name: String,
    pub url: String,
}

impl From<collection_core::updates::View> for UpdateView {
    fn from(view: collection_core::updates::View) -> Self {
        Self {
            current: view.current,
            automatic: view.automatic,
            prereleases: view.prereleases,
            last_checked: view.last_checked,
            status: view.status,
            notify: view.notify,
            release: view.update.map(|r| ReleaseView {
                version: r.version,
                notes: r.notes,
                url: r.url,
                downloads: r
                    .downloads
                    .into_iter()
                    .map(|d| DownloadLink {
                        name: d.name,
                        url: d.url,
                    })
                    .collect(),
            }),
        }
    }
}

pub async fn get_update_state() -> Result<UpdateView> {
    Ok(engine()?.updates.load()?.into())
}

pub async fn set_update_preferences(
    automatic: Option<bool>,
    prereleases: Option<bool>,
) -> Result<UpdateView> {
    Ok(engine()?
        .updates
        .preferences(automatic, prereleases)?
        .into())
}

pub async fn check_updates(manual: bool) -> Result<UpdateView> {
    let backend = engine()?;
    // XCTest injects launch variables into the native process. Dart's
    // Platform.environment may not expose them on iOS.
    if !manual
        && (!backend.warning.is_empty()
            || std::env::var("COLLECTION_DOWN_NO_AUTO_CHECK").as_deref() == Ok("1"))
    {
        return get_update_state().await;
    }
    Ok(backend
        .updates
        .check(manual)
        .await
        .map_err(|message| anyhow!(message))?
        .into())
}

pub async fn skip_update(version: String) -> Result<UpdateView> {
    Ok(engine()?.updates.skip(&version)?.into())
}
