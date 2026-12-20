use super::*;
use crate::bili::data::{SearchItem, SearchItemProps};
use ratatui::crossterm::event::{
    MouseButton, MouseEvent,
    MouseEventKind::{self, ScrollDown, ScrollUp},
};

const CLICK: MouseEventKind = MouseEventKind::Down(MouseButton::Left);

fn mouse(app: &mut App, kind: MouseEventKind, column: u16, row: u16) {
    app.handle(Event::Mouse(MouseEvent {
        kind,
        column,
        row,
        modifiers: KeyModifiers::NONE,
    }));
}

// 在实际渲染结果中找文字，避免测试与实现共用坐标计算而掩盖错位。
pub(super) fn locate(text: &str, label: &str) -> (u16, u16) {
    text.lines()
        .enumerate()
        .find_map(|(y, line)| {
            line.split_once(label)
                .map(|(before, _)| (before.width() as u16, y as u16))
        })
        .unwrap_or_else(|| panic!("找不到 {label}\n{text}"))
}

fn click(app: &mut App, label: &str) {
    let (x, y) = locate(&screen(app, 108, 25), label);
    mouse(app, CLICK, x, y);
}

#[test]
fn ime_cursor_and_clicks_share_the_scrolled_viewport() {
    let mut app = app();
    app.handle(Event::Paste(format!("{}末", "中文".repeat(10))));
    // 30 列输入区留出行尾光标后，完整容纳 14 个汉字。
    assert_caret(&mut app, 44, 16, (30, 3));
    let text = screen(&mut app, 44, 16);
    let (x, y) = locate(&text, "末");
    assert_eq!((x, y), (28, 3));
    mouse(&mut app, CLICK, x + 1, y);
    assert_caret(&mut app, 44, 16, (28, 3));
    key(&mut app, Char('A'));
    assert!(app.search.input.text().ends_with("文A末"));
    assert_caret(&mut app, 44, 16, (29, 3));
    let (x, y) = locate(&screen(&mut app, 108, 25), "末");
    assert_caret(&mut app, 108, 25, (x, y));
    key(&mut app, Home);
    assert_caret(&mut app, 44, 16, (2, 3));
    assert_eq!(locate(&screen(&mut app, 44, 16), "中文"), (2, 3));
}

#[tokio::test]
async fn search_field_handles_wide_text_and_submission() {
    let mut app = app();
    app.handle(Event::Paste("一二三".into()));
    click(&mut app, "二三");
    key(&mut app, Char('A'));
    assert_eq!(app.search.input.text(), "一A二三");
    click(&mut app, "搜索   │");
    assert!(matches!(app.loading(),Some(Query::Search(q,1)) if q=="一A二三"));
    click(&mut app, "Esc 取消请求");
    assert!(app.loading().is_none());
    click(&mut app, "Tab 切换类型");
    assert!(screen(&mut app, 108, 25).contains("打开   │"));
    app.handle(Event::Paste("42".into()));
    assert_eq!(app.search.input.text(), "42");
    click(&mut app, "装扮 ID");
    click(&mut app, "打开   │");
    assert!(
        matches!(app.loading(),Some(Query::Open(t)) if t.id==42 && t.kind==SearchItemType::SUIT)
    );
}

#[tokio::test]
async fn search_results_use_the_scrolled_index_and_ignore_blank_rows() {
    let mut app = app();
    app.search.items = (1..=20)
        .map(|id| SearchItem {
            name: format!("装扮{id}号"),
            id,
            properties: SearchItemProps {
                item_type: SearchItemType::SUIT,
                ..Default::default()
            },
            ..Default::default()
        })
        .collect();
    app.search.list.select(Some(0));
    screen(&mut app, 68, 18);
    mouse(&mut app, ScrollDown, 7, 7);
    let text = screen(&mut app, 68, 18);
    let (x, y) = locate(&text, "装扮5号");
    assert_eq!(app.search.list.offset(), 3);
    mouse(&mut app, CLICK, x, y);
    assert!(matches!(app.loading(), Some(Query::Open(target)) if target.id==5));
    key(&mut app, Esc);
    app.search.items.truncate(1);
    app.search.list.select(Some(0));
    screen(&mut app, 68, 18);
    mouse(&mut app, CLICK, 8, 8);
    assert!(app.loading().is_none());
}

#[test]
fn click_tree_checkbox_group_and_leaf_then_download() {
    let mut app = app();
    app.detail = detail();
    click(&mut app, "2  资源详情");
    click(&mut app, "[ ] 第1弹");
    assert_eq!(app.detail.catalog.as_ref().unwrap().root.counts(), (3, 6));
    click(&mut app, "第1弹");
    assert!(!screen(&mut app, 108, 25).contains("中文典藏卡 0"));
    click(&mut app, "第1弹");
    click(&mut app, "c 清空");
    click(&mut app, "中文典藏卡 1");
    assert!(app.detail.catalog.as_ref().unwrap().root.children[0].children[1].checked);
    mouse(&mut app, CLICK, 10, 17);
    assert_eq!(app.detail.catalog.as_ref().unwrap().root.counts(), (1, 6));
    click(&mut app, "d 下载");
    let dialog = screen(&mut app, 108, 25);
    let (x, y) = locate(&dialog, "[ ]  水印图");
    mouse(&mut app, CLICK, 62, 0);
    assert!(app.page == Page::Detail);
    mouse(&mut app, CLICK, x, y);
    assert!(screen(&mut app, 108, 25).contains("共 2 个文件"));
    click(&mut app, "Enter 确认下载");
    assert!(app.page == Page::Downloads);
    assert_eq!(app.queue.pending(), 2);
    click(&mut app, "×");
    assert!(matches!(app.modal, Some(Modal::Quit)));
    click(&mut app, "Esc 继续下载");
    assert!(!app.quit && app.modal.is_none());
}

#[test]
fn tree_wheel_stops_at_bottom_and_resizing_replaces_hit_areas() {
    let mut app = app();
    app.detail = detail();
    let root = &mut app.detail.catalog.as_mut().unwrap().root;
    for i in 3..=6 {
        let mut group = Node::new(format!("第{i}弹"), i);
        group.children.push(Node::card(
            &group.name,
            CardItem {
                name: format!("样例{i}"),
                id: i,
                cover: "//cdn/card.png".into(),
                ..Default::default()
            },
            42,
            i,
        ));
        root.children.push(group);
    }
    app.detail.tree.open(vec![1]);
    app.page = Page::Detail;
    screen(&mut app, 60, 14);
    for _ in 0..4 {
        mouse(&mut app, ScrollDown, 10, 6);
        screen(&mut app, 60, 14);
    }
    let last = screen(&mut app, 60, 14);
    assert!(last.contains("第6弹"));
    assert!(app.detail.tree.get_offset() > 0);
    let (x, y) = locate(&last, "中文典藏卡 2");
    mouse(&mut app, CLICK, x, y);
    assert_eq!(app.detail.catalog.as_ref().unwrap().root.counts().0, 1);
    screen(&mut app, 60, 14);
    for _ in 0..4 {
        mouse(&mut app, ScrollUp, 12, 4);
        screen(&mut app, 60, 14);
    }
    assert_eq!(app.detail.tree.get_offset(), 0);
    let (x, y) = locate(&screen(&mut app, 60, 14), "Tab 信息");
    mouse(&mut app, CLICK, x, y);
    assert!(app.detail.info);
    screen(&mut app, 60, 14);
    mouse(&mut app, CLICK, 12, 4);
    assert_eq!(app.detail.catalog.as_ref().unwrap().root.counts(), (1, 10));
    key(&mut app, Esc);
    assert!(!app.detail.info && app.page == Page::Detail);
    screen(&mut app, 30, 10);
    mouse(&mut app, CLICK, 12, 0);
    assert!(app.page == Page::Detail);
}

#[test]
fn fold_controls_keep_checks_and_restore_a_visible_cursor() {
    let mut app = app();
    app.detail = detail();
    app.page = Page::Detail;
    let screen_text = screen(&mut app, 108, 25);
    assert!(!screen_text.contains("d 下载"));
    click(&mut app, "中文典藏卡 1");
    assert!(screen(&mut app, 108, 25).contains("d 下载"));
    click(&mut app, "z 全部折叠");
    assert_eq!(app.detail.tree.selected(), &[0]);
    let folded = screen(&mut app, 108, 25);
    assert!(folded.contains("已选 1/6"));
    assert!(folded.contains("组内已选 1/3"));
    assert!(!folded.contains("中文典藏卡"));
    click(&mut app, "z 全部展开");
    let expanded = screen(&mut app, 108, 25);
    assert!(expanded.contains("[✓] 中文典藏卡 1"));
    assert_eq!(expanded.matches("中文典藏卡").count(), 6);
    key(&mut app, Char('z'));
    assert!(app.detail.tree.opened().is_empty());
}

#[test]
fn narrow_popup_keeps_all_file_kinds_and_disables_empty_confirmation() {
    let mut app = app();
    app.modal = Some(Modal::Download {
        counts: [1, 2, 3, 4, 5],
        enabled: [false; 5],
        cursor: 0,
    });
    let text = screen(&mut app, 44, 14);
    assert!(!text.contains("Enter 确认下载"));
    assert!(!text.contains("Tab 切换类型"));
    assert!(text.contains("请至少选择一种文件"));
    for (index, name) in ["原图", "视频", "动画及其他文件", "水印图", "水印视频"]
        .iter()
        .enumerate()
    {
        let text = screen(&mut app, 44, 14);
        let (x, y) = locate(&text, &format!("[ ]  {name}"));
        mouse(&mut app, CLICK, x + 4, y);
        assert!(
            matches!(&app.modal,Some(Modal::Download{enabled,cursor,..}) if *cursor==index && enabled[index])
        );
    }
    let text = screen(&mut app, 44, 14);
    assert!(text.contains("共 15 个文件"));
    assert!(text.contains("Enter 确认下载"));
    let (x, y) = locate(&text, "Esc 取消");
    mouse(&mut app, CLICK, x, y);
    assert!(app.modal.is_none());
}

#[test]
fn settings_adjustment_and_inline_text_do_not_steal_each_others_keys() {
    let mut app = app();
    click(&mut app, "4  设置");
    assert!(!screen(&mut app, 108, 25).contains("s 保存"));
    click(&mut app, "+");
    assert_eq!(
        app.preferences.draft.concurrent_files,
        app.settings.concurrent_files + 1
    );
    assert!(screen(&mut app, 108, 25).contains("s 保存"));
    for _ in 0..40 {
        key(&mut app, Right);
    }
    assert_eq!(app.preferences.draft.concurrent_files, 32);
    click(&mut app, "−");
    assert_eq!(app.preferences.draft.concurrent_files, 31);
    click(&mut app, "重试次数");
    key(&mut app, Char('0'));
    key(&mut app, Left);
    assert_eq!(app.preferences.draft.retries, app.settings.retries);
    key(&mut app, Enter);
    key(&mut app, Left);
    assert_eq!(app.preferences.draft.retries, 0);
    key(&mut app, Down);
    key(&mut app, Right);
    assert!(app.preferences.draft.overwrite);
    key(&mut app, Esc);
    assert_eq!(app.preferences.draft, app.settings);
}

#[test]
fn task_rows_and_preferences_are_clickable() {
    let mut app = app();
    app.queue.enqueue(
        (0..20)
            .map(|i| {
                (
                    DownloadRequest::new("https://example.org/file", format!("文件{i}.png")),
                    None,
                )
            })
            .collect(),
    );
    app.table.select(Some(0));
    click(&mut app, "3  下载管理");
    screen(&mut app, 108, 25);
    mouse(&mut app, ScrollDown, 9, 6);
    click(&mut app, "文件6.png");
    assert_eq!(app.table.selected(), Some(6));
    click(&mut app, "4  设置");
    click(&mut app, "并发文件");
    key(&mut app, Char('7'));
    click(&mut app, "Enter 确认修改");
    assert_eq!(app.preferences.draft.concurrent_files, 7);
    click(&mut app, "已有文件");
    assert!(app.preferences.draft.overwrite);
    click(&mut app, "?");
    assert!(matches!(app.modal, Some(Modal::Help)));
    click(&mut app, "Esc 关闭");
    click(&mut app, "Esc 放弃修改");
    assert_eq!(app.preferences.draft, app.settings);
}
