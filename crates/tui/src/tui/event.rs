use super::app::{App, Modal, Page};
use ratatui::crossterm::event::{
    Event,
    KeyCode::{self, *},
    KeyEvent, KeyEventKind, KeyModifiers,
};

pub fn movement(code: KeyCode, index: usize, len: usize) -> usize {
    let last = len.saturating_sub(1);
    match code {
        Down | Char('j') => (index + 1).min(last),
        Up | Char('k') => index.saturating_sub(1),
        Home => 0,
        End => last,
        PageDown => (index + 10).min(last),
        PageUp => index.saturating_sub(10),
        _ => index,
    }
}

impl App {
    pub fn handle(&mut self, event: Event) {
        match event {
            Event::Mouse(mouse) => self.mouse_event(mouse),
            Event::Paste(mut text) if self.modal.is_none() => {
                text.retain(|c| !c.is_control());
                if self.page == Page::Search && self.search.editing {
                    self.search.input.insert_str(&text);
                    self.search.filter_csv();
                } else if self.page == Page::Settings
                    && let Some(input) = &mut self.preferences.input
                {
                    input.insert_str(&text);
                }
            }
            Event::Key(key) if key.kind != KeyEventKind::Release => {
                let previous_page = self.page;
                self.key(key);
                if previous_page != self.page && matches!(key.code, Char('1'..='4' | '/') | Esc) {
                    self.status = None;
                }
            }
            _ => {}
        }
    }

    fn key(&mut self, key: KeyEvent) {
        if key.code == Char('c') && key.modifiers.contains(KeyModifiers::CONTROL) {
            self.request_quit();
            return;
        }
        if self.modal.is_some() {
            self.modal_key(key.code);
            return;
        }
        self.status = None;
        if key.code == F(1) {
            self.modal = Some(Modal::Help);
            return;
        }
        if self.page == Page::Search && self.search.editing {
            self.search_key(key);
            return;
        }
        if self.page == Page::Settings && self.preferences.input.is_some() {
            self.settings_key(key);
            return;
        }
        match key.code {
            Char('q') => self.request_quit(),
            Char('?') => self.modal = Some(Modal::Help),
            Char('1') => self.page = Page::Search,
            Char('2') => self.page = Page::Detail,
            Char('3') => self.page = Page::Downloads,
            Char('4') => self.page = Page::Settings,
            Char('/') => {
                self.page = Page::Search;
                self.search.editing = true;
            }
            Esc if self.page == Page::Settings && self.updates.open => self.updates.open = false,
            Esc if self.loading().is_some() && matches!(self.page, Page::Search | Page::Detail) => {
                self.cancel();
                if self.detail.catalog.is_none() {
                    self.page = Page::Search;
                }
            }
            Esc if self.page == Page::Detail && self.detail.info => self.detail.info = false,
            Esc => {
                self.page = match self.page {
                    Page::Downloads if self.detail.catalog.is_some() => Page::Detail,
                    Page::Settings => {
                        self.preferences.draft = self.settings.clone();
                        Page::Search
                    }
                    _ => Page::Search,
                };
            }
            _ => match self.page {
                Page::Search => self.search_key(key),
                Page::Detail => self.detail_key(key.code),
                Page::Downloads => self.downloads_key(key.code),
                Page::Settings => self.settings_key(key),
            },
        }
    }

    fn modal_key(&mut self, code: KeyCode) {
        if matches!(code, Esc | Char('n')) {
            self.modal = None;
            return;
        }
        match self.modal.as_mut() {
            Some(Modal::Help | Modal::Error(_)) => {
                if matches!(code, Enter | Char('?') | F(1) | Char('q')) {
                    self.modal = None;
                }
            }
            Some(Modal::Quit) if matches!(code, Enter | Char('y')) => self.quit = true,
            Some(Modal::Download {
                counts,
                enabled,
                cursor,
            }) => match code {
                Up | Char('k') | Down | Char('j') | Tab => {
                    let delta = if matches!(code, Up | Char('k')) {
                        counts.len() - 1
                    } else {
                        1
                    };
                    loop {
                        *cursor = (*cursor + delta) % counts.len();
                        if counts[*cursor] > 0 {
                            break;
                        }
                    }
                }
                Char(' ') => enabled[*cursor] = !enabled[*cursor],
                Enter => {
                    let kinds = *enabled;
                    self.enqueue(kinds);
                }
                _ => {}
            },
            _ => {}
        }
    }
}
