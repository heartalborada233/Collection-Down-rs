//! A separate settings pane keeps the download draft intact during an update check.
use crate::tui::{
    app::{App, Status},
    event::movement,
    mouse::Hit,
    settings::Settings,
    theme::*,
};
use collection_core::updates::{Client, PROJECT, Service, View};
use futures_util::FutureExt;
use ratatui::{
    crossterm::event::KeyCode::{self, *},
    prelude::*,
    widgets::{Paragraph, Wrap},
};
use tokio::task::JoinHandle;

#[derive(Default)]
pub struct Updates {
    pub open: bool,
    pub view: Option<View>,
    pub pending: Option<JoinHandle<Result<View, String>>>,
    pub error: Option<String>,
    selected: usize,
    scroll: u16,
}

enum Action {
    Check,
    Automatic,
    Channel,
    Later,
    Skip,
    Link(String),
}

fn service() -> std::io::Result<Service> {
    Service::new(&Settings::path()?, Client::Tui, env!("CARGO_PKG_VERSION"))
}

impl Updates {
    pub fn select(&mut self, index: usize) {
        self.selected = index;
        self.scroll = 0;
    }
    pub fn refresh(&mut self) {
        match service().and_then(|s| s.load()) {
            Ok(mut view) => {
                view.notify = view.automatic
                    && self.view.as_ref().is_some_and(|old| {
                        old.notify
                            && old.update.as_ref().map(|r| &r.version)
                                == view.update.as_ref().map(|r| &r.version)
                    });
                self.view = Some(view);
            }
            Err(e) => self.error = Some(e.to_string()),
        }
    }

    pub fn start(&mut self, manual: bool) {
        if self.pending.is_some() {
            return;
        }
        self.error = None;
        self.pending = Some(tokio::spawn(async move {
            service().map_err(|e| e.to_string())?.check(manual).await
        }));
    }

    pub fn poll(&mut self) {
        let Some(result) = self.pending.as_mut().and_then(|p| p.now_or_never()) else {
            return;
        };
        self.pending = None;
        match result.unwrap_or_else(|e| Err(e.to_string())) {
            Ok(view) => self.view = Some(view),
            Err(e) => self.error = Some(e),
        }
    }

    pub fn available(&self) -> bool {
        self.view.as_ref().is_some_and(|v| v.update.is_some())
    }

    pub fn reminder(&self) -> Option<String> {
        let view = self.view.as_ref().filter(|v| v.notify)?;
        Some(format!(
            " 新版本 v{} · 4 设置 → u 查看",
            view.update.as_ref()?.version
        ))
    }

    fn rows(&self) -> Vec<(String, Action)> {
        let mut rows = vec![("检查更新".into(), Action::Check)];
        if let Some(view) = &self.view {
            rows.push((
                format!(
                    "启动时自动检查 · {}",
                    if view.automatic {
                        "开，每天最多一次"
                    } else {
                        "关"
                    }
                ),
                Action::Automatic,
            ));
            rows.push((
                format!(
                    "更新渠道 · {}",
                    if view.prereleases {
                        "正式版和预发布版"
                    } else {
                        "仅正式版"
                    }
                ),
                Action::Channel,
            ));
            if let Some(release) = &view.update {
                for d in &release.downloads {
                    rows.push((format!("下载 · {}", d.name), Action::Link(d.url.clone())));
                }
                rows.push((
                    format!("查看 v{} 发布页", release.version),
                    Action::Link(release.url.clone()),
                ));
                rows.push(("稍后提醒".into(), Action::Later));
                rows.push((format!("跳过 v{}", release.version), Action::Skip));
            }
        }
        for (label, path) in [
            ("GitHub 主页", ""),
            ("问题反馈", "/issues"),
            ("版本发布", "/releases"),
        ] {
            rows.push((label.into(), Action::Link(format!("{PROJECT}{path}"))));
        }
        rows
    }
}

impl App {
    pub fn update_key(&mut self, code: KeyCode) {
        let updates = &mut self.updates;
        let rows = updates.rows();
        let i = updates.selected.min(rows.len() - 1);
        match code {
            Esc | Char('u') => updates.open = false,
            PageUp => updates.scroll = updates.scroll.saturating_sub(2),
            PageDown => updates.scroll = updates.scroll.saturating_add(2),
            Enter | Char(' ') | Left | Right => {
                let action = &rows[i].1;
                if matches!(code, Left | Right)
                    && !matches!(action, Action::Channel | Action::Automatic)
                {
                    return;
                }
                let result = match action {
                    Action::Check => {
                        updates.start(true);
                        return;
                    }
                    Action::Link(url) => {
                        // Keep the full URL visible even if an external handler is missing.
                        updates.scroll = 0;
                        #[cfg(target_os = "android")]
                        let opened = open::with_detached(url, "termux-open-url");
                        #[cfg(not(target_os = "android"))]
                        let opened = open::that_detached(url);
                        if opened.is_err() {
                            self.status =
                                Some(Status::Warning("无法打开浏览器，请复制下方网址".into()));
                        }
                        return;
                    }
                    Action::Later => {
                        if let Some(v) = updates.view.as_mut() {
                            v.notify = false;
                        }
                        self.status = Some(Status::Info("下次自动检查时再提醒".into()));
                        return;
                    }
                    _ if updates.pending.is_some() => return,
                    _ => {
                        let Some(v) = updates.view.as_ref() else {
                            return;
                        };
                        service().and_then(|s| match action {
                            Action::Automatic => s.preferences(Some(!v.automatic), None),
                            Action::Channel => s.preferences(None, Some(!v.prereleases)),
                            Action::Skip => s.skip(&v.update.as_ref().unwrap().version),
                            _ => unreachable!(),
                        })
                    }
                };
                match result {
                    Ok(view) => {
                        updates.view = Some(view);
                        updates.error = None;
                        self.status = Some(Status::Success(if matches!(action, Action::Skip) {
                            "已跳过此版本，仍可手动查看".into()
                        } else {
                            "更新设置已保存".into()
                        }));
                    }
                    Err(e) => updates.error = Some(e.to_string()),
                }
                updates.scroll = 0;
            }
            _ => {
                updates.selected = if code == Tab {
                    (i + 1) % rows.len()
                } else {
                    movement(code, i, rows.len())
                };
                updates.scroll = 0;
            }
        }
    }

    pub fn render_updates(&mut self, frame: &mut Frame, area: Rect) {
        let updates = &mut self.updates;
        let block = panel(format!("关于与更新 · v{}", env!("CARGO_PKG_VERSION")), true);
        let inner = block.inner(area);
        frame.render_widget(block, area);
        let rows = updates.rows();
        let count = usize::from(inner.height.saturating_sub(4)).clamp(1, rows.len());
        let [status, menu, details] = Layout::vertical([
            Constraint::Length(1),
            Constraint::Length(count as u16),
            Constraint::Min(1),
        ])
        .areas(inner);
        let selected = updates.selected.min(rows.len() - 1);
        updates.selected = selected;
        let start = (selected + 1).saturating_sub(count);
        let view = updates.view.as_ref();
        let release = view.and_then(|v| v.update.as_ref());
        let summary = if updates.pending.is_some() {
            "正在检查更新…".to_owned()
        } else if let Some(err) = &updates.error {
            err.clone()
        } else if let Some(r) = release {
            format!("发现新版本 v{}", r.version)
        } else {
            view.map_or("尚未检查".to_owned(), |v| v.status.clone())
        };
        frame.render_widget(
            fit(&summary, status.width).fg(if updates.error.is_some() {
                ERROR
            } else {
                ACCENT
            }),
            status,
        );
        for (i, (label, _)) in rows.iter().enumerate().skip(start).take(count) {
            let rect = Rect::new(menu.x, menu.y + (i - start) as u16, menu.width, 1);
            let line = fit(
                &format!("{} {label}", if selected == i { "›" } else { " " }),
                menu.width,
            );
            frame.render_widget(
                Line::from(line).style(if selected == i {
                    highlight()
                } else {
                    Style::new().fg(TEXT)
                }),
                rect,
            );
            self.mouse.add(rect, Hit::Update(i));
        }
        let mut body = String::new();
        if let Action::Link(url) = &rows[selected].1 {
            body.push_str(url);
            body.push('\n');
        }
        if let Some(error) = &updates.error {
            body.push_str(error);
            body.push('\n');
        }
        if let Some(v) = view
            && !v.last_checked.is_empty()
        {
            body.push_str(&format!("上次成功检查：{}\n", v.last_checked));
        }
        if let Some(r) = release {
            if r.downloads.is_empty() {
                body.push_str("没有匹配的终端包，请查看发布页。\n");
            }
            body.push_str("更新日志\n");
            body.push_str(if r.notes.trim().is_empty() {
                "此版本未提供更新日志。"
            } else {
                &r.notes
            });
        } else {
            body.push_str("选中链接可查看完整网址，按 Enter 在浏览器中打开。");
        }
        let paragraph = Paragraph::new(body).fg(MUTED).wrap(Wrap { trim: false });
        let max = paragraph
            .line_count(details.width)
            .saturating_sub(details.height as usize);
        updates.scroll = updates.scroll.min(max.min(u16::MAX as usize) as u16);
        frame.render_widget(paragraph.scroll((updates.scroll, 0)), details);
        self.mouse.add(details, Hit::UpdateNotes);
    }
}
