use super::{
    app::{App, Modal, Page},
    theme::*,
};
use ratatui::crossterm::event::{
    Event,
    KeyCode::{self, *},
    KeyEvent, KeyModifiers, MouseButton, MouseEvent, MouseEventKind,
};
use ratatui::prelude::*;
use unicode_width::UnicodeWidthStr;

#[derive(Clone, Copy)]
pub enum Hit {
    Nav(Page),
    Help,
    Quit,
    Shortcut(KeyCode),
    Input,
    Mode(usize),
    Submit,
    Results,
    Tree(usize),
    Info,
    Jobs,
    Preferences(usize),
    Update(usize),
    UpdateNotes,
    Adjust(usize, bool),
    Kind(usize),
}

/// 点击区域由渲染代码注册，每次绘制时重建。弹窗有自己的区域，不透传事件。
#[derive(Default)]
pub struct MouseMap(Vec<(Rect, Hit)>);

impl MouseMap {
    pub fn clear(&mut self) {
        self.0.clear();
    }
    pub fn add(&mut self, area: Rect, hit: Hit) {
        if !area.is_empty() {
            self.0.push((area, hit));
        }
    }

    fn at(&self, position: Position) -> Option<(Rect, Hit)> {
        self.0
            .iter()
            .rev()
            .copied()
            .find(|(area, _)| area.contains(position))
    }

    pub fn buttons(
        &mut self,
        frame: &mut Frame,
        area: Rect,
        buttons: &[(&str, Hit)],
        emphasize_first: bool,
    ) {
        let mut x = area.x;
        let mut y = area.y;
        for (index, &(label, action)) in buttons.iter().enumerate() {
            let width = label.width() as u16 + 2;
            if x + width > area.right() {
                y += 1;
                x = area.x;
            }
            if y >= area.bottom() {
                break;
            }
            let rect = Rect::new(x, y, width, 1);
            let line = if index == 0 && emphasize_first {
                Line::styled(format!(" {label} "), primary())
            } else {
                let (key, hint) = label.split_once(' ').unwrap_or((label, ""));
                Line::from(vec![format!(" {key} ").fg(TEXT).bold(), hint.fg(MUTED)])
            };
            frame.render_widget(line, rect);
            self.add(rect, action);
            x += width + 1;
        }
    }
}

fn press(code: KeyCode) -> KeyEvent {
    KeyEvent::new(code, KeyModifiers::NONE)
}

impl App {
    pub fn mouse_event(&mut self, mouse: MouseEvent) {
        use MouseEventKind::*;
        let pos = Position::new(mouse.column, mouse.row);
        let Some((area, hit)) = self.mouse.at(pos) else {
            return;
        };
        if matches!(mouse.kind, ScrollUp | ScrollDown) {
            self.wheel(hit, area, mouse.kind == ScrollDown);
            return;
        }
        if mouse.kind != MouseEventKind::Down(MouseButton::Left) {
            return;
        }
        if self.modal.is_none() {
            self.status = None;
        }
        let row = usize::from(pos.y - area.y);
        match hit {
            Hit::Nav(page) => {
                if self.page == Page::Settings
                    && self.preferences.input.is_some()
                    && page != self.page
                {
                    self.settings_key(press(Enter));
                    if self.modal.is_some() {
                        return;
                    }
                }
                if page != self.page {
                    self.page = page;
                    self.status = None;
                }
            }
            Hit::Help => self.modal = Some(Modal::Help),
            Hit::Quit => self.request_quit(),
            Hit::Mode(index) => self.choose_search_mode(index),
            Hit::Shortcut(code) => self.handle(Event::Key(press(code))),
            Hit::Input => {
                if self.page == Page::Search {
                    self.search.editing = true;
                    self.search.input.place_cursor(pos.x - area.x);
                } else if let Some(input) = &mut self.preferences.input {
                    input.place_cursor(pos.x - area.x);
                }
            }
            Hit::Submit => {
                self.search.editing = true;
                self.search_key(press(Enter));
            }
            Hit::Results => {
                let index = self.search.list_mut().offset() + row;
                if index < self.search.result_count() {
                    self.search.editing = false;
                    self.search.list_mut().select(Some(index));
                    self.search_key(press(Enter));
                }
            }
            Hit::Tree(len) => {
                if self.detail.tree.get_offset() + row >= len {
                    return;
                }
                let Some(path) = self.detail.tree.rendered_at(pos).map(<[usize]>::to_vec) else {
                    return;
                };
                // 高亮前缀和展开箭头各两列，每层多缩进两列。
                let check = area.x + 2 + 2 * path.len() as u16;
                self.detail.info = false;
                self.detail.scroll = 0;
                self.detail.tree.select(path);
                self.detail_key(if (check..check + 3).contains(&pos.x) {
                    Char(' ')
                } else {
                    Enter
                });
            }
            Hit::Info => self.detail.info = true,
            Hit::Jobs => {
                let index = self.table.offset() + row;
                if index < self.queue.jobs.len() {
                    self.table.select(Some(index));
                }
            }
            Hit::Preferences(index) | Hit::Adjust(index, _) => {
                if self.preferences.input.is_some() {
                    self.settings_key(press(Enter));
                    if self.modal.is_some() {
                        return;
                    }
                }
                self.preferences.index = index;
                self.settings_key(press(match hit {
                    Hit::Adjust(_, true) => Right,
                    Hit::Adjust(_, false) => Left,
                    _ => Enter,
                }));
            }
            Hit::Update(index) => {
                self.updates.select(index);
                self.update_key(Enter);
            }
            Hit::UpdateNotes => {}
            Hit::Kind(index) => {
                if let Some(Modal::Download {
                    cursor, enabled, ..
                }) = &mut self.modal
                {
                    *cursor = index;
                    enabled[index] = !enabled[index];
                }
            }
        }
    }

    fn wheel(&mut self, hit: Hit, area: Rect, down: bool) {
        let step = if down { Down } else { Up };
        let offset = |old: usize, len: usize| {
            let max = len.saturating_sub(usize::from(area.height));
            if down {
                (old + 3).min(max)
            } else {
                old.saturating_sub(3)
            }
        };
        match hit {
            Hit::Results => {
                self.search.editing = false;
                let count = self.search.result_count();
                let list = self.search.list_mut();
                let new = offset(list.offset(), count);
                if new != list.offset() {
                    *list.offset_mut() = new;
                    list.select(Some(new));
                } else if count <= usize::from(area.height) {
                    self.search_key(press(step));
                }
            }
            Hit::Tree(len) => {
                self.detail.info = false;
                self.detail.scroll = 0;
                let tree = &mut self.detail.tree;
                let old = tree.get_offset();
                let new = offset(old, len);
                if new > old {
                    tree.scroll_down(new - old);
                } else if new < old {
                    tree.scroll_up(old - new);
                } else if len <= usize::from(area.height) {
                    return self.detail_key(step);
                }
                if old != new {
                    tree.select_relative(|_| new);
                }
            }
            Hit::Info => {
                self.detail.info = true;
                for _ in 0..3 {
                    self.detail_key(step);
                }
            }
            Hit::Jobs => {
                let new = offset(self.table.offset(), self.queue.jobs.len());
                if new != self.table.offset() {
                    *self.table.offset_mut() = new;
                    self.table.select(Some(new));
                } else if self.queue.jobs.len() <= usize::from(area.height) {
                    self.downloads_key(step);
                }
            }
            Hit::Preferences(_) | Hit::Adjust(..) if self.preferences.input.is_none() => {
                self.settings_key(press(step))
            }
            Hit::Update(_) => self.update_key(step),
            Hit::UpdateNotes => self.update_key(if down { PageDown } else { PageUp }),
            Hit::Kind(_) => self.handle(Event::Key(press(step))),
            _ => {}
        }
    }
}
