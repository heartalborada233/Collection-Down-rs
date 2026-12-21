use crate::api::{Preferences, TaskView};
use anyhow::{Result, anyhow, ensure};
use collection_core::{
    bili::{archive::Archive, core::BiliSimpleClient},
    preview::{Animation, Previews},
    queue::{FileSpec, Manager, Snapshot},
    settings::Settings,
};
use std::{
    fs,
    path::PathBuf,
    sync::{Arc, LazyLock, Mutex as SyncMutex, OnceLock, atomic::AtomicU32},
    time::{Duration, Instant},
};
use tokio::{
    runtime::Runtime,
    sync::{Mutex, Notify, RwLock, watch},
};

pub(crate) static RUNTIME: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .worker_threads(3)
        .build()
        .expect("runtime")
});
static ENGINE: OnceLock<Backend> = OnceLock::new();
static START: SyncMutex<()> = SyncMutex::new(());

#[derive(Default)]
pub(crate) struct Selection {
    pub version: u32,
    pub files: Vec<FileSpec>,
    pub kinds: Vec<u32>,
}

pub(crate) struct Backend {
    pub data: PathBuf,
    pub downloads: Mutex<Manager>,
    pub client: BiliSimpleClient,
    pub previews: Previews,
    pub animations: SyncMutex<std::collections::HashMap<u32, Arc<Animation>>>,
    pub archive: Mutex<Option<(Instant, Arc<Archive>)>>,
    pub catalog: RwLock<Selection>,
    pub interrupt: watch::Sender<()>,
    pub generation: AtomicU32,
    pub events: watch::Sender<Vec<TaskView>>,
    pub wake: Notify,
    pub config: PathBuf,
    pub updates: collection_core::updates::Service,
    pub theme: SyncMutex<String>,
    pub warning: String,
    pub mobile: bool,
}

pub(crate) fn engine() -> Result<&'static Backend> {
    ENGINE.get().ok_or_else(|| anyhow!("应用尚未初始化"))
}

pub(crate) fn bootstrap(
    data: PathBuf,
    downloads: PathBuf,
    mobile: bool,
) -> Result<&'static Backend> {
    let _guard = START.lock().map_err(|_| anyhow!("初始化失败"))?;
    if let Some(e) = ENGINE.get() {
        return Ok(e);
    }
    fs::create_dir_all(&data)?;
    let config = if mobile || cfg!(target_os = "ios") {
        data.join("config.toml")
    } else {
        Settings::path()?
    };
    let (mut settings, warning) = match Settings::load_at(&config) {
        Ok(value) => (value, String::new()),
        Err(err) => (
            Settings::default(),
            format!("配置读取失败，暂用默认值 · {err}"),
        ),
    };
    if mobile {
        settings.directory = data.join("staging");
    } else if cfg!(target_os = "ios") {
        settings.directory = downloads;
    } else if !settings.directory.is_absolute() {
        settings.directory = if config.is_file() {
            std::env::current_dir()?.join(settings.directory)
        } else {
            downloads.join("Collection Down")
        };
    }
    let read = |file: &str| fs::read_to_string(data.join(file)).unwrap_or_default();
    let tree = read("output-tree");
    let theme = match read("theme").as_str() {
        "light" => "light",
        "dark" => "dark",
        _ => "system",
    }
    .to_owned();
    let manager = Manager::open(&data.join("tasks.sqlite"), settings, mobile, tree)?;
    let events = watch::channel(views(manager.snapshots())).0;
    let previews = Previews::new(data.join("previews"))?;
    let state = Backend {
        updates: collection_core::updates::Service::new(
            &config,
            collection_core::updates::Client::Gui,
            env!("COLLECTION_APP_VERSION"),
        )?,
        data,
        config,
        downloads: Mutex::new(manager),
        theme: SyncMutex::new(theme),
        warning,
        mobile,
        client: BiliSimpleClient::new(),
        previews,
        archive: Mutex::new(None),
        animations: SyncMutex::default(),
        catalog: RwLock::default(),
        interrupt: watch::channel(()).0,
        generation: AtomicU32::new(0),
        events,
        wake: Notify::new(),
    };
    ENGINE.set(state).map_err(|_| anyhow!("初始化冲突"))?;
    let state = engine()?;
    RUNTIME.spawn(state.run());
    Ok(state)
}

fn views(rows: Vec<Snapshot>) -> Vec<TaskView> {
    rows.into_iter()
        .map(|v| TaskView {
            id: v.id.to_string(),
            path: v.path,
            relative: v.relative,
            uri: v.uri,
            state: v.state,
            error: v.error,
            created: v.created as i64,
            speed: v.speed as i64,
            total: v.total as i64,
            written: v.written as i64,
            frame: v.frame,
            frames: v.frames,
            fraction: v.fraction,
        })
        .collect()
}

impl Backend {
    pub async fn preferences(&self) -> Preferences {
        let queue = self.downloads.lock().await;
        let s = &queue.settings;
        Preferences {
            directory: s.directory.to_string_lossy().into_owned(),
            tree: queue.tree.clone(),
            concurrent: s.concurrent_files as u32,
            connections: s.connections_per_file as u32,
            retries: s.retries,
            overwrite: s.overwrite,
            theme: self.theme.lock().unwrap().clone(),
            warning: self.warning.clone(),
        }
    }
    pub async fn save(&self, p: Preferences) -> Result<()> {
        ensure!(
            matches!(p.theme.as_str(), "system" | "light" | "dark"),
            "无效主题"
        );
        let mut queue = self.downloads.lock().await;
        let directory = if self.mobile {
            queue.settings.directory.clone()
        } else {
            PathBuf::from(p.directory)
        };
        ensure!(directory.is_absolute(), "请选择绝对目录");
        let settings = Settings {
            directory,
            concurrent_files: p.concurrent as usize,
            connections_per_file: p.connections as usize,
            retries: p.retries,
            overwrite: p.overwrite,
        };
        settings.save_at(&self.config)?;
        fs::write(self.data.join("theme"), &p.theme)?;
        fs::write(self.data.join("output-tree"), &p.tree)?;
        *self.theme.lock().unwrap() = p.theme;
        queue.settings = settings;
        queue.tree = p.tree;
        Ok(())
    }
    pub fn publish(&self, queue: &Manager) {
        let rows = views(queue.snapshots());
        self.events.send_if_modified(|prev| {
            if *prev == rows {
                return false;
            }
            *prev = rows;
            true
        });
    }
    async fn run(&'static self) {
        loop {
            let busy = {
                let mut q = self.downloads.lock().await;
                if let Err(error) = q.advance() {
                    eprintln!("任务状态保存失败 · {error}")
                }
                self.publish(&q);
                q.needs_poll()
            };
            if busy {
                tokio::select! {
                    _ = tokio::time::sleep(Duration::from_millis(100)) => {},
                    _ = self.wake.notified() => {},
                }
            } else {
                self.wake.notified().await
            }
        }
    }
    pub async fn control(&self, action: &str, id: Option<i64>) -> Result<u32> {
        let mut q = self.downloads.lock().await;
        let count = match action {
            "background" if cfg!(target_os = "ios") => {
                q.suspend_scheduler().await?;
                0
            }
            "foreground" if cfg!(target_os = "ios") => {
                q.resume_scheduler();
                0
            }
            _ => q.control(action, id).await?,
        };
        self.publish(&q);
        self.wake.notify_one();
        Ok(count as u32)
    }
    pub async fn files(&self, version: u32, indices: Vec<u32>) -> Result<Vec<FileSpec>> {
        let catalog = self.catalog.read().await;
        ensure!(catalog.version == version, "详情已更新，请重新选择");
        indices
            .into_iter()
            .map(|i| {
                catalog
                    .files
                    .get(i as usize)
                    .cloned()
                    .ok_or_else(|| anyhow!("无效资源"))
            })
            .collect()
    }
}
