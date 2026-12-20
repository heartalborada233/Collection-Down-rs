use crate::bili::data::{SearchItem, SearchItemType};
use crate::tui::{
    app::{App, Modal, Query, Status},
    editor::Editor,
    event::movement,
    mouse::Hit,
    resource::Target,
    theme::*,
};
use ratatui::crossterm::event::{KeyCode::*, KeyEvent};
use ratatui::{
    prelude::*,
    widgets::{List, ListItem, ListState},
};

mod csv;

pub struct Search {
    pub input: Editor,
    pub editing: bool,
    mode: usize,
    pub keyword: String,
    pub page: u32,
    pub list: ListState,
    pub items: Vec<SearchItem>,
    pub csv: csv::CsvList,
}

impl Default for Search {
    fn default() -> Self {
        Self {
            input: Editor::default(),
            editing: true,
            mode: 0,
            keyword: String::new(),
            page: 1,
            list: ListState::default(),
            items: vec![],
            csv: csv::CsvList::default(),
        }
    }
}

const MODES: [(&str, &str); 4] = [
    ("关键词", "输入关键词，例如 BanGDream"),
    ("收藏集 ID", "输入收藏集 ID，例如 106726"),
    ("装扮 ID", "输入装扮 ID，例如 67861"),
    ("CSV 查询", "收藏集名称或 ID，留空看全部"),
];
const CSV_MODE: usize = 3;

impl Search {
    pub fn is_csv(&self) -> bool {
        self.mode == CSV_MODE
    }

    pub fn filter_csv(&mut self) {
        if self.is_csv() {
            self.csv.filter(self.input.text());
        }
    }

    pub fn result_count(&self) -> usize {
        if self.is_csv() {
            self.csv.len()
        } else {
            self.items.len()
        }
    }

    pub fn list_mut(&mut self) -> &mut ListState {
        if self.is_csv() {
            &mut self.csv.list
        } else {
            &mut self.list
        }
    }

    pub fn choose_mode(&mut self, mode: usize) {
        if mode != self.mode && !self.input.text().is_empty() {
            self.input.select_all();
        }
        self.mode = mode;
        self.editing = true;
        self.filter_csv();
    }
}

impl App {
    pub fn search_key(&mut self, key: KeyEvent) {
        let loading = self.loading().is_some();
        let s = &mut self.search;
        match key.code {
            Tab | F(2) | BackTab => {
                let step = if key.code == BackTab {
                    MODES.len() - 1
                } else {
                    1
                };
                let mode = (s.mode + step) % MODES.len();
                self.choose_search_mode(mode);
            }
            Esc if s.is_csv() && loading => self.cancel(),
            F(5) if s.is_csv() => {
                if !loading {
                    self.fetch(Query::Csv);
                }
            }
            Enter if s.is_csv() => {
                if let Some(target) = s.csv.selected() {
                    self.fetch(Query::Open(target));
                } else if !loading && s.csv.index.is_none() {
                    self.fetch(Query::Csv);
                } else {
                    s.editing = true;
                }
            }
            Esc | Down if s.editing => s.editing = false,
            Enter if s.editing => {
                let input = s.input.text().trim().to_owned();
                if input.is_empty() {
                    self.status = Some(Status::Warning(format!("请输入{}", MODES[s.mode].0)));
                } else if s.mode == 0 {
                    self.fetch(Query::Search(input, 1));
                } else if let Ok(id) = input.parse::<u64>()
                    && id > 0
                {
                    let kind = if s.mode == 1 {
                        SearchItemType::DLCACT
                    } else {
                        SearchItemType::SUIT
                    };
                    self.fetch(Query::Open(Target {
                        kind,
                        id,
                        name: kind.label().into(),
                    }));
                } else {
                    self.modal = Some(Modal::Error(
                        "ID 应为正整数，按 Tab 可切换到关键词搜索".into(),
                    ));
                }
            }
            _ if s.editing => {
                s.input.edit(key);
                s.filter_csv();
            }
            Enter if loading => {}
            Enter => {
                if let Some(item) = s.list.selected().and_then(|i| s.items.get(i)) {
                    let target = Target {
                        kind: item.properties.item_type,
                        id: item.id,
                        name: item.name.clone(),
                    };
                    self.fetch(Query::Open(target));
                } else {
                    s.editing = true;
                }
            }
            Left | Right | PageUp | PageDown if !s.is_csv() && !s.keyword.is_empty() => {
                let page = match key.code {
                    Left | PageUp => s.page.saturating_sub(1).max(1),
                    _ => s.page.saturating_add(1),
                };
                if page != s.page {
                    let keyword = s.keyword.clone();
                    self.fetch(Query::Search(keyword, page));
                }
            }
            Char('r') if s.is_csv() && !loading => self.fetch(Query::Csv),
            Char('r') if !s.is_csv() => self.retry_query(),
            code if s.result_count() > 0 => {
                let count = s.result_count();
                let list = s.list_mut();
                let index = movement(code, list.selected().unwrap_or_default(), count);
                list.select(Some(index));
            }
            _ => {}
        }
    }

    pub fn render_search(&mut self, frame: &mut Frame, area: Rect) {
        let loading = matches!(self.loading(), Some(Query::Search(..)));
        let loading_csv = matches!(self.loading(), Some(Query::Csv));
        let s = &mut self.search;
        let welcome = !s.is_csv() && !loading && s.items.is_empty() && s.keyword.is_empty();
        let area = if welcome && area.height >= 15 {
            let mut form = centered(area, 76, 7);
            form.y = area.y + (area.height - form.height) * 2 / 5;
            frame.render_widget(Line::from("搜索 B 站收藏集与装扮").bold().centered(), form);
            Rect::new(form.x, form.y + 2, form.width, form.height - 2)
        } else {
            centered(area, 116, area.height)
        };
        let [modes, input, body] = Layout::vertical([
            Constraint::Length(1),
            Constraint::Length(3),
            Constraint::Min(0),
        ])
        .areas(area);
        let mut x = modes.x + 1;
        for (i, (label, _)) in MODES.iter().enumerate() {
            let label = tab_label(label, i == s.mode);
            let rect = Rect::new(x, modes.y, Line::from(label.as_str()).width() as u16, 1);
            let style = if i == s.mode {
                highlight().fg(TEXT)
            } else {
                Style::new().fg(MUTED)
            };
            frame.render_widget(Line::styled(label, style), rect);
            self.mouse.add(rect, Hit::Mode(i));
            x = rect.right() + if modes.width < 46 { 1 } else { 2 };
        }

        let block = panel("", s.editing);
        let [field, _, submit] = Layout::horizontal([
            Constraint::Min(1),
            Constraint::Length(2),
            Constraint::Length(8),
        ])
        .areas(block.inner(input));
        frame.render_widget(block, input);
        self.mouse.add(field, Hit::Input);
        s.input.render(
            frame,
            field,
            s.editing && self.modal.is_none(),
            MODES[s.mode].1,
        );
        let (label, enabled) = match s.mode {
            0 => ("  搜索  ", true),
            CSV_MODE if s.csv.index.is_none() && loading_csv => (" 加载中 ", false),
            CSV_MODE if s.csv.index.is_none() => ("  加载  ", true),
            CSV_MODE => ("  打开  ", s.csv.len() > 0),
            _ => ("  打开  ", true),
        };
        let style = if !enabled {
            Style::new().fg(MUTED)
        } else if s.editing {
            primary()
        } else {
            highlight().fg(TEXT)
        };
        frame.render_widget(Line::styled(label, style), submit);
        if enabled {
            self.mouse.add(submit, Hit::Submit);
        }

        if welcome {
            return;
        }
        if s.is_csv() {
            s.csv.render(
                frame,
                &mut self.mouse,
                body,
                !s.editing,
                loading_csv,
                self.tick,
            );
            return;
        }
        if loading {
            let label = format!("{}  正在搜索…", spinner(self.tick));
            empty(frame, body, &label, "");
            return;
        }
        if s.items.is_empty() {
            let hint = if s.page > 1 {
                "按 ← 返回上一页"
            } else {
                "按 / 换个关键词"
            };
            empty(frame, body, "本页没有匹配的资源", hint);
            return;
        }

        let title = format!(
            "{}  ·  {} 项",
            fit(&s.keyword, body.width.saturating_sub(30)),
            s.items.len()
        );
        let block = panel(title, !s.editing).title_top(
            Line::from(format!(" 第 {} 页 ", s.page))
                .fg(MUTED)
                .right_aligned(),
        );
        let list = block.inner(body);
        self.mouse.add(list, Hit::Results);
        // 类型、名称、编号只显示一次，窄屏也保留独立的编号列。
        let id_width = s
            .items
            .iter()
            .map(|item| item.id.to_string().len())
            .max()
            .unwrap_or(1)
            + 1;
        let name_width = list.width.saturating_sub(12 + id_width as u16);
        let rows = s.items.iter().map(|item| {
            let kind = item.properties.item_type;
            let name = fit(&item.name, name_width);
            let gap = usize::from(name_width).saturating_sub(Line::from(name.as_str()).width());
            let id = format!("#{}", item.id);
            ListItem::new(Line::from(vec![
                format!("{:　<3}  ", kind.label()).fg(MUTED),
                name.into(),
                " ".repeat(gap + 2).into(),
                format!("{id:>id_width$}").fg(MUTED),
            ]))
        });
        frame.render_stateful_widget(
            List::new(rows)
                .block(block)
                .highlight_symbol("› ")
                .highlight_style(if s.editing {
                    Style::new().bg(BG)
                } else {
                    highlight()
                }),
            body,
            &mut s.list,
        );
        scroll_bar(frame, list, s.items.len(), s.list.offset());
    }
}
