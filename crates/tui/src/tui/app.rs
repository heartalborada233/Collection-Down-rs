use super::{
    mouse::MouseMap,
    pages::{detail::Detail, search::Search, settings::Preferences},
    resource::{Catalog, DEFAULT_KINDS, Target},
    settings::Settings,
    task::Queue,
};
use crate::bili::{archive::Archive, core::BiliSimpleClient, data::SearchItem, errors::BiliError};
use futures_util::FutureExt;
use ratatui::widgets::TableState;
use std::sync::Arc;
use tokio::task::JoinHandle;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Page {
    Search,
    Detail,
    Downloads,
    Settings,
}

pub enum Status {
    Info(String),
    Success(String),
    Warning(String),
    Error(String),
}

pub enum Modal {
    Help,
    Error(String),
    Download {
        counts: [usize; 5],
        enabled: [bool; 5],
        cursor: usize,
    },
    Quit,
}

#[derive(Clone)]
pub enum Query {
    Search(String, u32),
    Csv,
    Open(Target),
}

enum Reply {
    Results(Vec<SearchItem>),
    Csv(Arc<Archive>),
    Catalog(Catalog),
}

struct Pending {
    query: Query,
    handle: JoinHandle<Result<Reply, BiliError>>,
}

impl Drop for Pending {
    fn drop(&mut self) {
        self.handle.abort();
    }
}

pub struct App {
    pub mouse: MouseMap,
    pub page: Page,
    pub search: Search,
    pub detail: Detail,
    pub queue: Queue,
    pub table: TableState,
    pub settings: Settings,
    pub preferences: Preferences,
    pub updates: super::pages::updates::Updates,
    pub modal: Option<Modal>,
    pub status: Option<Status>,
    pub quit: bool,
    pub tick: usize,
    client: BiliSimpleClient,
    pending: Option<Pending>,
    failed: Option<Query>,
}

impl App {
    pub fn new() -> Result<Self, reqwest::Error> {
        let (settings, modal) = match Settings::load() {
            Ok(s) => (s, None),
            Err(e) => (
                Settings::default(),
                Some(Modal::Error(format!("配置读取失败，暂用默认值 · {e}"))),
            ),
        };
        Self::with_settings(settings, modal)
    }

    pub(super) fn with_settings(
        settings: Settings,
        modal: Option<Modal>,
    ) -> Result<Self, reqwest::Error> {
        Ok(Self {
            mouse: MouseMap::default(),
            page: Page::Search,
            search: Search::default(),
            detail: Detail::default(),
            queue: Queue::new()?,
            table: TableState::default(),
            preferences: Preferences::new(settings.clone()),
            updates: Default::default(),
            settings,
            modal,
            status: None,
            quit: false,
            tick: 0,
            client: BiliSimpleClient::new(),
            pending: None,
            failed: None,
        })
    }

    pub fn loading(&self) -> Option<&Query> {
        self.pending.as_ref().map(|p| &p.query)
    }

    pub fn can_retry_query(&self) -> bool {
        self.failed.is_some()
    }

    pub fn cancel(&mut self) {
        self.pending = None;
        self.status = Some(Status::Info("已取消请求".into()));
    }

    pub fn choose_search_mode(&mut self, mode: usize) {
        let was_csv = self.search.is_csv();
        self.search.choose_mode(mode);
        if self.search.is_csv() != was_csv {
            // 切换数据源后，旧查询不能弹窗或把结果写入当前页。
            if matches!(self.loading(), Some(Query::Search(..) | Query::Csv)) {
                self.pending = None;
            }
            self.failed = None;
        }
        if self.search.is_csv()
            && self.search.csv.stale()
            && !matches!(self.loading(), Some(Query::Csv))
        {
            self.fetch(Query::Csv);
        }
    }

    pub fn fetch(&mut self, query: Query) {
        self.status = None;
        self.failed = None;
        let cached = if matches!(query, Query::Csv) {
            self.search.csv.index.clone()
        } else {
            self.search.editing = false;
            None
        };
        if let Query::Open(target) = &query {
            self.page = Page::Detail;
            if !self.detail.is_target(target) {
                self.detail = Detail::default();
            }
        }
        let client = self.client.clone();
        let request = query.clone();
        let handle = tokio::spawn(async move {
            match request {
                Query::Search(keyword, page) => {
                    client.search(&keyword, page).await.map(Reply::Results)
                }
                Query::Csv => Archive::load(&client, cached).await.map(Reply::Csv),
                Query::Open(target) => Catalog::load(&client, target).await.map(Reply::Catalog),
            }
        });
        // 旧请求的句柄随 Pending 一起释放；即使已经完成也不能回写新页面。
        self.pending = Some(Pending { query, handle });
    }

    pub fn retry_query(&mut self) {
        if let Some(query) = self.failed.take() {
            if matches!(query, Query::Search(..)) {
                self.page = Page::Search;
            }
            self.fetch(query);
        } else if self.page == Page::Detail {
            if let Some(catalog) = &self.detail.catalog {
                self.fetch(Query::Open(catalog.target.clone()));
            }
        } else if !self.search.keyword.is_empty() {
            self.fetch(Query::Search(self.search.keyword.clone(), self.search.page));
        }
    }

    pub fn update(&mut self) {
        self.tick = self.tick.wrapping_add(1);
        self.updates.poll();
        self.queue.tick(&self.settings, &self.client);
        let Some(pending) = self.pending.as_mut() else {
            return;
        };
        let Some(result) = (&mut pending.handle).now_or_never() else {
            return;
        };
        let query = pending.query.clone();
        self.pending = None;
        match result.unwrap_or_else(|e| Err(BiliError::Fallback(e.to_string()))) {
            Ok(Reply::Results(items)) => {
                if let Query::Search(keyword, page) = query {
                    self.search.keyword = keyword;
                    self.search.page = page;
                }
                self.search.list.select((!items.is_empty()).then_some(0));
                self.search.items = items;
                self.status = None;
            }
            Ok(Reply::Csv(index)) => {
                self.search.csv.replace(index, self.search.input.text());
                self.status = None;
            }
            Ok(Reply::Catalog(catalog)) => {
                if !catalog.warnings.is_empty() {
                    self.status = Some(Status::Warning(format!(
                        "{} 项未加载 · {} · r 重新获取",
                        catalog.warnings.len(),
                        catalog.warnings[0]
                    )));
                }
                self.detail.replace(catalog);
            }
            Err(e) => {
                if matches!(query, Query::Csv) {
                    if self.page == Page::Search {
                        let message = if self.search.csv.index.is_some() {
                            format!("继续使用上次的 CSV · {e}")
                        } else {
                            format!("CSV 加载失败 · {e}")
                        };
                        self.status = Some(Status::Warning(message));
                    }
                    return;
                }
                self.failed = Some(query);
                let message = format!("请求失败 · {e} · r 重试");
                if self.modal.is_none() {
                    self.modal = Some(Modal::Error(message.clone()));
                }
                self.status = Some(Status::Error(message));
            }
        }
    }

    pub fn confirm_download(&mut self) {
        let Some(catalog) = &self.detail.catalog else {
            return;
        };
        let counts = catalog.root.file_counts();
        let Some(cursor) = counts.iter().position(|&n| n != 0) else {
            self.status = Some(Status::Warning("请先按 Space 选择资源".into()));
            return;
        };
        self.modal = Some(Modal::Download {
            counts,
            enabled: DEFAULT_KINDS,
            cursor,
        });
    }

    pub fn enqueue(&mut self, enabled: [bool; 5]) {
        let Some(catalog) = &self.detail.catalog else {
            return;
        };
        let requests = catalog.downloads(&self.settings.directory, &enabled);
        if requests.is_empty() {
            self.status = Some(Status::Warning("请至少选择一种文件".into()));
            return;
        }
        let start = self.queue.jobs.len();
        let count = self.queue.enqueue(requests);
        self.modal = None;
        if count == 0 {
            self.status = Some(Status::Info("所有选中文件都已在队列中".into()));
        } else {
            self.status = None;
            self.table.select(Some(start));
            self.page = Page::Downloads;
        }
    }

    pub fn request_quit(&mut self) {
        if self.queue.pending() > 0 {
            self.modal = Some(Modal::Quit);
        } else {
            self.quit = true;
        }
    }
}
