use crate::{
    bili::{archive::Archive, data::SearchItemType},
    tui::{
        mouse::{Hit, MouseMap},
        resource::Target,
        theme::*,
    },
};
use ratatui::{
    prelude::*,
    widgets::{List, ListItem, ListState},
};
use std::{
    sync::Arc,
    time::{Duration, Instant},
};
use unicode_width::UnicodeWidthStr;

#[derive(Default)]
pub struct CsvList {
    pub index: Option<Arc<Archive>>,
    updated: Option<Instant>,
    filter: String,
    matches: Vec<usize>,
    pub list: ListState,
}

impl CsvList {
    pub fn stale(&self) -> bool {
        self.updated
            .is_none_or(|at| at.elapsed() >= Duration::from_secs(600))
    }

    pub fn len(&self) -> usize {
        self.matches.len()
    }

    pub fn selected(&self) -> Option<Target> {
        let row = &self.index.as_ref()?.rows[*self.matches.get(self.list.selected()?)?];
        Some(Target {
            id: row.id,
            name: row.name.clone(),
            kind: SearchItemType::DLCACT,
        })
    }

    pub fn replace(&mut self, index: Arc<Archive>, filter: &str) {
        let selected = self.selected().map(|t| t.id);
        self.matches = index.find(filter);
        let pos = self
            .matches
            .iter()
            .position(|&i| Some(index.rows[i].id) == selected);
        self.list
            .select(pos.or_else(|| (!self.matches.is_empty()).then_some(0)));
        self.filter = filter.into();
        self.index = Some(index);
        self.updated = Some(Instant::now());
    }

    pub fn filter(&mut self, filter: &str) {
        if filter == self.filter {
            return;
        }
        self.filter = filter.into();
        if let Some(index) = &self.index {
            self.matches = index.find(filter);
            self.list.select((!self.matches.is_empty()).then_some(0));
        }
    }

    pub fn render(
        &mut self,
        frame: &mut Frame,
        mouse: &mut MouseMap,
        area: Rect,
        focused: bool,
        loading: bool,
        tick: usize,
    ) {
        let Some(index) = &self.index else {
            if loading {
                empty(
                    frame,
                    area,
                    &format!("{}  正在加载收藏集 CSV…", spinner(tick)),
                    "可以先输入名称或 ID",
                );
            } else {
                empty(frame, area, "尚未加载收藏集 CSV", "点击加载或按 Enter 重试");
            }
            return;
        };
        let total = index.rows.len();
        let count = self.matches.len();
        let mut title = if self.filter.trim().is_empty() {
            format!("收藏集  ·  {total} 项")
        } else {
            format!("匹配 {count} 项  ·  共 {total} 项")
        };
        let source = index.source();
        if title.width() + source.width() + 18 <= area.width as usize {
            title.push_str("  ·  ");
            title.push_str(source);
        }
        let status = if loading {
            format!(" {} 刷新中 ", spinner(tick))
        } else {
            " F5 刷新 ".into()
        };
        let block =
            panel(title, focused).title_top(Line::from(status.as_str()).fg(MUTED).right_aligned());
        if !loading {
            let width = status.width() as u16;
            mouse.add(
                Rect::new(area.right() - 1 - width, area.y, width, 1),
                Hit::Shortcut(ratatui::crossterm::event::KeyCode::F(5)),
            );
        }
        let inner = block.inner(area);
        frame.render_widget(block, area);
        if count == 0 {
            empty(
                frame,
                inner,
                "没有匹配的收藏集",
                if focused {
                    "按 / 修改名称或 ID"
                } else {
                    "按 Ctrl+U 清空筛选"
                },
            );
            return;
        }

        // 只排版窗口内的行，鼠标与键盘始终使用完整筛选结果中的位置。
        let height = usize::from(inner.height);
        let cursor = self.list.selected().unwrap_or_default();
        let start = self
            .list
            .offset()
            .min(count.saturating_sub(height))
            .min(cursor)
            .max((cursor + 1).saturating_sub(height));
        *self.list.offset_mut() = start;
        mouse.add(inner, Hit::Results);
        let visible = &self.matches[start..count.min(start + height)];
        let rows = visible.iter().map(|&i| {
            let row = &index.rows[i];
            let id = format!("#{}", row.id);
            let name = fit(&row.name, inner.width.saturating_sub(4 + id.len() as u16));
            let gap = usize::from(inner.width).saturating_sub(2 + name.width() + id.len());
            ListItem::new(Line::from(vec![
                name.into(),
                " ".repeat(gap).into(),
                id.fg(MUTED),
            ]))
        });
        let mut visible_state = ListState::default().with_selected(Some(cursor - start));
        frame.render_stateful_widget(
            List::new(rows)
                .highlight_symbol("› ")
                .highlight_style(highlight()),
            inner,
            &mut visible_state,
        );
        scroll_bar(frame, inner, count, start);
    }
}
