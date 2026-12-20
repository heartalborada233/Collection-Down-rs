use super::*;
use crate::bili::{archive::Archive, data::SearchItem};
use ratatui::crossterm::event::{MouseButton, MouseEvent, MouseEventKind};
use std::sync::Arc;

fn index(count: usize) -> Arc<Archive> {
    let mut data = String::from("act_id,act_title,status\n");
    for id in 1..=count {
        data.push_str(&format!("{id},收藏集样本{id},true\n"));
    }
    Arc::new(Archive::parse(data.as_bytes()).unwrap())
}

fn click(app: &mut App, label: &str) {
    let (column, row) = mouse::locate(&screen(app, 44, 14), label);
    app.handle(Event::Mouse(MouseEvent {
        kind: MouseEventKind::Down(MouseButton::Left),
        column,
        row,
        modifiers: KeyModifiers::NONE,
    }));
}

#[tokio::test]
async fn csv_load_is_lazy_cancelable_and_does_not_steal_input() {
    let mut app = app();
    key(&mut app, Tab);
    key(&mut app, Tab);
    assert!(app.loading().is_none());
    key(&mut app, Tab);
    assert!(matches!(app.loading(), Some(Query::Csv)));
    app.handle(Event::Paste("收藏集".into()));
    assert_eq!(app.search.input.text(), "收藏集");
    key(&mut app, Esc);
    assert!(app.loading().is_none());
    key(&mut app, Enter);
    assert!(matches!(app.loading(), Some(Query::Csv)));
    key(&mut app, Tab);
    assert!(!app.search.is_csv() && app.loading().is_none());
    assert!(app.search.editing);
    assert!(!screen(&mut app, 44, 14).contains("正在加载收藏集 CSV"));
}

#[tokio::test]
async fn csv_filters_locally_opens_collections_and_keeps_online_results() {
    let mut app = app();
    app.search.keyword = "关键词测试".into();
    app.search.page = 2;
    app.search.items = vec![SearchItem {
        name: "在线结果".into(),
        ..Default::default()
    }];
    app.search.list.select(Some(0));
    app.search.csv.replace(index(100), "");
    key(&mut app, BackTab);
    assert!(app.search.is_csv() && app.loading().is_none());
    assert!(!screen(&mut app, 108, 25).contains("在线结果"));
    app.handle(Event::Paste("不存在".into()));
    assert!(screen(&mut app, 44, 14).contains("没有匹配的收藏集"));
    key(&mut app, Enter);
    assert!(app.loading().is_none() && app.search.editing);
    app.handle(Event::Key(KeyEvent::new(Char('u'), KeyModifiers::CONTROL)));
    app.handle(Event::Paste("#42".into()));
    assert_eq!(app.search.result_count(), 1);
    assert!(screen(&mut app, 44, 14).contains("收藏集样本42"));
    key(&mut app, Enter);
    assert!(
        matches!(app.loading(), Some(Query::Open(t)) if t.id == 42 && t.kind == SearchItemType::DLCACT)
    );
    key(&mut app, Esc);
    assert_eq!(app.search.csv.selected().unwrap().id, 42);
    key(&mut app, Right);
    assert!(app.loading().is_none());
    key(&mut app, Tab);
    assert_eq!(app.search.page, 2);
    assert!(screen(&mut app, 108, 25).contains("在线结果"));
}

#[tokio::test]
async fn csv_refresh_and_mouse_use_the_same_scrolled_view_in_a_small_window() {
    let mut app = app();
    app.search.csv.replace(index(2000), "");
    click(&mut app, "CSV 查询");
    assert!(app.loading().is_none());
    key(&mut app, Down);
    key(&mut app, End);
    let bottom = screen(&mut app, 44, 14);
    assert!(bottom.contains("收藏集样本2000"));
    assert!(app.search.csv.list.offset() > 0);
    click(&mut app, "F5 刷新");
    assert!(matches!(app.loading(), Some(Query::Csv)));
    assert!(screen(&mut app, 44, 14).contains("收藏集样本2000"));
    key(&mut app, Esc);
    assert!(app.loading().is_none());
    click(&mut app, "收藏集样本1999");
    assert!(matches!(app.loading(), Some(Query::Open(t)) if t.id == 1999));
}

#[test]
fn csv_refresh_tracks_the_selected_id_after_reordering() {
    let mut app = app();
    app.search.csv.replace(index(12), "");
    key(&mut app, BackTab);
    key(&mut app, Down);
    key(&mut app, Down);
    assert_eq!(app.search.csv.selected().unwrap().id, 2);
    let updated = Archive::parse(b"act_id,act_title,status\n2,new,true\n1,first,true\n").unwrap();
    app.search.csv.replace(Arc::new(updated), "");
    assert_eq!(app.search.csv.list.selected(), Some(0));
    assert_eq!(app.search.csv.selected().unwrap().name, "new");
}
