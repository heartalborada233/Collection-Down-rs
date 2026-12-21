use crate::tui::{
    app::{App, Modal, Status},
    editor::Editor,
    event::movement,
    mouse::Hit,
    settings::Settings,
    theme::*,
};
use ratatui::crossterm::event::{KeyCode::*, KeyEvent};
use ratatui::{
    prelude::*,
    widgets::{Block, Paragraph, Wrap},
};

const LABELS: [&str; 5] = ["保存目录", "并发文件", "单文件连接", "重试次数", "已有文件"];
const TIPS: [&str; 5] = [
    "相对路径以程序启动目录为准，保存后用于新任务。",
    "同时下载的文件数量，可设为 1–32。",
    "每个文件最多并行下载 1–16 个分片。",
    "网络异常时自动重试 0–10 次。设为 0 只手动重试。",
    "选择覆盖时，下载成功后才会替换已有文件。",
];

pub struct Preferences {
    pub draft: Settings,
    pub input: Option<Editor>,
    pub(crate) index: usize,
}

impl Preferences {
    pub fn new(draft: Settings) -> Self {
        Self {
            draft,
            input: None,
            index: 0,
        }
    }

    fn values(&self) -> [String; 5] {
        [
            self.draft.directory.display().to_string(),
            self.draft.concurrent_files.to_string(),
            self.draft.connections_per_file.to_string(),
            self.draft.retries.to_string(),
            if self.draft.overwrite {
                "覆盖".into()
            } else {
                "跳过".into()
            },
        ]
    }

    fn commit(&mut self, value: &str) -> Result<(), String> {
        let mut next = self.draft.clone();
        let invalid = |_| "请输入非负整数".to_string();
        match self.index {
            0 => next.directory = value.into(),
            1 => next.concurrent_files = value.parse().map_err(invalid)?,
            2 => next.connections_per_file = value.parse().map_err(invalid)?,
            3 => next.retries = value.parse().map_err(invalid)?,
            _ => {}
        }
        next.validate().map_err(|e| e.to_string())?;
        self.draft = next;
        Ok(())
    }
}

impl App {
    pub fn settings_key(&mut self, key: KeyEvent) {
        if self.updates.open {
            self.update_key(key.code);
            return;
        }
        if self.preferences.input.is_none() && key.code == Char('u') {
            self.updates.refresh();
            self.updates.open = true;
            return;
        }
        let prefs = &mut self.preferences;
        if let Some(input) = &mut prefs.input {
            match key.code {
                Enter => {
                    let value = input.text().trim().to_owned();
                    match prefs.commit(&value) {
                        Ok(()) => prefs.input = None,
                        Err(message) => self.modal = Some(Modal::Error(message)),
                    }
                }
                Esc => prefs.input = None,
                _ => input.edit(key),
            }
            return;
        }
        match key.code {
            Left | Right => {
                let adjust = |n: usize, min, max| {
                    if key.code == Right {
                        n.saturating_add(1).min(max)
                    } else {
                        n.saturating_sub(1).max(min)
                    }
                };
                let draft = &mut prefs.draft;
                match prefs.index {
                    1 => draft.concurrent_files = adjust(draft.concurrent_files, 1, 32),
                    2 => draft.connections_per_file = adjust(draft.connections_per_file, 1, 16),
                    3 => draft.retries = adjust(draft.retries as usize, 0, 10) as u32,
                    4 => draft.overwrite = key.code == Right,
                    _ => {}
                }
            }
            Enter | Char(' ') if prefs.index == 4 => prefs.draft.overwrite = !prefs.draft.overwrite,
            Enter => {
                prefs.input = Some(Editor::selected(prefs.values()[prefs.index].clone()));
            }
            Char('s') => match prefs.draft.save() {
                Ok(()) => {
                    self.settings = prefs.draft.clone();
                    self.status = Some(Status::Success("配置已保存".into()));
                }
                Err(e) => self.modal = Some(Modal::Error(format!("保存失败 · {e}"))),
            },
            Tab => prefs.index = (prefs.index + 1) % LABELS.len(),
            code => prefs.index = movement(code, prefs.index, LABELS.len()),
        }
    }

    pub fn render_settings(&mut self, frame: &mut Frame, area: Rect) {
        let prefs = &mut self.preferences;
        let changed = prefs.draft != self.settings;
        let step = if area.height >= 18 { 2 } else { 1 };
        let height = 6 + 4 * step;
        let show_config = area.height >= height + 2;
        let card = centered(area, 82, height + if show_config { 2 } else { 0 });
        let table = Rect::new(card.x, card.y, card.width, height.min(area.height));
        let mut block = panel("下载设置", true);
        if changed {
            block = block.title_top(Line::from(" 未保存 ").fg(WARN).right_aligned());
        }
        let inner = block.inner(table);
        frame.render_widget(block, table);
        let values = prefs.values();
        for (index, (label, value)) in LABELS.iter().zip(values).enumerate() {
            let selected = prefs.index == index;
            let edit = selected && prefs.input.is_some();
            let row = Rect::new(inner.x, inner.y + index as u16 * step, inner.width, 1);
            self.mouse.add(row, Hit::Preferences(index));
            if selected {
                frame.render_widget(Block::new().bg(FOCUS), row);
            }
            let adjust = (1..=3).contains(&index) && !edit;
            let [name, field, buttons] = Layout::horizontal([
                Constraint::Length(14),
                Constraint::Min(1),
                Constraint::Length(if adjust { 7 } else { 0 }),
            ])
            .areas(row);
            let prefix = if selected { "› " } else { "  " };
            frame.render_widget(
                format!("{prefix}{label}").fg(if selected { TEXT } else { MUTED }),
                name,
            );
            if edit && let Some(input) = &mut prefs.input {
                self.mouse.add(field, Hit::Input);
                frame.render_widget(Block::new().bg(BG), field);
                input.render(frame, field, self.modal.is_none(), "");
            } else {
                let color = if index == 4 && prefs.draft.overwrite {
                    WARN
                } else {
                    TEXT
                };
                frame.render_widget(fit_path(&value, field.width).fg(color), field);
            }
            if adjust {
                self.mouse.buttons(
                    frame,
                    buttons,
                    &[
                        ("−", Hit::Adjust(index, false)),
                        ("+", Hit::Adjust(index, true)),
                    ],
                    false,
                );
            }
        }
        let y = inner.y + 4 * step + 2;
        let tip = Rect::new(inner.x, y, inner.width, inner.bottom().saturating_sub(y));
        frame.render_widget(
            Paragraph::new(TIPS[prefs.index])
                .fg(MUTED)
                .wrap(Wrap { trim: true }),
            tip,
        );
        if show_config && let Ok(path) = Settings::path() {
            let config = Rect::new(inner.x, table.bottom(), inner.width, 2);
            let path = path.display().to_string();
            frame.render_widget(
                Paragraph::new(field("配置文件", path))
                    .fg(MUTED)
                    .wrap(Wrap { trim: true }),
                config,
            );
        }
    }
}
