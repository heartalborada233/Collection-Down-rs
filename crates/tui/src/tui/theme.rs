use ratatui::{
    prelude::*,
    widgets::{Block, BorderType, Padding, Scrollbar, ScrollbarState},
};
use unicode_segmentation::UnicodeSegmentation;
use unicode_width::UnicodeWidthStr;

// 用明暗区分面板和焦点，彩色只用于主操作、进度和状态。
pub const BG: Color = Color::Rgb(24, 24, 23);
pub const PANEL: Color = Color::Rgb(32, 32, 30);
pub const FOCUS: Color = Color::Rgb(59, 59, 55);
pub const EDGE: Color = Color::Rgb(73, 73, 68);
pub const ACTIVE_EDGE: Color = Color::Rgb(129, 127, 117);
pub const TEXT: Color = Color::Rgb(231, 229, 222);
pub const MUTED: Color = Color::Rgb(174, 172, 163);
pub const ACCENT: Color = Color::Rgb(214, 186, 139);
pub const OK: Color = Color::Rgb(166, 192, 149);
pub const WARN: Color = Color::Rgb(231, 170, 106);
pub const ERROR: Color = Color::Rgb(238, 145, 129);

pub fn monochrome() -> bool {
    ratatui::crossterm::style::Colored::ansi_color_disabled_memoized()
}

fn inverse(background: Color) -> Style {
    if monochrome() {
        Style::new().reversed().bold()
    } else {
        Style::new().fg(BG).bg(background).bold()
    }
}

pub fn primary() -> Style {
    inverse(ACCENT)
}

/// 单色终端用括号代替高亮，宽度与彩色标签的左右留白一致。
pub fn tab_label(title: &str, selected: bool) -> String {
    if selected && monochrome() {
        format!("[{title}]")
    } else {
        format!(" {title} ")
    }
}

pub fn highlight() -> Style {
    Style::new().bg(FOCUS).bold()
}

pub fn text_selection() -> Style {
    inverse(MUTED)
}

pub fn panel(title: impl Into<String>, focused: bool) -> Block<'static> {
    let title = title.into();
    let block = Block::bordered()
        .border_type(BorderType::Rounded)
        .style(Style::new().bg(PANEL).fg(TEXT))
        .border_style(Style::new().fg(if focused { ACTIVE_EDGE } else { EDGE }))
        .padding(Padding::horizontal(1));
    if title.is_empty() {
        return block;
    }
    block.title(
        format!(" {title} ")
            .fg(if focused { TEXT } else { MUTED })
            .bold(),
    )
}

pub fn field(label: &str, value: impl Into<String>) -> Line<'static> {
    Line::from(vec![
        format!("{label}  ").fg(MUTED),
        Span::raw(value.into()),
    ])
}

pub fn key(label: &str, help: &str) -> Line<'static> {
    Line::from(vec![
        format!(" {label:<11}").fg(TEXT).bold(),
        help.to_owned().fg(MUTED),
    ])
}

pub fn fit(text: &str, width: u16) -> String {
    let width = usize::from(width);
    if width == 0 {
        return String::new();
    }
    if text.width() <= width {
        return text.into();
    }
    let mut available = width - 1;
    let mut out = String::new();
    for c in text.graphemes(true) {
        let n = c.width();
        if n > available {
            break;
        }
        available -= n;
        out.push_str(c);
    }
    out.push('…');
    out
}

/// 路径较长时保留开头和文件名，截断处始终在完整字符之间。
pub fn fit_path(path: &str, width: u16) -> String {
    if path.width() <= usize::from(width) || width < 8 {
        return fit(path, width);
    }
    let head = fit(path, (width / 4).min(14));
    let mut remaining = usize::from(width) - head.width();
    let mut start = path.len();
    for (index, cluster) in path.grapheme_indices(true).rev() {
        if cluster.width() > remaining {
            break;
        }
        start = index;
        remaining -= cluster.width();
    }
    format!("{head}{}", &path[start..])
}

pub fn centered(area: Rect, width: u16, height: u16) -> Rect {
    Rect::new(
        area.x + area.width.saturating_sub(width) / 2,
        area.y + area.height.saturating_sub(height) / 2,
        area.width.min(width),
        area.height.min(height),
    )
}

pub fn empty(frame: &mut Frame, area: Rect, title: &str, hint: &str) {
    let text = vec![
        Line::from(title).bold(),
        Line::default(),
        Line::from(hint).fg(MUTED),
    ];
    frame.render_widget(
        ratatui::widgets::Paragraph::new(text).centered(),
        centered(area, area.width, 3),
    );
}

pub fn spinner(tick: usize) -> &'static str {
    ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"][tick % 10]
}

/// 把滚动条放在右边框上，滚动范围和鼠标滚轮使用相同的可见行数。
pub fn scroll_bar(frame: &mut Frame, rows: Rect, total: usize, offset: usize) {
    let visible = usize::from(rows.height);
    if visible == 0 || total <= visible {
        return;
    }
    let mut state = ScrollbarState::new(total - visible + 1)
        .viewport_content_length(visible)
        .position(offset);
    let bar = Scrollbar::default()
        .begin_symbol(None)
        .end_symbol(None)
        .track_symbol(Some("│"))
        .track_style(Style::new().fg(EDGE))
        .thumb_symbol("┃")
        .thumb_style(Style::new().fg(MUTED));
    frame.render_stateful_widget(
        bar,
        Rect::new(rows.right() + 1, rows.y, 1, rows.height),
        &mut state,
    );
}

pub fn bytes(size: f64) -> String {
    if size < 1024. {
        format!("{size:.0} B")
    } else if size < 1048576. {
        format!("{:.1} KiB", size / 1024.)
    } else if size < 1073741824. {
        format!("{:.1} MiB", size / 1048576.)
    } else {
        format!("{:.2} GiB", size / 1073741824.)
    }
}
