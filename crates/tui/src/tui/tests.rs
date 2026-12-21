use super::{
    app::{App, Modal, Page, Query},
    pages::detail::Detail,
    resource::{Catalog, Node, Target},
    settings::Settings,
    task::Phase,
};
use crate::{
    bili::data::{CardItem, SearchItemType},
    downloader::DownloadRequest,
};
use ratatui::crossterm::event::{
    Event,
    KeyCode::{self, *},
    KeyEvent, KeyModifiers,
};
use ratatui::{Terminal, backend::TestBackend};
use std::time::Duration;
use unicode_width::UnicodeWidthStr;
mod csv;
mod mouse;

fn app() -> App {
    App::with_settings(Settings::default(), None).unwrap()
}

fn key(app: &mut App, code: KeyCode) {
    app.handle(Event::Key(KeyEvent::new(code, KeyModifiers::NONE)));
}

fn assert_caret(app: &mut App, width: u16, height: u16, position: (u16, u16)) {
    let mut terminal = Terminal::new(TestBackend::new(width, height)).unwrap();
    terminal.draw(|f| app.render(f)).unwrap();
    terminal.backend_mut().assert_cursor_position(position);
}

#[test]
fn input_selection_is_visible_until_a_modal_takes_focus() {
    use ratatui::style::{Color, Modifier};

    let mut app = app();
    app.handle(Event::Paste("abc".into()));
    key(&mut app, Tab);
    let (x, y) = mouse::locate(&screen(&mut app, 108, 25), "abc");
    let mut terminal = Terminal::new(TestBackend::new(108, 25)).unwrap();
    terminal.draw(|f| app.render(f)).unwrap();
    let buffer = terminal.backend().buffer();
    let selected = &buffer[(x, y)];
    if super::theme::monochrome() {
        assert_eq!((selected.fg, selected.bg), (Color::Reset, Color::Reset));
        assert!(selected.modifier.contains(Modifier::REVERSED));
    } else {
        assert_ne!(selected.bg, buffer[(x + 3, y)].bg);
    }

    key(&mut app, Enter);
    assert!(matches!(app.modal, Some(Modal::Error(_))));
    terminal.draw(|f| app.render(f)).unwrap();
    let dimmed = terminal.backend().buffer();
    assert_eq!(dimmed[(x, y)].style(), dimmed[(x + 3, y)].style());
    assert!(!dimmed[(x, y)].modifier.contains(Modifier::REVERSED));
}

#[test]
fn ime_cursor_tracks_chinese_latin_and_combining_marks() {
    let mut app = app();
    let (placeholder, y) = mouse::locate(&screen(&mut app, 108, 25), "输入关键词");
    let x = placeholder - 1;
    assert_caret(&mut app, 108, 25, (x, y));
    app.handle(Event::Paste("收藏A集".into()));
    assert_eq!(mouse::locate(&screen(&mut app, 108, 25), "收藏A集"), (x, y));
    assert_caret(&mut app, 108, 25, (x + 7, y));
    key(&mut app, Left);
    assert_caret(&mut app, 108, 25, (x + 5, y));
    key(&mut app, Backspace);
    assert_caret(&mut app, 108, 25, (x + 4, y));
    key(&mut app, Home);
    assert_caret(&mut app, 108, 25, (x, y));
    app.handle(Event::Paste("e\u{301}".into()));
    assert_caret(&mut app, 108, 25, (x + 1, y));
}

#[test]
fn single_line_edits_keep_combining_marks_and_emoji_together() {
    let mut app = app();
    app.handle(Event::Paste("中e\u{301}👩‍💻文".into()));
    key(&mut app, Left);
    app.handle(Event::Key(KeyEvent::new(Left, KeyModifiers::SHIFT)));
    app.handle(Event::Paste("测\r\n".into()));
    assert_eq!(app.search.input.text(), "中e\u{301}测文");
    key(&mut app, Backspace);
    key(&mut app, Backspace);
    assert_eq!(app.search.input.text(), "中文");
    key(&mut app, Delete);
    assert_eq!(app.search.input.text(), "中");

    app.handle(Event::Paste("👩💻".into()));
    key(&mut app, Left);
    key(&mut app, Char('\u{200d}'));
    assert_eq!(app.search.input.text(), "中👩‍💻");
    key(&mut app, Backspace);
    assert_eq!(app.search.input.text(), "中");
}

#[test]
fn word_selection_and_replacement_in_a_scrolled_settings_path() {
    let mut app = app();
    key(&mut app, Esc);
    key(&mut app, Char('4'));
    key(&mut app, Enter);
    let prefix = "我的下载/".repeat(8);
    app.handle(Event::Paste(format!("{prefix}my images")));
    let (x, y) = mouse::locate(&screen(&mut app, 44, 14), "my images");
    assert_caret(&mut app, 44, 14, (x + 9, y));
    app.handle(Event::Key(KeyEvent::new(
        Left,
        KeyModifiers::CONTROL | KeyModifiers::SHIFT,
    )));
    app.handle(Event::Paste("图片".into()));
    assert_eq!(
        app.preferences.input.as_ref().unwrap().text(),
        format!("{prefix}my 图片")
    );
    app.handle(Event::Key(KeyEvent::new(Char('a'), KeyModifiers::CONTROL)));
    key(&mut app, Char('新'));
    assert_eq!(app.preferences.input.as_ref().unwrap().text(), "新");
    app.handle(Event::Key(KeyEvent::new(Char('u'), KeyModifiers::CONTROL)));
    assert_eq!(app.preferences.input.as_ref().unwrap().text(), "");
}

#[test]
fn ime_cursor_uses_actual_settings_input_position_after_resize() {
    let mut app = app();
    key(&mut app, Esc);
    key(&mut app, Char('4'));
    key(&mut app, Enter);
    let path = r"D:\下载\收藏集";
    app.handle(Event::Paste(path.into()));
    for (w, h) in [(108, 25), (44, 14)] {
        let (x, y) = mouse::locate(&screen(&mut app, w, h), path);
        assert_caret(&mut app, w, h, (x + 14, y));
    }
    key(&mut app, Left);
    let (x, y) = mouse::locate(&screen(&mut app, 44, 15), path);
    assert_caret(&mut app, 44, 15, (x + 12, y));
}

fn screen(app: &mut App, width: u16, height: u16) -> String {
    let mut terminal = Terminal::new(TestBackend::new(width, height)).unwrap();
    terminal.draw(|f| app.render(f)).unwrap();
    let buffer = terminal.backend().buffer();
    let mut text = String::new();
    for y in 0..height {
        // 跳过中文宽字符占用的第二个单元格，与实际终端输出一致。
        let mut x = 0;
        while x < width {
            let symbol = buffer[(x, y)].symbol();
            text.push_str(symbol);
            x += symbol.width().max(1) as u16;
        }
        text.push('\n');
    }
    text
}

fn detail() -> Detail {
    let mut root = Node::new("测试收藏集", 42);
    for i in 0..2 {
        let mut group = Node::new(format!("第{}弹", i + 1), i + 1);
        for j in 0..3 {
            group.children.push(Node::card(
                &group.name,
                CardItem {
                    name: format!("中文典藏卡 {j}"),
                    id: j + 1,
                    cover: "https://example.org/a.png".into(),
                    watermarked_cover: Some("https://example.org/w.png".into()),
                    ..CardItem::default()
                },
                42,
                group.id,
            ));
        }
        root.children.push(group);
    }
    Detail::new(Catalog {
        target: Target {
            kind: SearchItemType::DLCACT,
            id: 42,
            name: root.name.clone(),
        },
        root,
        warnings: vec![],
    })
}

#[tokio::test]
async fn input_and_id_modes_do_not_trigger_shortcuts() {
    let mut app = app();
    app.handle(Event::Paste("中文\n关键词".into()));
    key(&mut app, Char('q'));
    key(&mut app, Char('3'));
    assert!(!app.quit && app.page == Page::Search);
    assert_eq!(app.search.input.text(), "中文关键词q3");
    key(&mut app, Tab);
    key(&mut app, Enter);
    assert!(matches!(app.modal, Some(Modal::Error(_))));
    key(&mut app, Esc);
    app.handle(Event::Key(KeyEvent::new(Char('u'), KeyModifiers::CONTROL)));
    app.handle(Event::Paste("1234".into()));
    key(&mut app, Enter);
    assert!(
        matches!(app.loading(),Some(Query::Open(t)) if t.id==1234 && t.kind==SearchItemType::DLCACT)
    );
    key(&mut app, Esc);
    assert!(app.loading().is_none() && app.page == Page::Search);
    key(&mut app, Tab);
    key(&mut app, Enter);
    assert!(matches!(app.loading(),Some(Query::Open(t)) if t.kind==SearchItemType::SUIT));
    key(&mut app, Esc);
    app.search.keyword = "测试".into();
    key(&mut app, Right);
    assert!(matches!(app.loading(), Some(Query::Search(_, 2))));
    key(&mut app, Esc);
    assert!(app.loading().is_none());
}

#[test]
fn folded_tree_and_modal_preserve_checked_items() {
    let mut app = app();
    app.detail = detail();
    app.page = Page::Detail;
    let info = screen(&mut app, 108, 25).replace('\\', "/");
    assert!(info.contains("资源信息") && info.contains("保存目录"));
    assert!(info.contains("downloads/收藏集-42/收藏集/第1弹"));
    key(&mut app, Char(' '));
    key(&mut app, Left);
    key(&mut app, Left);
    assert!(screen(&mut app, 108, 25).contains("已选 1/6"));
    key(&mut app, Down);
    key(&mut app, Char('a'));
    assert!(screen(&mut app, 108, 25).contains("已选 4/6"));
    key(&mut app, Char('c'));
    assert_eq!(app.detail.catalog.as_ref().unwrap().root.counts(), (0, 6));
    key(&mut app, Char('A'));
    key(&mut app, Char('d'));
    let dialog = screen(&mut app, 108, 25);
    assert!(dialog.contains("╭ 确认下载") && dialog.contains("共 6 个文件"));
    assert!(dialog.contains("收藏集-42"));
    key(&mut app, Char(' '));
    key(&mut app, Enter);
    assert!(app.modal.is_some() && app.queue.jobs.is_empty());
    key(&mut app, Down);
    key(&mut app, Char(' '));
    key(&mut app, Enter);
    assert!(app.page == Page::Downloads);
    assert_eq!(app.queue.pending(), 6);
    assert!(app.queue.jobs.iter().all(|j| {
        j.request
            .destination
            .parent()
            .unwrap()
            .ends_with("static_watermarked")
    }));
    key(&mut app, Char('q'));
    assert!(!app.quit && matches!(app.modal, Some(Modal::Quit)));
    key(&mut app, Esc);
    key(&mut app, Esc);
    assert!(app.page == Page::Detail);
    assert_eq!(app.detail.catalog.unwrap().root.counts(), (6, 6));
}

#[test]
fn layouts_handle_small_areas_and_unicode() {
    let mut app = app();
    app.detail = detail();
    for page in [Page::Search, Page::Detail, Page::Downloads, Page::Settings] {
        app.page = page;
        for (w, h) in [(1, 1), (40, 12), (44, 14), (78, 18), (90, 25), (130, 35)] {
            screen(&mut app, w, h);
        }
    }
    app.page = Page::Detail;
    let narrow = screen(&mut app, 70, 18);
    assert!(narrow.contains("资源列表") && !narrow.contains("资源信息"));
    key(&mut app, Tab);
    let narrow = screen(&mut app, 70, 18);
    assert!(narrow.contains("资源信息") && narrow.contains("水印图"));
    assert!(screen(&mut app, 108, 23).contains("资源列表"));
    app.modal = Some(Modal::Help);
    assert!(screen(&mut app, 78, 20).contains("快捷键"));
}

#[test]
fn f1_opens_help_without_editing_the_query() {
    let mut app = app();
    app.handle(Event::Paste("关键词".into()));
    key(&mut app, F(1));
    let help = screen(&mut app, 44, 14);
    assert!(help.contains("快捷键") && help.contains("退出程序") && help.contains("Esc 关闭"));
    key(&mut app, F(1));
    key(&mut app, Char('q'));
    assert_eq!(app.search.input.text(), "关键词q");
    assert!(!app.quit);
}

#[test]
fn queue_distinguishes_identical_names_and_only_offers_available_retries() {
    let mut app = app();
    app.page = Page::Downloads;
    app.queue.enqueue(
        ["static", "static_watermarked", "video", "video_watermarked"]
            .map(|dir| {
                (
                    DownloadRequest::new(
                        "https://example.org/test",
                        format!("收藏集/{dir}/同名.png"),
                    ),
                    None,
                )
            })
            .into(),
    );
    app.table.select(Some(0));
    for width in [44, 54, 71, 72, 90, 125] {
        let text = screen(&mut app, width, 14);
        assert!(text.contains("剩余 4"));
        assert!(text.contains("水印图") && text.contains("水印视频"));
        assert!(!text.contains("重试"));
    }
    app.queue.jobs[1].phase = Phase::Failed("测试失败".into());
    let pending = screen(&mut app, 108, 25);
    assert!(pending.contains("R 重试全部失败") && !pending.contains("r 重试"));
    key(&mut app, Down);
    let failed = screen(&mut app, 44, 14);
    assert!(failed.contains("r 重试") && failed.contains("测试失败"));
    key(&mut app, Char('r'));
    assert_eq!(app.queue.pending(), 4);
}

#[test]
fn refresh_keeps_selection_even_when_the_order_changes() {
    let mut d = detail();
    d.catalog.as_mut().unwrap().root.children[0].children[1].set_checked(true);
    d.tree.select(vec![0, 1]);
    d.replace(detail().catalog.unwrap());
    assert_eq!(d.tree.selected(), &[0, 1]);
    let mut next = detail().catalog.unwrap();
    next.root.children.swap(0, 1);
    d.replace(next);
    let root = &d.catalog.as_ref().unwrap().root;
    assert_eq!(root.counts(), (1, 6));
    assert!(root.children[1].children[1].checked);
}

#[test]
fn config_roundtrip_and_invalid_input() {
    let mut app = app();
    key(&mut app, Esc);
    key(&mut app, Char('4'));
    key(&mut app, Down);
    key(&mut app, Enter);
    key(&mut app, Char('0'));
    key(&mut app, Enter);
    assert!(matches!(app.modal, Some(Modal::Error(_))));
    key(&mut app, Esc);
    key(&mut app, Esc);
    key(&mut app, Enter);
    key(&mut app, Char('8'));
    key(&mut app, Enter);
    assert_eq!(app.preferences.draft.concurrent_files, 8);
    let toml = toml::to_string(&app.preferences.draft).unwrap();
    assert_eq!(
        toml::from_str::<Settings>(&toml).unwrap(),
        app.preferences.draft
    );
    key(&mut app, Esc);
    assert_eq!(app.settings, app.preferences.draft);
}

#[tokio::test]
async fn existing_video_is_skipped_before_refresh_and_has_a_clear_status() {
    use super::resource::video::VideoSource;
    let mut app = app();
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("已有视频.mp4");
    std::fs::write(&path, b"keep").unwrap();
    let request = DownloadRequest::new("https://example.org/old.mp4?deadline=1", &path);
    let source = VideoSource::Card {
        act_id: 42,
        pool_id: 1,
        card_id: 1,
        marked: false,
    };
    app.queue.enqueue(vec![(request, Some(source))]);
    app.page = Page::Downloads;
    app.table.select(Some(0));
    tokio::time::timeout(Duration::from_secs(3), async {
        while app.queue.pending() > 0 {
            app.update();
            tokio::task::yield_now().await;
        }
    })
    .await
    .unwrap();
    assert!(matches!(app.queue.jobs[0].phase, Phase::Skipped));
    let text = screen(&mut app, 100, 25);
    assert!(text.contains("文件已存在"));
    assert!(!text.contains("0 B / 0 B"));
    assert_eq!(std::fs::read(path).unwrap(), b"keep");
}

#[tokio::test]
async fn queue_limits_parallelism_and_retries_only_failed_jobs() {
    let mut app = app();
    app.page = Page::Downloads;
    app.settings.concurrent_files = 1;
    let first = DownloadRequest::new("file:///invalid", "not-downloaded.bin");
    let second = DownloadRequest::new("file:///invalid", "also-not-downloaded.bin");
    assert_eq!(
        app.queue
            .enqueue(vec![(first.clone(), None), (second, None), (first, None)]),
        2
    );
    app.table.select(Some(1));
    app.update();
    assert!(matches!(app.queue.jobs[0].phase, Phase::Running { .. }));
    assert!(matches!(app.queue.jobs[1].phase, Phase::Waiting));
    tokio::time::timeout(Duration::from_secs(3), async {
        while app.queue.pending() > 0 {
            tokio::task::yield_now().await;
            app.update();
        }
    })
    .await
    .unwrap();
    assert_eq!(app.queue.failed(), 2);
    key(&mut app, Char('r'));
    assert!(matches!(app.queue.jobs[0].phase, Phase::Failed(_)));
    assert!(matches!(app.queue.jobs[1].phase, Phase::Waiting));
    key(&mut app, Char('R'));
    assert_eq!(app.queue.pending(), 2);
    assert!(screen(&mut app, 62, 18).contains("等待中"));
}

#[tokio::test]
async fn session_keeps_servicing_the_queue_without_a_terminal_frame() {
    let mut app = app();
    app.settings.concurrent_files = 1;
    app.queue.enqueue(vec![
        (DownloadRequest::new("file:///invalid", "one.bin"), None),
        (DownloadRequest::new("file:///invalid", "two.bin"), None),
    ]);
    let session = super::Session::new(app);
    tokio::time::timeout(Duration::from_secs(3), async {
        while session.state.lock().unwrap().queue.pending() > 0 {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    })
    .await
    .unwrap();
    assert_eq!(session.state.lock().unwrap().queue.failed(), 2);
}

#[test]
fn update_pane_shows_only_this_client_and_keeps_download_draft() {
    use collection_core::updates::{Download, PROJECT, Update, View};
    let mut app = app();
    app.page = Page::Settings;
    app.preferences.draft.concurrent_files = 11;
    app.updates.view = Some(View {
        current: "0.1.0".into(),
        automatic: true,
        prereleases: false,
        last_checked: "2026-12-21 10:00".into(),
        status: "发现新版本".into(),
        notify: true,
        update: Some(Update {
            version: "1.2.3".into(),
            notes: "更新日志内容\n第二行\n第三行".into(),
            url: format!("{PROJECT}/releases/tag/v1.2.3"),
            downloads: vec![Download {
                name: "Collection-Down-1.2.3-tui-linux-x64-gnu.tar.gz".into(),
                url: format!(
                    "{PROJECT}/releases/download/v1.2.3/Collection-Down-1.2.3-tui-linux-x64-gnu.tar.gz"
                ),
            }],
        }),
    });
    let settings = screen(&mut app, 100, 26);
    assert!(settings.contains("关于与更新") && settings.contains("新版本 v1.2.3"));
    app.updates.open = true;
    let details = screen(&mut app, 120, 30);
    for label in [
        "更新日志内容",
        "问题反馈",
        "版本发布",
        "GitHub 主页",
        "跳过 v1.2.3",
        "稍后提醒",
        "检查更新",
    ] {
        assert!(details.contains(label), "{label}\n{details}");
    }
    for _ in 0..3 {
        key(&mut app, Down);
    }
    assert!(
        screen(&mut app, 160, 25)
            .contains("/releases/download/v1.2.3/Collection-Down-1.2.3-tui-linux-x64-gnu.tar.gz")
    );
    let narrow = screen(&mut app, 44, 14);
    assert!(narrow.contains("https://github.com"));
    key(&mut app, PageDown);
    assert!(screen(&mut app, 44, 14).contains("tar.gz"));
    key(&mut app, Down);
    key(&mut app, Down);
    key(&mut app, Enter);
    assert!(app.updates.reminder().is_none() && app.updates.available());
    key(&mut app, Esc);
    assert_eq!(app.preferences.draft.concurrent_files, 11);
    assert!(app.page == Page::Settings && !app.updates.open);
}
