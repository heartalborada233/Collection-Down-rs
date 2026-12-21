pub mod detail;
pub mod downloads;
pub mod search;
pub mod settings;
pub mod updates;

use super::{
    app::{App, Modal, Page, Status},
    mouse::{Hit, MouseMap},
    resource::Kind,
    theme::*,
};
use ratatui::crossterm::event::KeyCode::{Char, Down, Enter, Esc, Left, Right, Tab};
use ratatui::{
    prelude::*,
    symbols::border,
    widgets::{Block, Clear, Paragraph, Tabs, Wrap},
};
use unicode_width::UnicodeWidthStr;

impl App {
    pub fn render(&mut self, frame: &mut Frame) {
        self.mouse.clear();
        let area = frame.area();
        frame.render_widget(Block::new().bg(BG).fg(TEXT), area);
        if area.width < 44 || area.height < 14 {
            frame.render_widget(
                Paragraph::new("请将终端扩大到 44 × 14 以上")
                    .centered()
                    .wrap(Wrap { trim: true }),
                centered(area, area.width, 2),
            );
            return;
        }
        let (buttons, primary) = self.actions();
        let width = buttons
            .iter()
            .map(|(label, _)| label.width() + 3)
            .sum::<usize>();
        let rows = if width <= usize::from(area.width) + 1 {
            1
        } else {
            2
        };
        let reminder = self
            .updates
            .reminder()
            .filter(|_| !self.updates.open || self.page != Page::Settings);
        let note = u16::from((self.status.is_some() || reminder.is_some()) && self.modal.is_none());
        let [top, body, status, hints] = Layout::vertical([
            Constraint::Length(1),
            Constraint::Min(1),
            Constraint::Length(note),
            Constraint::Length(rows),
        ])
        .areas(area);
        self.header(frame, top);
        match self.page {
            Page::Search => self.render_search(frame, body),
            Page::Detail => self.render_detail(frame, body),
            Page::Downloads => self.render_downloads(frame, body),
            Page::Settings if self.updates.open => self.render_updates(frame, body),
            Page::Settings => self.render_settings(frame, body),
        }
        if let Some(message) = &self.status
            && note > 0
        {
            let (text, color) = match message {
                Status::Info(text) => (text, MUTED),
                Status::Success(text) => (text, OK),
                Status::Warning(text) => (text, WARN),
                Status::Error(text) => (text, ERROR),
            };
            frame.render_widget(fit(&format!(" {text}"), status.width).fg(color), status);
        } else if let Some(reminder) = reminder
            && note > 0
        {
            frame.render_widget(fit(&reminder, status.width).fg(ACCENT), status);
            self.mouse.add(status, Hit::Nav(Page::Settings));
        }
        if let Some(modal) = &self.modal {
            // 小窗口中弹层会紧贴底下的边框。只显示弹层，避免两套按钮同时出现。
            if area.width < 60 || area.height < 17 {
                frame.render_widget(Clear, area);
                frame.render_widget(Block::new().bg(BG), area);
            }
            self.mouse = self.render_popup(frame, modal);
        } else {
            frame.render_widget(Block::new().bg(PANEL), hints);
            self.mouse.buttons(frame, hints, &buttons, primary);
        }
        if monochrome() {
            // NO_COLOR 下 crossterm 切换颜色会重置粗体和反显，绘制前统一清除颜色。
            frame
                .buffer_mut()
                .set_style(area, Style::new().fg(Color::Reset).bg(Color::Reset));
        }
    }

    fn header(&mut self, frame: &mut Frame, area: Rect) {
        frame.render_widget(Block::new().bg(PANEL), area);
        let wide = area.width >= 76;
        let mut titles = if wide {
            ["1  搜索", "2  资源详情", "3  下载管理", "4  设置"]
        } else {
            ["1 搜索", "2 资源", "3 下载", "4 设置"]
        };
        if self.updates.available() {
            titles[3] = if wide { "4  设置 •" } else { "4 设置•" };
        }
        let nav_width = titles.iter().map(|s| s.width() as u16 + 2).sum::<u16>() + 3;
        let [brand, nav, info, window] = Layout::horizontal([
            Constraint::Length(if wide { 20 } else { 0 }),
            Constraint::Length(nav_width),
            Constraint::Min(0),
            Constraint::Length(if area.width >= 82 { 12 } else { 7 }),
        ])
        .areas(area);
        if wide {
            frame.render_widget(Line::from("  Collection Down").bold(), brand);
        }
        let mut x = nav.x;
        for (title, page) in
            titles
                .iter()
                .zip([Page::Search, Page::Detail, Page::Downloads, Page::Settings])
        {
            let width = title.width() as u16 + 2;
            self.mouse
                .add(Rect::new(x, nav.y, width, 1), Hit::Nav(page));
            x += width + 1;
        }
        frame.render_widget(
            Tabs::new(
                titles
                    .into_iter()
                    .enumerate()
                    .map(|(i, title)| tab_label(title, i == self.page as usize)),
            )
            .padding("", "")
            .select(self.page as usize)
            .divider(" ")
            .style(Style::new().fg(MUTED))
            .highlight_style(highlight().fg(TEXT)),
            nav,
        );
        if self.page != Page::Downloads && !self.queue.jobs.is_empty() {
            let pending = self.queue.pending();
            let failed = self.queue.failed();
            let badge = if failed > 0 {
                Some(format!("失败 {failed}  ").fg(ERROR))
            } else if pending > 0 {
                Some(format!("下载中 {pending}  ").fg(ACCENT))
            } else {
                None
            };
            if let Some(badge) = badge
                && badge.width() <= usize::from(info.width)
            {
                let rect = Rect::new(
                    info.right() - badge.width() as u16,
                    area.y,
                    badge.width() as u16,
                    1,
                );
                frame.render_widget(badge, rect);
                self.mouse.add(rect, Hit::Nav(Page::Downloads));
            }
        }
        let help = if window.width >= 12 { "? 帮助" } else { "?" };
        self.mouse
            .buttons(frame, window, &[(help, Hit::Help), ("×", Hit::Quit)], false);
    }

    fn actions(&self) -> (Vec<(&'static str, Hit)>, bool) {
        use super::task::Phase;
        use Hit::Shortcut as Key;
        if self.loading().is_some()
            && matches!(self.page, Page::Search | Page::Detail)
            && !(self.page == Page::Search && self.search.editing)
        {
            return (vec![("Esc 取消请求", Key(Esc))], false);
        }
        let mut keys = vec![];
        let mut primary = false;
        match self.page {
            Page::Search if self.search.is_csv() => {
                if self.search.result_count() > 0 {
                    keys.push(("Enter 查看资源", Key(Enter)));
                    primary = !self.search.editing;
                } else if self.loading().is_none() && self.search.csv.index.is_none() {
                    keys.push(("Enter 加载", Key(Enter)));
                }
                if self.search.editing {
                    if self.search.result_count() > 0 {
                        keys.push(("↓ 结果", Key(Down)));
                    }
                } else {
                    keys.push(("/ 输入", Key(Char('/'))));
                }
                keys.push(("Tab 切换类型", Key(Tab)));
                if self.loading().is_some() {
                    keys.push(("Esc 取消请求", Key(Esc)));
                } else if self.search.editing {
                    keys.push(("Esc 结束输入", Key(Esc)));
                }
            }
            Page::Search if self.search.editing => {
                keys.push(("Enter 提交", Key(Enter)));
                keys.push(("Tab 切换类型", Key(Tab)));
                if !self.search.items.is_empty() {
                    keys.push(("↓ 结果", Key(Down)));
                }
                keys.push(("Esc 结束输入", Key(Esc)));
            }
            Page::Search => {
                if !self.search.items.is_empty() {
                    keys.push(("Enter 查看资源", Key(Enter)));
                    primary = true;
                }
                keys.push(("/ 输入", Key(Char('/'))));
                if self.search.items.is_empty() {
                    keys.push(("Tab 切换类型", Key(Tab)));
                }
                if self.search.page > 1 {
                    keys.push(("← 上一页", Key(Left)));
                }
                if !self.search.items.is_empty() {
                    keys.push(("→ 下一页", Key(Right)));
                }
                if self.can_retry_query() {
                    keys.push(("r 重试", Key(Char('r'))));
                }
            }
            Page::Detail if self.detail.catalog.is_none() => {
                keys.push(("/ 搜索", Key(Char('/'))));
                if self.can_retry_query() {
                    keys.push(("r 重试", Key(Char('r'))));
                }
            }
            Page::Detail => {
                let root = &self.detail.catalog.as_ref().unwrap().root;
                let (selected, total) = root.counts();
                if selected > 0 {
                    keys.push(("d 下载", Key(Char('d'))));
                }
                primary = true;
                let checked = root.at(self.detail.tree.selected()).is_some_and(|node| {
                    let (checked, total) = node.counts();
                    checked > 0 && checked == total
                });
                keys.push((
                    if checked {
                        "Space 取消"
                    } else {
                        "Space 选择"
                    },
                    Key(Char(' ')),
                ));
                if selected < total {
                    keys.push(("A 全选", Key(Char('A'))));
                }
                if selected > 0 {
                    keys.push(("c 清空", Key(Char('c'))));
                }
                keys.push((
                    if self.detail.info {
                        "Tab 列表"
                    } else {
                        "Tab 信息"
                    },
                    Key(Tab),
                ));
                keys.push(("r 刷新", Key(Char('r'))));
                if !self.detail.info {
                    keys.push(("Esc 返回", Key(Esc)));
                }
            }
            Page::Downloads => {
                let jobs = &self.queue.jobs;
                if self
                    .table
                    .selected()
                    .and_then(|i| jobs.get(i))
                    .is_some_and(|job| matches!(job.phase, Phase::Failed(_)))
                {
                    keys.push(("r 重试", Key(Char('r'))));
                    primary = true;
                }
                if self.queue.failed() > 0 {
                    keys.push(("R 重试全部失败", Key(Char('R'))));
                }
                if self.detail.catalog.is_some() {
                    keys.push(("Esc 返回资源", Key(Esc)));
                }
                keys.push(("/ 搜索", Key(Char('/'))));
            }
            Page::Settings if self.preferences.input.is_some() => {
                primary = true;
                keys.push(("Enter 确认修改", Key(Enter)));
                keys.push(("Esc 取消编辑", Key(Esc)));
            }
            Page::Settings if self.updates.open => {
                keys.push(("Enter 操作", Key(Enter)));
                keys.push(("PgUp 上翻", Key(ratatui::crossterm::event::KeyCode::PageUp)));
                keys.push((
                    "PgDn 下翻",
                    Key(ratatui::crossterm::event::KeyCode::PageDown),
                ));
                keys.push(("Esc 返回", Key(Esc)));
            }
            Page::Settings => {
                keys.push(("u 关于与更新", Key(Char('u'))));
                let changed = self.preferences.draft != self.settings;
                if changed {
                    keys.push(("s 保存", Key(Char('s'))));
                    primary = true;
                }
                let toggle = self.preferences.index == 4;
                keys.push((
                    if toggle {
                        "Enter 切换"
                    } else {
                        "Enter 编辑"
                    },
                    Key(Enter),
                ));
                if (1..=3).contains(&self.preferences.index) {
                    keys.push(("← 减少", Key(Left)));
                    keys.push(("→ 增加", Key(Right)));
                }
                keys.push((
                    if changed {
                        "Esc 放弃修改"
                    } else {
                        "Esc 返回"
                    },
                    Key(Esc),
                ));
            }
        }
        (keys, primary)
    }

    fn render_popup(&self, frame: &mut Frame, modal: &Modal) -> MouseMap {
        let mut mouse = MouseMap::default();
        let width = frame.area().width.saturating_sub(4).min(52);
        let mut confirm = false;
        let mut options = Vec::new();
        let (title, color, lines) = match modal {
            Modal::Help => (
                "快捷键",
                TEXT,
                vec![
                    key("1–4", "搜索 / 资源 / 下载 / 设置"),
                    key("/  Tab  F5", "输入 / 切换搜索 / 刷新 CSV"),
                    key("↑↓  ←→", "移动 / 翻页或展开收起"),
                    key("Space  d", "勾选资源或整组 / 下载"),
                    key("a  A  c", "选当前组 / 全选 / 清空"),
                    key("Tab  z", "切换信息 / 折叠展开全部"),
                    key("r  R", "刷新或重试 / 重试全部失败"),
                    key("Enter  s", "编辑设置 / 保存"),
                    key("Esc", "结束输入或返回"),
                    key("q  Ctrl+C", "退出程序"),
                ],
            ),
            Modal::Error(message) => (
                "操作提示",
                ERROR,
                vec![message.as_str().into(), Line::default()],
            ),
            Modal::Quit => (
                "确认退出",
                WARN,
                vec![
                    format!("还有 {} 个任务未完成。", self.queue.pending()).into(),
                    "退出会停止队列，已保存的分片可在下次下载同一文件时复用。"
                        .fg(MUTED)
                        .into(),
                    Line::default(),
                ],
            ),
            Modal::Download {
                counts,
                enabled,
                cursor,
            } => {
                let total: usize = counts
                    .iter()
                    .zip(enabled)
                    .filter(|(_, on)| **on)
                    .map(|(n, _)| *n)
                    .sum();
                let mut lines = vec![];
                if let Some(catalog) = &self.detail.catalog {
                    let dir = catalog.directory(&self.settings.directory);
                    let path = fit_path(&dir.display().to_string(), width - 3);
                    lines.push(format!("  {path}").fg(MUTED).into());
                }
                lines.push(Line::default());
                for (i, kind) in Kind::ALL.iter().enumerate() {
                    if counts[i] == 0 {
                        continue;
                    }
                    options.push((lines.len() as u16, i));
                    let mark = if enabled[i] {
                        "[✓]".fg(OK)
                    } else {
                        "[ ]".fg(MUTED)
                    };
                    let label = format!("  {}", kind.label());
                    let amount = format!("{} 个文件  ", counts[i]);
                    let gap = usize::from(width).saturating_sub(5 + label.width() + amount.width());
                    let line = Line::from(vec![
                        if i == *cursor {
                            "› ".fg(TEXT)
                        } else {
                            "  ".into()
                        },
                        mark,
                        label.into(),
                        " ".repeat(gap).into(),
                        amount.fg(MUTED),
                    ]);
                    lines.push(if i == *cursor {
                        line.style(highlight())
                    } else {
                        line
                    });
                }
                lines.push(Line::default());
                let policy = if self.settings.overwrite {
                    "覆盖已有文件"
                } else {
                    "跳过已有文件"
                };
                confirm = total > 0;
                lines.push(if !confirm {
                    "  请至少选择一种文件".fg(WARN).into()
                } else {
                    Line::from(vec![
                        format!("  共 {total} 个文件").bold(),
                        format!("  ·  {policy}").fg(if self.settings.overwrite {
                            WARN
                        } else {
                            MUTED
                        }),
                    ])
                });
                ("确认下载", TEXT, lines)
            }
        };
        let inner = Paragraph::new(lines).wrap(Wrap { trim: false });
        let area = frame.area();
        let height = (inner.line_count(width) + 1).min(usize::from(area.height - 2)) as u16;
        let popup = centered(area, width + 2, height + 2);
        // 若弹窗边界正好穿过一个全角字符，终端会吞掉边框的第一列。
        let buffer = frame.buffer_mut();
        buffer.set_style(
            area,
            Style::new()
                .fg(EDGE)
                .bg(BG)
                .remove_modifier(Modifier::BOLD | Modifier::REVERSED),
        );
        if popup.x > area.x {
            for y in popup.y..popup.bottom() {
                let cell = &mut buffer[(popup.x - 1, y)];
                if cell.symbol().width() > 1 {
                    cell.set_symbol(" ");
                }
            }
        }
        let block = Block::bordered()
            .title(format!(" {title} ").fg(color).bold())
            .border_set(border::ROUNDED)
            .style(Style::new().bg(PANEL).fg(TEXT))
            .border_style(Style::new().fg(ACTIVE_EDGE));
        let body = block.inner(popup);
        frame.render_widget(Clear, popup);
        frame.render_widget(inner.block(block), popup);
        for (row, index) in options {
            mouse.add(
                Rect::new(body.x, body.y + row, body.width, 1),
                Hit::Kind(index),
            );
        }
        let actions: &[(&str, Hit)] = match modal {
            Modal::Download { .. } if confirm => &[
                ("Enter 确认下载", Hit::Shortcut(Enter)),
                ("Space 勾选", Hit::Shortcut(Char(' '))),
                ("Esc 取消", Hit::Shortcut(Esc)),
            ],
            Modal::Download { .. } => &[
                ("Space 勾选", Hit::Shortcut(Char(' '))),
                ("Esc 取消", Hit::Shortcut(Esc)),
            ],
            Modal::Quit => &[
                ("Enter 退出", Hit::Shortcut(Enter)),
                ("Esc 继续下载", Hit::Shortcut(Esc)),
            ],
            _ => &[("Esc 关闭", Hit::Shortcut(Esc))],
        };
        mouse.buttons(
            frame,
            Rect::new(body.x, body.bottom() - 1, body.width, 1),
            actions,
            confirm,
        );
        mouse
    }
}
