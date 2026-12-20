use super::theme::{MUTED, text_selection};
use ratatui::crossterm::event::{
    KeyCode::{self, *},
    KeyEvent, KeyModifiers,
};
use ratatui::prelude::*;
use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;
use unicode_width::UnicodeWidthStr;

/// 单行文本。光标和选区用 UTF-8 字节位置，滚动和鼠标用终端列。
#[derive(Default)]
pub struct Editor {
    text: String,
    cursor: usize,
    anchor: usize,
    left: usize,
    columns: Vec<usize>,
}

impl Editor {
    pub fn selected(text: String) -> Self {
        Self {
            cursor: text.len(),
            text,
            ..Self::default()
        }
    }

    pub fn text(&self) -> &str {
        &self.text
    }

    pub fn select_all(&mut self) {
        self.anchor = 0;
        self.cursor = self.text.len();
    }

    fn selection(&self) -> Range<usize> {
        self.anchor.min(self.cursor)..self.anchor.max(self.cursor)
    }

    pub fn insert_str(&mut self, value: &str) {
        let range = self.selection();
        let end = range.start + value.len();
        self.text.replace_range(range, value);
        self.columns.clear();
        // 插入或删除后两侧字符可能组成一个新字形，避免光标落在字形内部。
        self.cursor = if end == self.text.len() {
            end
        } else {
            self.text
                .grapheme_indices(true)
                .find(|&(i, _)| i >= end)
                .map_or(self.text.len(), |(i, _)| i)
        };
        self.anchor = self.cursor;
    }

    fn adjacent(&self, key: KeyCode, word: bool) -> usize {
        let backward = matches!(key, Left | Backspace);
        if word {
            let mut stops = self
                .text
                .split_word_bound_indices()
                .filter(|(_, part)| !part.trim().is_empty())
                .map(|(i, part)| if key == Delete { i + part.len() } else { i });
            return if backward {
                stops.rfind(|&i| i < self.cursor).unwrap_or(0)
            } else {
                stops.find(|&i| i > self.cursor).unwrap_or(self.text.len())
            };
        }
        if backward {
            self.text[..self.cursor]
                .grapheme_indices(true)
                .next_back()
                .map_or(0, |(i, _)| i)
        } else {
            self.cursor
                + self.text[self.cursor..]
                    .graphemes(true)
                    .next()
                    .map_or(0, str::len)
        }
    }

    pub fn edit(&mut self, key: KeyEvent) {
        let ctrl = key.modifiers.contains(KeyModifiers::CONTROL);
        let alt = key.modifiers.contains(KeyModifiers::ALT);
        let pos = match key.code {
            Char('a') if ctrl => return self.select_all(),
            Char('u') if ctrl => {
                self.select_all();
                return self.insert_str("");
            }
            Char(c) if !ctrl && !alt && !c.is_control() => {
                return self.insert_str(c.encode_utf8(&mut [0; 4]));
            }
            Backspace | Delete if !ctrl => {
                if self.anchor == self.cursor {
                    self.anchor = self.adjacent(key.code, alt);
                }
                return self.insert_str("");
            }
            Home => 0,
            End => self.text.len(),
            Left if ctrl && alt => 0,
            Right if ctrl && alt => self.text.len(),
            Left | Right if !alt => self.adjacent(key.code, ctrl),
            _ => return,
        };
        self.cursor = pos;
        if !key.modifiers.contains(KeyModifiers::SHIFT) {
            self.anchor = pos;
        }
    }

    pub fn place_cursor(&mut self, x: u16) {
        self.cursor = self
            .columns
            .get(usize::from(x))
            .copied()
            .unwrap_or(self.text.len());
        self.anchor = self.cursor;
    }

    pub fn render(&mut self, frame: &mut Frame, area: Rect, focused: bool, placeholder: &str) {
        self.columns.clear();
        if area.is_empty() {
            return;
        }
        if self.text.is_empty() {
            self.left = 0;
            frame.render_widget(format!(" {placeholder}").fg(MUTED), area);
            if focused {
                frame.set_cursor_position(area.as_position());
            }
            return;
        }

        let selection = self.selection();
        let width = usize::from(area.width);
        // 把行尾的插入位置也作为一格处理，避免输入填满后光标移到边框。
        let glyphs = self.text.grapheme_indices(true);
        let mut total = 0;
        let mut caret = 0;
        let mut caret_width = 1;
        for (index, glyph) in glyphs.clone().chain([(self.text.len(), " ")]) {
            let cells = glyph.width();
            if index == self.cursor {
                caret = total;
                caret_width = cells.clamp(1, width);
            }
            total += cells;
        }
        let start = self
            .left
            .min(caret)
            .min(total.saturating_sub(width))
            .max((caret + caret_width).saturating_sub(width));

        let mut spans = Vec::new();
        let mut column = 0;
        for (index, glyph) in glyphs {
            let cells = glyph.width();
            if column < start {
                column += cells;
                continue;
            }
            if spans.is_empty() {
                self.left = column;
            }
            if column + cells > self.left + width {
                self.columns.push(index);
                break;
            }
            spans.push(if selection.contains(&index) {
                Span::styled(glyph, text_selection())
            } else {
                Span::raw(glyph)
            });
            self.columns.extend(std::iter::repeat_n(index, cells));
            column += cells;
        }
        frame.render_widget(Line::from(spans), area);
        if focused {
            // 输入法候选窗跟随终端的真实光标。
            frame.set_cursor_position((area.x + (caret - self.left) as u16, area.y));
        }
    }
}
