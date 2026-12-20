use crate::tui::{
    app::{App, Query},
    mouse::Hit,
    resource::{Catalog, Kind, Node, Target},
    theme::*,
};
use ratatui::crossterm::event::KeyCode::{self, *};
use ratatui::{
    prelude::*,
    widgets::{Paragraph, Wrap},
};
use tui_tree_widget::{Tree, TreeItem, TreeState};
use unicode_width::UnicodeWidthStr;

#[derive(Default)]
pub struct Detail {
    pub catalog: Option<Catalog>,
    pub tree: TreeState<usize>,
    pub info: bool,
    pub(crate) scroll: u16,
}

impl Detail {
    pub fn is_target(&self, target: &Target) -> bool {
        self.catalog
            .as_ref()
            .is_some_and(|old| old.target.kind == target.kind && old.target.id == target.id)
    }

    pub fn replace(&mut self, mut catalog: Catalog) {
        if self.is_target(&catalog.target)
            && let Some(old) = &self.catalog
        {
            // 刷新签名链接或补回加载失败的组件时，按资源身份恢复勾选。
            if catalog.root.restore_selection(&old.root) {
                self.catalog = Some(catalog);
                return;
            }
        }
        *self = Self::new(catalog);
    }

    pub fn new(catalog: Catalog) -> Self {
        let mut tree = TreeState::default();
        let mut path = vec![];
        let mut node = &catalog.root;
        while let Some(first) = node.children.first() {
            path.push(0);
            node = first;
            if !node.children.is_empty() {
                tree.open(path.clone());
            }
        }
        tree.select(path);
        Self {
            catalog: Some(catalog),
            tree,
            info: false,
            scroll: 0,
        }
    }
}

fn open_groups(tree: &mut TreeState<usize>, node: &Node, path: &mut Vec<usize>) {
    for (index, child) in node.children.iter().enumerate() {
        if !child.children.is_empty() {
            path.push(index);
            tree.open(path.clone());
            open_groups(tree, child, path);
            path.pop();
        }
    }
}

fn rows(node: &Node, width: u16) -> Vec<TreeItem<'static, usize>> {
    node.children
        .iter()
        .enumerate()
        .map(|(i, child)| {
            let (n, total) = child.counts();
            let mark = if n == 0 {
                "[ ] ".fg(MUTED)
            } else if n == total {
                "[✓] ".fg(OK)
            } else {
                "[−] ".fg(OK)
            };
            if child.children.is_empty() {
                TreeItem::new_leaf(
                    i,
                    Line::from(vec![mark, fit(&child.name, width.saturating_sub(4)).into()]),
                )
            } else {
                let count = if n == 0 {
                    format!("{total} 项")
                } else {
                    format!("{n}/{total}")
                };
                let space = width.saturating_sub(4 + count.width() as u16);
                let title = fit(&child.name, space.saturating_sub(1));
                let gap = " ".repeat(usize::from(space).saturating_sub(title.width()));
                TreeItem::new(
                    i,
                    Line::from(vec![
                        mark,
                        title.bold(),
                        gap.into(),
                        count.fg(if n == 0 { MUTED } else { OK }),
                    ]),
                    rows(child, width.saturating_sub(2)),
                )
                .expect("同一分组内的索引唯一")
            }
        })
        .collect()
}

impl App {
    pub fn detail_key(&mut self, code: KeyCode) {
        if matches!(self.loading(), Some(Query::Open(_))) {
            return;
        }
        let d = &mut self.detail;
        if code == Char('r') {
            self.retry_query();
            return;
        }
        let Some(catalog) = &mut d.catalog else {
            return;
        };
        let tree = &mut d.tree;
        let path = tree.selected().to_owned();
        if code == Char('z') {
            if tree.opened().is_empty() {
                open_groups(tree, &catalog.root, &mut Vec::new());
            } else {
                tree.close_all();
                tree.select(path.into_iter().take(1).collect());
            }
            tree.scroll_selected_into_view();
            d.scroll = 0;
            d.info = false;
            return;
        }
        let Some(node) = catalog.root.at_mut(&path) else {
            return;
        };
        match code {
            Tab => d.info = !d.info,
            Up | Char('k') if d.info => d.scroll = d.scroll.saturating_sub(1),
            Down | Char('j') if d.info => d.scroll = d.scroll.saturating_add(1),
            Home if d.info => d.scroll = 0,
            End if d.info => d.scroll = u16::MAX,
            PageUp if d.info => d.scroll = d.scroll.saturating_sub(10),
            PageDown if d.info => d.scroll = d.scroll.saturating_add(10),
            Up | Char('k') => {
                tree.key_up();
            }
            Down | Char('j') => {
                tree.key_down();
            }
            Home => {
                tree.select_first();
            }
            End => {
                tree.select_last();
            }
            PageUp => {
                tree.select_relative(|i| i.unwrap_or(0).saturating_sub(10));
            }
            PageDown => {
                tree.select_relative(|i| i.unwrap_or(0).saturating_add(10));
            }
            Left => {
                if path.len() > 1 || tree.opened().contains(&path) {
                    tree.key_left();
                }
                d.info = false;
            }
            Right if !node.children.is_empty() => {
                if !tree.key_right() {
                    tree.key_down();
                }
            }
            Enter if !node.children.is_empty() => {
                tree.toggle_selected();
            }
            Enter | Char(' ') => {
                let (n, total) = node.counts();
                node.set_checked(n != total);
            }
            Char('a') => {
                if node.children.is_empty() {
                    if let Some(parent) = catalog.root.at_mut(&path[..path.len().saturating_sub(1)])
                    {
                        parent.set_checked(true);
                    }
                } else {
                    node.set_checked(true);
                }
            }
            Char('A') => catalog.root.set_checked(true),
            Char('c') => catalog.root.set_checked(false),
            Char('d') => {
                self.confirm_download();
                return;
            }
            _ => {}
        }
        if path != tree.selected() {
            d.scroll = 0;
        }
    }

    pub fn render_detail(&mut self, frame: &mut Frame, area: Rect) {
        if let Some(Query::Open(target)) = self.loading() {
            let title = format!(
                "{}  正在获取{} #{}",
                spinner(self.tick),
                target.kind.label(),
                target.id
            );
            empty(frame, area, &title, "");
            return;
        }
        let d = &mut self.detail;
        let Some(catalog) = &d.catalog else {
            empty(frame, area, "尚未打开资源", "在搜索页输入关键词或 ID");
            return;
        };
        let (selected, total) = catalog.root.counts();
        let [title, body] =
            Layout::vertical([Constraint::Length(1), Constraint::Min(1)]).areas(area);
        let count = format!(" 已选 {selected}/{total} ");
        let id = format!("#{} ", catalog.root.id);
        let kind = format!(" {} ", catalog.target.kind.label());
        let labels = kind.width() + count.width() + id.width() + 3;
        let id = if labels + 8 <= usize::from(area.width) {
            id
        } else {
            String::new()
        };
        let [heading, summary] =
            Layout::horizontal([Constraint::Min(0), Constraint::Length(count.width() as u16)])
                .areas(title);
        let width = heading
            .width
            .saturating_sub((kind.width() + id.width() + 3) as u16);
        frame.render_widget(
            Line::from(vec![
                kind.fg(MUTED),
                fit(&catalog.root.name, width).bold(),
                format!("  {id}").fg(MUTED),
            ]),
            heading,
        );
        frame.render_widget(
            count.fg(if selected == 0 { MUTED } else { OK }).bold(),
            summary,
        );

        let (left, right) = if area.width >= 90 {
            let [l, _, r] = Layout::horizontal([
                Constraint::Percentage(55),
                Constraint::Length(1),
                Constraint::Min(36),
            ])
            .areas(body);
            (l, r)
        } else if d.info {
            (Rect::default(), body)
        } else {
            (body, Rect::default())
        };
        if !left.is_empty() {
            let items = rows(&catalog.root, left.width.saturating_sub(8));
            let mut block = panel("资源列表", !d.info);
            if catalog
                .root
                .children
                .iter()
                .any(|item| !item.children.is_empty())
            {
                let toggle = if d.tree.opened().is_empty() {
                    " z 全部展开 "
                } else {
                    " z 全部折叠 "
                };
                let width = toggle.width() as u16;
                block = block.title_top(Line::from(toggle).fg(MUTED).right_aligned());
                self.mouse.add(
                    Rect::new(left.right() - 1 - width, left.y, width, 1),
                    Hit::Shortcut(Char('z')),
                );
            }
            let inner = block.inner(left);
            let len = d.tree.flatten(&items).len();
            self.mouse.add(inner, Hit::Tree(len));
            let tree = Tree::new(&items)
                .expect("顶层索引唯一")
                .block(block)
                .node_closed_symbol("▸ ")
                .node_open_symbol("▾ ")
                .node_no_children_symbol("  ")
                .highlight_symbol("› ")
                .highlight_style(highlight());
            frame.render_stateful_widget(tree, left, &mut d.tree);
            scroll_bar(frame, inner, len, d.tree.get_offset());
        }
        if !right.is_empty()
            && let Some(node) = catalog.root.at(d.tree.selected())
        {
            self.mouse.add(right, Hit::Info);
            let mut block = panel("资源信息", d.info);
            if !node.files.is_empty() {
                let state = if node.checked {
                    " ✓ 已选 ".fg(OK)
                } else {
                    " 未选 ".fg(MUTED)
                };
                block = block.title_top(Line::from(state).right_aligned());
            }
            let inner = block.inner(right);
            let mut lines = vec![Line::from(node.name.as_str()).bold()];
            let path = d.tree.selected();
            let mut metadata = Vec::new();
            if path.len() > 1
                && let Some(group) = catalog.root.at(&path[..path.len() - 1])
            {
                metadata.push(group.name.clone());
            }
            if let Some((w, h)) = node.dimensions {
                metadata.push(format!("{w} × {h}"));
            }
            if node.id != 0 {
                metadata.push(format!("#{}", node.id));
            }
            if !metadata.is_empty() {
                lines.push(metadata.join(" · ").fg(MUTED).into());
            }
            lines.push(Line::default());
            if node.files.is_empty() {
                let (n, total) = node.counts();
                let counts = node.available_counts();
                lines.push(format!("组内已选 {n}/{total} 项").bold().into());
                for (kind, count) in Kind::ALL.iter().zip(counts) {
                    if count > 0 {
                        lines.push(field(kind.label(), format!("{count} 个文件")));
                    }
                }
                lines.push(Line::default());
                lines.push("Enter 展开或折叠 · Space 勾选整组".fg(MUTED).into());
            } else {
                lines.push(format!("可下载文件 · {}", node.files.len()).bold().into());
                let column = node
                    .files
                    .iter()
                    .map(|f| f.label.width())
                    .max()
                    .unwrap_or(0)
                    .min(14);
                for file in &node.files {
                    let gap = column.saturating_sub(file.label.width()) + 2;
                    lines.push(Line::from(vec![
                        file.label.as_str().into(),
                        " ".repeat(gap).into(),
                        file.format_label().fg(MUTED),
                    ]));
                }
                if let Some(dir) = catalog.resource_directory(&self.settings.directory, node) {
                    lines.push(Line::default());
                    lines.push("保存目录".bold().into());
                    lines.push(dir.display().to_string().fg(MUTED).into());
                }
            }
            for warning in &catalog.warnings {
                lines.push(warning.as_str().fg(WARN).into());
            }
            let text = Paragraph::new(lines).wrap(Wrap { trim: true });
            let total = text.line_count(inner.width);
            d.scroll = d
                .scroll
                .min(total.saturating_sub(inner.height as usize) as u16);
            frame.render_widget(text.block(block).scroll((d.scroll, 0)), right);
            scroll_bar(frame, inner, total, d.scroll as usize);
        }
    }
}
