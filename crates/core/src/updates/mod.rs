//! GitHub update policy shared by the interactive clients, not the download service.
mod releases;

use chrono::{Local, TimeZone};
use releases::{Catalog, Failure};
use semver::Version;
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File, TryLockError},
    io,
    path::{Path, PathBuf},
    time::Duration,
};

pub const PROJECT: &str = "https://github.com/heartalborada233/Collection-Down-rs";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Client {
    Gui,
    Tui,
}

#[derive(Debug, Clone)]
pub struct Download {
    pub name: String,
    pub url: String,
}

#[derive(Debug, Clone)]
pub struct Update {
    pub version: String,
    pub notes: String,
    pub url: String,
    pub downloads: Vec<Download>,
}

#[derive(Debug, Clone)]
pub struct View {
    pub current: String,
    pub automatic: bool,
    pub prereleases: bool,
    pub last_checked: String,
    pub status: String,
    pub update: Option<Update>,
    pub notify: bool,
}

#[derive(Default, Serialize, Deserialize)]
#[serde(default)]
struct Reminder {
    skipped: std::collections::BTreeSet<String>,
    shown: String,
}

#[derive(Serialize, Deserialize, Default)]
#[serde(default)]
struct State {
    // Inverted so a missing file opts into daily checks, but corrupt files never do.
    disabled: bool,
    prereleases: bool,
    attempted: String,
    checked: i64,
    retry_at: i64,
    catalog: Catalog,
    gui: Reminder,
    tui: Reminder,
}

#[derive(Clone)]
pub struct Service {
    client: Client,
    current: Version,
    directory: PathBuf,
}

fn display_time(unix: i64) -> String {
    Local
        .timestamp_opt(unix, 0)
        .single()
        .map(|t| t.format("%Y-%m-%d %H:%M").to_string())
        .unwrap_or_default()
}

fn rate_limit(at: i64) -> String {
    format!("GitHub 请求受限，请于 {} 后重试", display_time(at))
}

impl Service {
    pub fn new(config: &Path, client: Client, version: &str) -> io::Result<Self> {
        Ok(Self {
            client,
            current: Version::parse(version).map_err(io::Error::other)?,
            directory: config.with_file_name("updates"),
        })
    }

    fn lock_file(&self, name: &str) -> io::Result<File> {
        fs::create_dir_all(&self.directory)?;
        File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(self.directory.join(name))
    }

    // Keep prefs and both clients' reminders out of the download settings snapshot.
    // The state lock covers only a local read/modify/replace, never a network call.
    fn state<T>(&self, f: impl FnOnce(&mut State) -> (T, bool)) -> io::Result<T> {
        let lock = self.lock_file("state.lock")?;
        lock.lock()?;
        let path = self.directory.join("state.json");
        let mut state = match fs::read(&path) {
            Ok(data) => serde_json::from_slice(&data).map_err(|_| {
                io::Error::other(format!(
                    "更新配置损坏，请备份并移走 {} 后重试",
                    path.display()
                ))
            })?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => State::default(),
            Err(e) => return Err(e),
        };
        let (value, save) = f(&mut state);
        if save {
            let mut tmp = tempfile::NamedTempFile::new_in(&self.directory)?;
            serde_json::to_writer(&mut tmp, &state)?;
            tmp.persist(&path).map_err(|e| e.error)?;
        }
        Ok(value)
    }

    fn reminder<'a>(&self, state: &'a mut State) -> &'a mut Reminder {
        match self.client {
            Client::Gui => &mut state.gui,
            Client::Tui => &mut state.tui,
        }
    }

    fn view(&self, state: &State) -> View {
        let (status, update) = state
            .catalog
            .select(state.prereleases, &self.current, self.client);
        View {
            current: self.current.to_string(),
            automatic: !state.disabled,
            prereleases: state.prereleases,
            last_checked: if state.checked > 0 {
                display_time(state.checked)
            } else {
                String::new()
            },
            status: if state.checked > 0 {
                status.into()
            } else {
                "尚未检查".into()
            },
            update,
            notify: false,
        }
    }

    pub fn load(&self) -> io::Result<View> {
        self.state(|s| (self.view(s), false))
    }

    pub fn preferences(
        &self,
        automatic: Option<bool>,
        prereleases: Option<bool>,
    ) -> io::Result<View> {
        self.state(|s| {
            if let Some(enabled) = automatic {
                s.disabled = !enabled
            }
            if let Some(include) = prereleases {
                s.prereleases = include
            }
            (self.view(s), true)
        })
    }

    pub fn skip(&self, version: &str) -> io::Result<View> {
        self.state(|s| {
            self.reminder(s).skipped.insert(version.to_owned());
            (self.view(s), true)
        })
    }

    pub async fn check(&self, manual: bool) -> Result<View, String> {
        self.check_with(manual, Local::now(), releases::fetch(&self.current))
            .await
    }

    async fn check_with(
        &self,
        manual: bool,
        now: chrono::DateTime<Local>,
        fetch: impl Future<Output = Result<Catalog, Failure>>,
    ) -> Result<View, String> {
        let storage = |e: io::Error| format!("无法访问更新配置：{e}");
        let today = now.date_naive().to_string();
        if !manual {
            let view = self.load().map_err(storage)?;
            if !view.automatic {
                return Ok(view);
            }
        }
        // One network check across processes. The OS releases the lock even on a crash.
        let guard = self.lock_file("check.lock").map_err(storage)?;
        let mut waited = false;
        let deadline = tokio::time::Instant::now() + Duration::from_secs(20);
        loop {
            match guard.try_lock() {
                Ok(()) => break,
                Err(TryLockError::WouldBlock) => {
                    if tokio::time::Instant::now() >= deadline {
                        return Err("另一个客户端仍在检查，请稍后重试".into());
                    }
                    waited = true;
                    tokio::time::sleep(Duration::from_millis(80)).await;
                }
                Err(TryLockError::Error(e)) => return Err(storage(e)),
            }
        }
        let should_fetch = self
            .state(|s| {
                if !manual && (s.disabled || s.attempted == today) {
                    return (Ok(false), false);
                }
                if s.retry_at > now.timestamp() {
                    return (Err(rate_limit(s.retry_at)), false);
                }
                if waited && s.checked >= now.timestamp() && s.checked > 0 {
                    return (Ok(false), false);
                }
                if !manual {
                    s.attempted = today.clone()
                }
                (Ok(true), !manual)
            })
            .map_err(storage)??;

        let catalog = if should_fetch {
            match fetch.await {
                Ok(value) => Some(value),
                Err(error) => {
                    if error.retry_at > 0 {
                        self.state(|s| {
                            s.retry_at = error.retry_at;
                            ((), true)
                        })
                        .map_err(storage)?;
                        return Err(rate_limit(error.retry_at));
                    }
                    return Err(error.message);
                }
            }
        } else {
            None
        };
        self.state(|s| {
            let mut save = false;
            if let Some(result) = catalog {
                s.catalog = result;
                s.checked = now.timestamp();
                s.retry_at = 0;
                save = true;
            }
            let mut view = self.view(s);
            let fresh = Local
                .timestamp_opt(s.checked, 0)
                .single()
                .is_some_and(|t| t.date_naive() == now.date_naive());
            if !manual
                && view.automatic
                && fresh
                && let Some(update) = &view.update
            {
                let key = format!("{today}:{}", update.version);
                let reminder = self.reminder(s);
                if !reminder.skipped.contains(&update.version) && reminder.shown != key {
                    reminder.shown = key;
                    view.notify = true;
                    save = true;
                }
            }
            (view, save)
        })
        .map_err(storage)
    }
}
