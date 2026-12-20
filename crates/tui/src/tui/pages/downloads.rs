use crate::tui::{
    app::{App, Status},
    event::movement,
    mouse::Hit,
    task::{Job, Phase},
    theme::*,
};
use ratatui::crossterm::event::KeyCode::{self, *};
use ratatui::{
    prelude::*,
    widgets::{LineGauge, Paragraph, Row, Table, Wrap},
};

trait JobView {
    fn group(&self) -> &str;
    fn badge(&self) -> Span<'static>;
}

impl JobView for Job {
    fn group(&self) -> &str {
        let parent = self
            .request
            .destination
            .parent()
            .and_then(|p| p.file_name())
            .and_then(|s| s.to_str())
            .unwrap_or("—");
        match parent {
            "static" => "原图",
            "static_watermarked" => "水印图",
            "video" => "视频",
            "video_watermarked" => "水印视频",
            "thumbup" => "点赞动画",
            "loading" => "加载动画",
            "playicon" => "播放图标",
            "png" | "webp" | "gif" => "表情包",
            other => other,
        }
    }

    fn badge(&self) -> Span<'static> {
        match self.phase {
            Phase::Paused => "已暂停".fg(MUTED),
            Phase::Cancelled => "已取消".fg(MUTED),
            Phase::Exporting => "导出中".fg(ACCENT),
            Phase::Waiting => "等待中".fg(MUTED),
            Phase::Running { .. } if self.bytes.render.is_some() => "渲染中".fg(ACCENT),
            Phase::Running { .. } => "下载中".fg(ACCENT),
            Phase::Done => "已完成".fg(OK),
            Phase::Skipped => "已跳过".fg(MUTED),
            Phase::Failed(_) => "失败".fg(ERROR),
        }
    }
}

impl App {
    pub fn downloads_key(&mut self, code: KeyCode) {
        let Some(index) = self.table.selected() else {
            return;
        };
        match code {
            Char('r') | Char('R') => {
                let count = self.queue.retry((code == Char('r')).then_some(index));
                self.status = Some(if count == 0 {
                    Status::Info("没有可重试的失败任务".into())
                } else {
                    Status::Success(format!("已重新排队 {count} 项"))
                });
            }
            _ => self
                .table
                .select(Some(movement(code, index, self.queue.jobs.len()))),
        }
    }

    pub fn render_downloads(&mut self, frame: &mut Frame, area: Rect) {
        let jobs = &self.queue.jobs;
        if jobs.is_empty() {
            empty(frame, area, "下载队列为空", "在资源页勾选文件，按 d 下载");
            return;
        }
        let pending = self.queue.pending();
        let failed = self.queue.failed();
        let skipped = jobs
            .iter()
            .filter(|job| matches!(job.phase, Phase::Skipped))
            .count();
        let done = jobs.len() - pending - failed - skipped;
        let wide = area.width >= 72;
        let [summary, list, detail] = Layout::vertical([
            Constraint::Length(if !wide && pending > 0 { 2 } else { 1 }),
            Constraint::Min(4),
            Constraint::Length(if area.height >= 16 { 3 } else { 2 }),
        ])
        .areas(area);
        let mut labels = vec![];
        for (label, count, color) in [
            ("已完成", done, OK),
            ("跳过", skipped, MUTED),
            ("失败", failed, ERROR),
            ("剩余", pending, TEXT),
        ] {
            if count > 0 {
                labels.push(format!(" {label} {count} ").fg(color));
            }
        }
        let summary_line = Line::from(labels);
        if pending > 0 {
            let speed: f64 = jobs.iter().map(|job| job.speed).sum();
            let fraction = jobs.iter().map(Job::fraction).sum::<f64>() / jobs.len() as f64;
            let bar = if wide {
                let x = summary.x + (summary_line.width() as u16 + 2).min(summary.width - 22);
                Rect::new(x, summary.y, summary.right() - x, 1)
            } else {
                Rect::new(summary.x, summary.y + 1, summary.width, 1)
            };
            let speed = if speed > 0. && bar.width >= 28 {
                format!("{}/s  ", bytes(speed))
            } else {
                String::new()
            };
            frame.render_widget(
                LineGauge::default()
                    .ratio(fraction.clamp(0., 1.))
                    .line_set(symbols::line::THICK)
                    .label(format!(" {speed}{:.0}%", fraction * 100.).fg(ACCENT))
                    .filled_style(ACCENT)
                    .unfilled_style(EDGE),
                bar,
            );
        }
        frame.render_widget(summary_line, summary);

        let block = panel("下载队列", true).title_top(
            Line::from(format!(" 共 {} 个文件 ", jobs.len()))
                .fg(MUTED)
                .right_aligned(),
        );
        let [_, row_area] =
            Layout::vertical([Constraint::Length(1), Constraint::Min(0)]).areas(block.inner(list));
        self.mouse.add(row_area, Hit::Jobs);
        let group_width = if wide { 16 } else { 8 };
        let speed_width = if wide { 13 } else { 0 };
        let name_width = row_area
            .width
            .saturating_sub(group_width + speed_width + 18);
        let rows = jobs.iter().map(|job| {
            let name = job
                .request
                .destination
                .file_name()
                .unwrap_or_default()
                .to_string_lossy();
            let progress = if matches!(job.phase, Phase::Waiting | Phase::Skipped) {
                "—".fg(MUTED)
            } else {
                format!("{:.0}%", job.fraction() * 100.).fg(TEXT)
            };
            Row::new(vec![
                Span::raw(fit_path(&name, name_width)),
                fit(job.group(), group_width).fg(MUTED),
                job.badge(),
                progress,
                if job.speed > 0. {
                    format!("{}/s", bytes(job.speed)).fg(TEXT)
                } else {
                    "—".fg(MUTED)
                },
            ])
        });
        let widths = [
            Constraint::Min(1),
            Constraint::Length(group_width),
            Constraint::Length(7),
            Constraint::Length(5),
            Constraint::Length(speed_width),
        ];
        let table = Table::new(rows, widths)
            .header(
                Row::new(["文件", "分组", "状态", "进度", "速度"]).style(Style::new().fg(MUTED)),
            )
            .block(block)
            .row_highlight_style(highlight())
            .highlight_symbol("› ");
        frame.render_stateful_widget(table, list, &mut self.table);
        scroll_bar(frame, row_area, jobs.len(), self.table.offset());
        if let Some(job) = self.table.selected().and_then(|i| jobs.get(i)) {
            let mut lines = vec![];
            match &job.phase {
                Phase::Failed(reason) => lines.push(format!(" {reason}").fg(ERROR).into()),
                Phase::Skipped => lines.push(" 文件已存在，已跳过".fg(MUTED).into()),
                Phase::Waiting => lines.push(" 正在排队".fg(MUTED).into()),
                _ if let Some(render) = job.bytes.render => {
                    lines.push(
                        format!(" SVGA → APNG  ·  {} / {} 帧", render.written, render.total)
                            .fg(ACCENT)
                            .into(),
                    );
                }
                _ => {
                    let mut stats = vec![
                        format!(
                            " {} / {}  ",
                            bytes(job.bytes.written as f64),
                            bytes(job.bytes.total as f64)
                        )
                        .into(),
                    ];
                    if job.bytes.resumed > 0 {
                        stats.push(format!("已续传 {}", bytes(job.bytes.resumed as f64)).fg(MUTED));
                    }
                    lines.push(Line::from(stats));
                }
            }
            let path = job.request.destination.display().to_string();
            let width = detail.width.saturating_sub(2);
            lines.push(format!(" {}", fit_path(&path, width)).fg(MUTED).into());
            frame.render_widget(Paragraph::new(lines).wrap(Wrap { trim: false }), detail);
        }
    }
}
