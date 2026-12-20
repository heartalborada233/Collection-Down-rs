use super::output::safe_name;
use super::*;
use crate::bili::data::{AssetBagResponse, SearchResponse};
use serde_json::json;
use std::path::Path;

impl Catalog {
    fn requests(&self, base: &Path, kinds: &[bool; 5]) -> Vec<crate::downloader::DownloadRequest> {
        self.downloads(base, kinds)
            .into_iter()
            .map(|(request, _)| request)
            .collect()
    }
}

fn catalog(root: Node) -> Catalog {
    Catalog {
        target: Target {
            id: 42,
            kind: SearchItemType::SUIT,
            name: root.name.clone(),
        },
        root,
        warnings: vec![],
    }
}

#[test]
fn search_keeps_supported_items_and_recovers_missing_id() {
    let response: SearchResponse = serde_json::from_value(json!({"list":[
        {"item_id":0,"name":"收藏","properties":{"type":"dlc_act","dlc_act_id":"42"}},
        {"item_id":12,"name":"装扮","properties":{"type":"ip"}},
        {"item_id":22,"properties":null},
        {"item_id":23,"properties":{"type":"other"}},
        {"item_id":0,"properties":{"type":"dlc_act","dlc_act_id":"bad"}}
    ]}))
    .unwrap();
    let ids = response
        .list
        .into_iter()
        .filter_map(|v| v.supported())
        .map(|v| v.id)
        .collect::<Vec<_>>();
    assert_eq!(ids, [42, 12]);
}

#[test]
fn nested_rewards_and_card_mirrors_produce_one_file_per_variant() {
    let bag:AssetBagResponse=serde_json::from_value(json!({
        "item_list":null,"lottery_simple_list":null,
        "collect_list":[
            {"collect_id":123,"redeem_item_type":5,"redeem_item_name":"主题","redeem_item_id":"01&2, 3&bad&0"},
            {"collect_id":124,"redeem_item_type":1,"redeem_item_name":"卡片",
            "card_item":{"card_asset_info":{"card_item":{
                "card_type_id":456,"card_name":"卡片","card_type":2,"card_img":"//host/x.png@300w",
                "video_list":["","https://cdn/a.mp4?sig=x","https://backup/a.mp4"],
                "card_img_download":"https://cdn/w.png","video_list_download":["https://cdn/w.mp4"]
            }}}}
        ]
    })).unwrap();
    assert_eq!(bag.collect_list[0].item_ids, [1, 2, 3]);
    let mut root = Node::new("相册", 1);
    root.push(Node::card(
        "第一弹-限定",
        bag.collect_list[1].card.clone().unwrap(),
        42,
        1,
    ));
    root.set_checked(true);
    assert_eq!(root.file_counts(), [1, 1, 0, 1, 1]);
    assert_eq!(
        root.children[0].files[1].format_label(),
        "MP4 · 1 条备用线路"
    );
    let mut catalog = catalog(root);
    catalog.target.kind = SearchItemType::DLCACT;
    let requests = catalog.requests(Path::new("downloads"), &DEFAULT_KINDS);
    assert_eq!(requests.len(), 2);
    let dir = Path::new("downloads/收藏集-42/收藏集/第一弹-限定");
    assert_eq!(requests[0].destination, dir.join("static/卡片.png"));
    assert_eq!(requests[1].destination, dir.join("video/卡片.mp4"));
    assert_eq!(requests[0].url, "https://host/x.png@300w");
    assert_eq!(requests[1].url, "https://cdn/a.mp4?sig=x");
    assert_eq!(requests[1].mirrors, ["https://backup/a.mp4"]);
    let all = catalog.requests(Path::new("downloads"), &[true; 5]);
    assert_eq!(all.len(), 4);
    assert_eq!(all[2].destination, dir.join("static_watermarked/卡片.png"));
    assert_eq!(all[3].destination, dir.join("video_watermarked/卡片.mp4"));
}

#[test]
fn suit_groups_and_standalone_parts() {
    let data = serde_json::from_value(json!({"part_id":6,"name":"全套","suit_items":{
        "emoji_package":[{"name":"表情","items":[{"item_id":2,"name":"开心","properties":{"image":"//cdn/1.png","image_gif":"//cdn/2.gif"}}]}],
        "loading":[{"name":"加载","properties":{"loading_url":"//cdn/1.webp"}}],
        "thumbup":[{"name":"点赞","properties":{"image_ani":"//cdn/animation.svga"}}],
        "skin":[{"name":"皮肤","properties":{"head_myself_mp4_bg_list":"[\"https://cdn/video.mp4\"]","tail_icon_main":"//cdn/home.png","color":"#ccc"}}],
        "space_bg":[{"name":"背景","properties":{"image2_landscape":"//cdn/x.jpg","image1_portrait":"//cdn/y.png"}}],
        "play_icon":[{"item_id":7,"name":"播放","properties":{"icon":"//cdn/1.json","drag_icon":"//cdn/2.json"}}]
    }})).unwrap();
    let mut node = Node::suit(42, data).unwrap();
    node.set_checked(true);
    assert_eq!(node.counts(), (6, 6));
    assert_eq!(node.file_counts(), [4, 1, 5, 0, 0]);
    let paths: Vec<_> = catalog(node)
        .requests(Path::new("存档"), &DEFAULT_KINDS)
        .into_iter()
        .map(|r| r.destination)
        .collect();
    for path in [
        "表情包/表情/png/开心.png",
        "表情包/表情/gif/开心.gif",
        "主题/加载/loading/loading.webp",
        "主题/点赞/thumbup/thumbup.png",
        "主题/皮肤/tail_icon_main.png",
        "主题/皮肤/head_myself_mp4_bg_1.mp4",
        "主题/背景/background_landscape_2.jpg",
        "主题/背景/background_portrait_1.png",
        "主题/播放/playicon/playicon.json",
        "主题/播放/playicon/playicon_1.json",
    ] {
        assert!(
            paths.contains(&Path::new("存档/主题-42").join(path)),
            "{path}"
        );
    }
}

#[tokio::test]
async fn rewards_use_pool_or_shared_package_and_plain_names() {
    use crate::bili::{
        core::{BiliSimpleClient, LotteryItem},
        data::{LotteryListItem, RedeemItem, RedeemItemType},
    };
    use std::collections::HashSet;

    let client = BiliSimpleClient::new();
    let mut catalog = catalog(Node::new("总标题", 42));
    catalog.target.kind = SearchItemType::DLCACT;
    let mut shared = Node::new("共享奖励", 0);
    let mut seen = HashSet::new();
    for id in [1, 2] {
        let pool = LotteryListItem {
            id,
            name: format!("第{id}弹"),
            ..Default::default()
        };
        let items = LotteryItem {
            card_list: vec![CardItem {
                name: "同名卡片".into(),
                id: 100 + id,
                cover: "//cdn/card.png".into(),
                ..Default::default()
            }],
            collect_list: vec![
                RedeemItem {
                    lottery_id: Some(id),
                    collect_id: 20 + id,
                    item_type: RedeemItemType::Pendant,
                    name: "头像框".into(),
                    image: "//cdn/frame.png".into(),
                    ..Default::default()
                },
                RedeemItem {
                    lottery_id: Some(0),
                    collect_id: 55,
                    item_type: RedeemItemType::CollectorMedal,
                    name: "勋章.LV1".into(),
                    image: "//cdn/medal.png".into(),
                    ..Default::default()
                },
            ],
        };
        catalog
            .add_pool(&client, pool, items, &mut shared, &mut seen)
            .await;
    }
    catalog.root.push(shared);
    catalog.root.set_checked(true);
    let paths: Vec<_> = catalog
        .requests(Path::new("local"), &DEFAULT_KINDS)
        .into_iter()
        .map(|r| r.destination)
        .collect();
    assert_eq!(
        paths,
        [
            "收藏集/第1弹/static/同名卡片.png",
            "杂项/第1弹/头像框.png",
            "收藏集/第2弹/static/同名卡片.png",
            "杂项/第2弹/头像框.png",
            "杂项/勋章.LV1/勋章.LV1.png"
        ]
        .map(|path| Path::new("local/收藏集-42").join(path))
    );
}

#[test]
fn reward_components_keep_their_package_and_file_names_when_flattened() {
    let embedded = serde_json::from_value(json!({"part_id":5,"name":"表情包",
        "properties":{"item_emoji_list":r#"[{"name":"嘿","image_webp":"//cdn/x.webp"}]"#}
    }))
    .unwrap();
    let mut root = Node::new("收藏奖励", 111);
    root.push_component(Node::suit(2, embedded).unwrap());
    let standalone = serde_json::from_value(json!({"part_id":3,"name":"点赞",
        "properties":{"image_ani":"//cdn/thumb.bin?token=s","image_ani_cut":"//cdn/thumb.bin?token=s","image_preview":"//cdn/1.png"}
    }))
    .unwrap();
    root.push_component(Node::suit(3, standalone).unwrap());
    root.set_checked(true);
    let mut catalog = catalog(root);
    catalog.target.kind = SearchItemType::DLCACT;
    assert_eq!(
        catalog.resource_directory(Path::new("downloads"), &catalog.root.children[0]),
        Some(PathBuf::from("downloads/收藏集-42/表情包/表情包/webp"))
    );
    let requests = catalog.requests(Path::new("downloads"), &DEFAULT_KINDS);
    assert_eq!(requests.len(), 3);
    assert_eq!(
        requests[0].destination,
        Path::new("downloads/收藏集-42/表情包/表情包/webp/嘿.webp")
    );
    let folder = Path::new("downloads/收藏集-42/主题/点赞/thumbup");
    assert_eq!(requests[1].destination, folder.join("thumbup.png"));
    assert_eq!(requests[1].format, DownloadFormat::SvgaToApng);
    assert_eq!(requests[2].destination, folder.join("thumbup_preview.png"));
    assert_eq!(requests[2].format, DownloadFormat::Original);
    let animations = catalog.requests(Path::new("downloads"), &[false, false, true, false, false]);
    assert_eq!(animations[1].destination, requests[1].destination);
    let images = catalog.requests(Path::new("downloads"), &[true, false, false, false, false]);
    assert_eq!(images.len(), 1);
    assert_eq!(images[0].destination, requests[2].destination);
}

#[test]
fn preview_names_do_not_depend_on_main_files_or_their_extensions() {
    let data = serde_json::from_value(json!({"name":"装扮","suit_items":{
        "loading":[{"name":"加载","properties":{
            "image_preview_small":"//cdn/preview.PNG?size=small","loading_frame_url":"//cdn/frame.png","loading_url":"//cdn/motion.webp"
        }}],
        "play_icon":[{"name":"播放","properties":{
            "icon":"//cdn/icon.json","drag_icon":"//cdn/drag.json","static_icon_image":"//cdn/icon.jpg"
        }}],
        "skin":[{"name":"皮肤","properties":{"image_preview":"//cdn/skin.png"}}],
        "thumbup":[{"name":"仅预览","properties":{"image_preview":"//cdn/like.jpg"}}]
    }})).unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    let catalog = catalog(root);
    let base = Path::new("downloads");
    let all = catalog.requests(base, &DEFAULT_KINDS);
    let images = catalog.requests(base, &[true, false, false, false, false]);
    for (url, path) in [
        ("preview.PNG?size=small", "加载/loading/loading_preview.png"),
        ("frame.png", "加载/loading/loading.png"),
        ("icon.jpg", "播放/playicon/playicon_preview.jpg"),
        ("skin.png", "皮肤/image_preview.png"),
        ("like.jpg", "仅预览/thumbup/thumbup_preview.jpg"),
    ] {
        for files in [&all, &images] {
            let file = files.iter().find(|r| r.url.ends_with(url)).unwrap();
            assert_eq!(file.destination, base.join("主题-42/主题").join(path));
        }
    }
}

#[test]
fn svga_conversion_is_limited_to_svga_and_known_animation_fields() {
    let data = serde_json::from_value(json!({"part_id":6,"name":"装扮","suit_items":{
        "thumbup":[{"name":"点赞","properties":{"image_ani":"//cdn/a.bin","image_ani_cut":"//cdn/b.bin"}}],
        "skin":[{"name":"皮肤","properties":{"package_url":"//cdn/data.bin","head_bg":"//cdn/effect.SVGA?t=1"}}],
        "loading":[{"name":"加载","properties":{"loading_url":"//cdn/loader.webp"}}]
    }})).unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    let requests = catalog(root).requests(Path::new("local"), &DEFAULT_KINDS);
    assert_eq!(requests.len(), 5);
    let exported = requests
        .iter()
        .filter(|request| request.format == DownloadFormat::SvgaToApng)
        .count();
    assert_eq!(exported, 3);
    for r in &requests {
        if r.url.ends_with("data.bin") || r.url.ends_with("loader.webp") {
            assert_eq!(r.format, DownloadFormat::Original);
        } else {
            assert_eq!(r.destination.extension().unwrap(), "png");
            assert_eq!(r.format, DownloadFormat::SvgaToApng);
        }
    }
}

#[test]
fn partial_playback_and_animation_fields_do_not_hide_the_rest_of_the_suit() {
    let data = serde_json::from_value(json!({
        "name":"测试套装", "part_id":6, "suit_items":{
            "play_icon":[
                {"name":"静态图标","properties":{"middle_png":"//cdn/still.png","icon":"","drag_left_png":null}},
                {"name":"动态图标","properties":{"drag_icon":"//cdn/drag.json","static_icon_image":null}},
                {"name":"缺失图标","properties":{"static_icon_image":"//cdn/preview.png"}},
            ],
            "loading":[{"name":"加载","properties":{"image_preview_small":null,"loading_frame_url":null,"loading_url":"//cdn/load.webp"}}],
            "thumbup":[{"name":"点赞","properties":{"image_ani":null,"image_ani_cut":"//cdn/cut.bin","image_preview":null}}],
            "skin":[{"name":"皮肤","properties":{"head_myself_mp4_bg":null,"head_myself_mp4_bg_list":"[bad","head_bg":"//cdn/bg.jpg"}}]
        }
    })).unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    assert_eq!(root.file_counts(), [3, 0, 3, 0, 0]);
    let assets = catalog(root).requests(Path::new("下载"), &DEFAULT_KINDS);
    for path in [
        "静态图标/playicon/playicon.png",
        "动态图标/playicon/playicon.json",
        "缺失图标/playicon/playicon_preview.png",
        "加载/loading/loading.webp",
        "点赞/thumbup/thumbup.png",
        "皮肤/head_bg.jpg",
    ] {
        assert!(
            assets.iter().any(|file| file.destination.ends_with(path)),
            "{path}"
        );
    }
}

#[test]
fn shared_icon_url_keeps_distinct_playback_roles() {
    let data = serde_json::from_value(json!({"part_id":11,"name":"A-B.C","properties":{
        "drag_left_png":"//cdn/a.PNG","drag_right_png":"//cdn/a.PNG",
        "middle_png":"//cdn/a.PNG","static_icon_image":"//cdn/preview.png?token=x"
    }}))
    .unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    let files = catalog(root).requests(Path::new("downloads"), &DEFAULT_KINDS);
    assert_eq!(files.len(), 4);
    for (file, name) in files.iter().zip([
        "playicon.png",
        "playicon_1.png",
        "playicon_2.png",
        "playicon_preview.png",
    ]) {
        assert_eq!(
            file.destination,
            Path::new("downloads/主题-42/主题/A-B.C/playicon").join(name)
        );
    }
}

#[test]
fn activity_images_and_animation_variants_are_separate_from_pools() {
    let detail = serde_json::from_value(json!({
        "act_title":"活动", "act_y_img":"//cdn/y.png", "act_square_img":"//cdn/box.png",
        "vertical_card_light_url":"//cdn/light.png", "horizontal_card_shadow_url":"file:///no",
        "animation_info": {
            "animation_draw_url":{"10":"//cdn/draw10.mp4", "30":"//cdn/draw30.mp4", "50":null},
            "animation_entry_url":"//cdn/entry.mp4",
            "jump_url":"https://example.com/"
        },
        "lottery_list":[{"lottery_id": 7, "lottery_name":"春日",
            "lottery_image":"//cdn/spring.jpg","lottery_square_img":"//cdn/spring-square.jpg"}]
    }))
    .unwrap();
    let mut root = Node::new("活动", 42);
    root.push(Node::activity(&detail));
    let mut catalog = catalog(root);
    catalog.target.kind = SearchItemType::DLCACT;
    let base = Path::new("下载");
    assert!(catalog.requests(base, &DEFAULT_KINDS).is_empty());
    catalog.root.children[0].set_checked(true);
    assert_eq!(catalog.root.file_counts(), [5, 3, 0, 0, 0]);
    let videos = catalog.requests(base, &[false, true, false, false, false]);
    assert_eq!(videos.len(), 3);
    for name in ["入场动画", "抽卡动画_10", "抽卡动画_30"] {
        let path = base.join(format!("收藏集-42/杂项/活动/{name}.mp4"));
        assert!(videos.iter().any(|r| r.destination == path));
    }
    let images = catalog.requests(base, &[true, false, false, false, false]);
    assert!(
        images
            .iter()
            .any(|r| r.destination.ends_with("杂项/春日/卡池方图.jpg"))
    );
}

#[test]
fn standalone_skin_uses_the_matching_component_and_merges_video_mirrors() {
    let data = serde_json::from_value(json!({
        "part_id":9, "name":"夜空", "properties":{
            "head_bg":"//cdn/bg.jpg", "head_myself_mp4_bg":"upos://bucket/sky.mp4"
        },
        "suit_items":{"emoji_package":[
            {"item_id": 43, "name":"不相关", "properties":{"head_myself_mp4_bg":"//cdn/wrong.mp4"}},
            {"item_id": 42, "name":"夜空", "properties":{
                "head_myself_mp4_bg":"//cdn/sky.mp4?deadline=100",
                "head_myself_mp4_bg_list":["//cdn/sky.mp4?deadline=100","//backup/sky.mp4","//cdn/night.mp4",null,""]
            }}
        ]}
    })).unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    assert_eq!(root.file_counts(), [1, 2, 0, 0, 0]);
    let files = catalog(root).downloads(Path::new("下载"), &[false, true, false, false, false]);
    assert_eq!(files[0].0.mirrors, ["https://backup/sky.mp4"]);
    assert_eq!(files[0].0.url, "https://cdn/sky.mp4?deadline=100");
    assert!(
        files[0]
            .0
            .destination
            .ends_with("主题/夜空/head_myself_mp4_bg.mp4")
    );
    assert_eq!(
        files[0].1,
        Some(VideoSource::Skin {
            item_id: 42,
            path: "/sky.mp4".into()
        })
    );
    assert_eq!(files[1].0.url, "https://cdn/night.mp4");
    assert!(files[1].0.mirrors.is_empty());
}

#[test]
fn pendant_reward_uses_only_the_matching_parts_and_retains_the_existing_image() {
    let p = json!({"image":"//cdn/pendant.png","image_enhance":"//cdn/pendant.webp",
        "image_enhance_frame":"//cdn/frame.png","garb_avatar":"//cdn/avatar.png","image_avatar":"//cdn/small.png"});
    let data = serde_json::from_value(json!({
        "part_id":6, "name":"套装", "suit_items":{"pendant":[
            {"item_id": 44, "name":"别的挂件", "properties":{"image":"//cdn/wrong.png"}},
            {"item_id": 42, "name":"挂件", "properties":p}
        ]}
    }))
    .unwrap();
    let mut reward = Node::new("星星", 1);
    let package = Package::new("杂项", "卡池");
    reward.file("奖励图", "//cdn/pendant.png", package.stem("星星"));
    reward.reward_pendant(42, data, &package).unwrap();
    reward.set_checked(true);
    assert_eq!(reward.file_counts(), [4, 0, 1, 0, 0]);
    let standalone = serde_json::from_value(json!({"part_id":1,"name":"挂件","properties":p,
        "suit_items":{"emoji_package":[{"item_id":42,"name":"挂件","properties":p}]}
    }))
    .unwrap();
    let mut part = Node::suit(42, standalone).unwrap();
    part.set_checked(true);
    assert_eq!(part.file_counts(), reward.file_counts());
    let mut catalog = catalog(reward);
    catalog.target.kind = SearchItemType::DLCACT;
    let files = catalog.requests(Path::new("下载"), &DEFAULT_KINDS);
    for (request, name) in files.iter().zip([
        "星星.png",
        "星星_animated.webp",
        "星星_animated.png",
        "星星_preview.png",
        "星星_avatar.png",
    ]) {
        assert!(
            request
                .destination
                .ends_with(Path::new("杂项/卡池").join(name))
        );
    }
    assert!(files.iter().all(|r| !r.url.contains("wrong")));
}

#[test]
fn standalone_stickers_and_package_covers_have_distinct_paths() {
    let data = serde_json::from_value(json!({
        "part_id":4,"name":"微笑","properties":{"image":"//cdn/smile.png","image_gif":"//cdn/smile.gif","image_webp":"//cdn/smile.webp"}
    })).unwrap();
    let mut single = Node::suit(42, data).unwrap();
    single.set_checked(true);
    assert_eq!(single.file_counts(), [1, 0, 2, 0, 0]);
    let pack = serde_json::from_value(json!({"part_id":7,"name":"表情", "properties":{
        "image":"//cdn/cover.png","item_emoji_list":[{"name":"微笑","image":"//cdn/smile.png"}]
    }}))
    .unwrap();
    let mut root = Node::suit(42, pack).unwrap();
    root.set_checked(true);
    let files = catalog(root).requests(Path::new("下载"), &DEFAULT_KINDS);
    assert_eq!(files.len(), 2);
    assert!(files[0].destination.ends_with("表情包/表情/png/微笑.png"));
    assert!(
        files[1]
            .destination
            .ends_with("表情包/表情/image_cover.png")
    );
}

#[test]
fn suit_extras_avoid_unrelated_links_and_keep_background_indices() {
    let data = serde_json::from_value(json!({
        "part_id":6,"name":"装扮","properties":{"image_cover":"//cdn/cover.jpg",
            "image_cover_long":"//cdn/long.jpg","image_desc":"//cdn/desc.jpg",
            "fan_share_image":"//cdn/share.jpg","fan_recommend_jump_value":"https://example.org/ad.png"},
        "suit_items":{
            "card_bg":[{"name":"背景","properties":{"image":"//cdn/img.png","image_preview_small":"//cdn/preview.png"}}],
            "play_icon":[{"name":"播放","properties":{"icon":"//cdn/icon.bin","drag_icon":"//cdn/drag"}}],
            "space_bg":[{"name":"空间","properties":{"image3_landscape":"//cdn/three.png","image7_portrait":"//cdn/seven.png"}}]
        }
    })).unwrap();
    let mut root = Node::suit(42, data).unwrap();
    root.set_checked(true);
    let files = catalog(root).requests(Path::new("下载"), &DEFAULT_KINDS);
    assert_eq!(files.len(), 10);
    assert!(!files.iter().any(|f| f.url.contains("example.org")));
    for path in [
        "杂项/背景/card_bg_preview.png",
        "主题/装扮/image_desc.jpg",
        "主题/装扮/fan_share_image.jpg",
        "主题/空间/background_landscape_3.png",
        "主题/空间/background_portrait_7.png",
    ] {
        assert!(
            files.iter().any(|r| r.destination.ends_with(path)),
            "{path}"
        );
    }
    let icons: Vec<_> = files
        .iter()
        .filter(|r| r.format == DownloadFormat::LottieJson)
        .collect();
    assert_eq!(icons.len(), 2);
    assert!(icons[0].destination.ends_with("playicon/playicon.json"));
    assert!(icons[1].destination.ends_with("playicon/playicon_1.json"));
}

#[test]
fn duplicate_cards_reserve_original_names_in_each_directory() {
    let mut root = Node::new("第一弹", 5);
    for (id, name) in ["花", "花", "花_1", "花"].into_iter().enumerate() {
        root.push(Node::card(
            "第一弹",
            CardItem {
                name: name.into(),
                id: id as u64 + 1,
                cover: format!("//cdn/{id}.PNG"),
                video: (id == 1).then(|| vec!["//cdn/1.mp4".into()]),
                ..CardItem::default()
            },
            42,
            5,
        ));
    }
    root.set_checked(true);
    let mut catalog = catalog(root);
    catalog.target.kind = SearchItemType::DLCACT;
    let base = Path::new("downloads");
    let dir = base.join("收藏集-42/收藏集/第一弹");
    let all = catalog.requests(base, &DEFAULT_KINDS);
    assert_eq!(
        all.iter()
            .map(|r| r.destination.as_path())
            .collect::<Vec<_>>(),
        [
            "static/花.png",
            "static/花_2.png",
            "video/花.mp4",
            "static/花_1.png",
            "static/花_3.png"
        ]
        .map(|path| dir.join(path))
    );
    catalog.root.set_checked(false);
    catalog.root.children[1].set_checked(true);
    let selected = catalog.requests(base, &[true, false, false, false, false]);
    assert_eq!(selected.len(), 1);
    assert_eq!(selected[0].destination, all[1].destination);
}

#[test]
fn file_names_are_safe_and_independent_of_selection() {
    assert_eq!(safe_name("CON.png"), "_CON.png");
    assert_eq!(safe_name(".."), "_");
    assert_eq!(safe_name("nul "), "_nul");
    assert_eq!(safe_name("LPT1"), "_LPT1");
    assert_eq!(safe_name("  "), "unknown");
    assert_eq!(safe_name("C:\\A/../B."), "C__A_.._B");
    assert!(safe_name(&"🎨".repeat(100)).len() <= 180);
    let mut root = Node::new("../主题", 42);
    let package = Package::new("杂项", "../主题");
    for name in ["A:B", "a?b"] {
        let mut child = Node::new(name, 0);
        child.file("封面", "file:///secret", package.stem(name));
        child.file("封面", "//cdn/x.png", package.stem(name));
        root.push(child);
    }
    root.set_checked(true);
    let mut c = catalog(root);
    let base = Path::new("local");
    let both = c.requests(base, &DEFAULT_KINDS);
    assert_eq!(both.len(), 2);
    assert_eq!(
        both[1].destination,
        base.join("主题-42/杂项/.._主题/a_b_1.png")
    );
    c.root.children[0].set_checked(false);
    let one = c.requests(base, &DEFAULT_KINDS);
    assert_eq!(one[0].destination, both[1].destination);
}
