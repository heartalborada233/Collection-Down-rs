use super::{Asset, DownloadFormat, Kind, Node, Package, VideoSource};
use crate::bili::data::*;
use serde::{Deserialize, de::DeserializeOwned};
use serde_json::Value;

fn standalone<T: DeserializeOwned>(
    id: u64,
    name: String,
    properties: serde_json::Value,
) -> serde_json::Result<Option<Vec<ComponentItem<T>>>> {
    Ok(Some(vec![ComponentItem {
        id,
        name,
        properties: serde_json::from_value(properties)?,
    }]))
}

fn emoji(node: &mut Node, p: EmojiProps, package: &Package) {
    let mut add = |label, url: &str, dir| {
        node.file(label, url, package.in_folder(dir, &node.name));
    };
    add("静态", &p.image, "png");
    if let Some(url) = p.image_gif {
        add("动图", &url, "gif");
    }
    if let Some(url) = p.image_webp {
        add("WebP", &url, "webp");
    }
}

fn skin_videos(node: &mut Node, package: &Package, primary: &str, videos: &[String]) {
    // 同一路径的不同 CDN 或签名属于同一段视频。不同路径仍各自保存。
    for (index, raw) in std::iter::once(primary)
        .chain(videos.iter().map(String::as_str))
        .enumerate()
    {
        let Some(url) = Asset::url(raw) else { continue };
        if let Some(file) = node
            .files
            .iter_mut()
            .find(|f| f.kind == Kind::Video && f.url.path() == url.path())
        {
            file.add_mirror(url);
            continue;
        }
        let suffix = if index == 0 {
            String::new()
        } else {
            format!("_{index}")
        };
        let stem = package.stem(&format!("head_myself_mp4_bg{suffix}"));
        if let Some(mut file) =
            Asset::parse(&format!("个人页视频{suffix}"), raw, Some(Kind::Video), stem)
        {
            if node.id != 0 {
                file.source = Some(VideoSource::Skin {
                    item_id: node.id,
                    path: url.path().into(),
                });
            }
            node.files.push(file);
        }
    }
}

fn standalone_skin(
    id: u64,
    name: String,
    properties: Value,
    nested: Option<Vec<EmojiPackage>>,
) -> serde_json::Result<ComponentItem<SkinProps>> {
    let mut skin = serde_json::from_value::<Option<SkinProps>>(properties)?.unwrap_or_default();
    // 独立主题的主字段可能是 upos: 内部路径，嵌套部件提供可下载的签名地址。
    if let Some(component) = nested.into_iter().flatten().find(|x| x.id == id)
        && let Ok(cdn) = serde_json::from_value::<SkinProps>(component.properties)
    {
        if Asset::url(&skin.head_myself_mp4_bg).is_none() {
            skin.head_myself_mp4_bg = cdn.head_myself_mp4_bg;
        } else if !cdn.head_myself_mp4_bg.is_empty() {
            skin.head_myself_mp4_bg_list.push(cdn.head_myself_mp4_bg);
        }
        skin.head_myself_mp4_bg_list
            .extend(cdn.head_myself_mp4_bg_list);
    }
    Ok(ComponentItem {
        id,
        name,
        properties: skin,
    })
}

fn skin(node: &mut Node, p: SkinProps) {
    let package = Package::new("主题", &node.name);
    let mut add = |label: &str, key: &str, url: &str| {
        node.file(label, url, package.stem(key));
    };
    add("封面", "image_cover", &p.image_cover);
    add("预览", "image_preview", &p.image_preview);
    add("顶部背景", "head_bg", &p.head_bg);
    add("底部背景", "tail_bg", &p.tail_bg);
    add("底部动画", "tail_icon_ani", &p.tail_icon_ani);
    add(
        "个人页方形背景",
        "head_myself_squared_bg",
        &p.head_myself_squared_bg,
    );
    if let Some(bg) = p.head_myself_bg {
        add("个人页背景", "head_myself_bg", &bg);
    }
    for (key, value) in p.extra {
        if (key.starts_with("tail_icon_")
            || matches!(key.as_str(), "head_tab_bg" | "side_bg" | "side_bg_bottom"))
            && let Some(url) = value.as_str()
        {
            add(&key, &key, url);
        }
    }
    add("主题包", "package_url", &p.package_url);
    skin_videos(
        node,
        &package,
        &p.head_myself_mp4_bg,
        &p.head_myself_mp4_bg_list,
    );
}

fn play_icon(node: &mut Node, p: PlayIconProps) {
    let package = Package::new("主题", &node.name);
    let stem = package.in_folder("playicon", "playicon");
    let (preview, square) = match p {
        PlayIconProps::Lottie(icon) => {
            for (label, url) in [("播放", icon.icon), ("拖动", icon.drag_icon)] {
                if let Some(mut file) = Asset::parse(label, &url, Some(Kind::Other), stem.clone()) {
                    file.format = DownloadFormat::LottieJson;
                    node.files.push(file);
                }
            }
            (icon.static_icon_image, icon.squared_image)
        }
        PlayIconProps::LegacyPng(icon) => {
            node.file("左拖", &icon.drag_left_png, stem.clone());
            node.file("右拖", &icon.drag_right_png, stem.clone());
            node.file("播放", &icon.middle_png, stem.clone());
            (icon.static_icon_image, icon.squared_image)
        }
    };
    node.file("预览", &preview, package.preview("playicon"));
    node.file("方形", &square, stem);
}

impl Node {
    pub(super) fn pendant(&mut self, p: PendantProps, package: &Package, prefix: &str) {
        // 头像挂件的动态 WebP 与平铺序列帧是不同素材，部分奖励图和挂件原图相同。
        for (label, url, suffix) in [
            ("挂件", Some(p.image), ""),
            ("动态挂件", p.image_enhance, "_animated"),
            ("挂件序列帧", p.animated, "_animated"),
            ("头像预览", p.image_avatar, "_preview"),
            ("装扮头像", p.garb_avatar, "_avatar"),
        ] {
            if let Some(url) = url
                && let Some(file) = Asset::parse(
                    label,
                    &url,
                    None,
                    package.stem(&format!("{prefix}{suffix}")),
                )
                && !self.files.iter().any(|f| f.url == file.url)
            {
                self.files.push(file);
            }
        }
    }

    fn suit_card(&mut self, p: SuitCardProps, prefix: &str) {
        let package = Package::new("杂项", &self.name);
        self.file("原图", &p.image, package.stem(prefix));
        if let Some(url) = p.image_preview_small {
            self.file("预览", &url, package.stem(&format!("{prefix}_preview")));
        }
    }

    fn suit_images(&mut self, properties: &Value) {
        let package = Package::new("主题", &self.name);
        let mut images = Self::new("套装图片", 0);
        for (key, label) in [
            ("image_cover", "套装封面"),
            ("image_cover_long", "长版封面"),
            ("image_desc", "装扮详情"),
            ("fan_share_image", "粉丝分享图"),
        ] {
            if let Some(url) = properties[key].as_str() {
                let mut image = Self::new(label, 0);
                image.file(label, url, package.stem(key));
                images.push(image);
            }
        }
        self.push(images);
    }

    fn emoji_group(
        &mut self,
        label: &str,
        name: &str,
        properties: &Value,
        items: Vec<ComponentItem<EmojiProps>>,
    ) -> serde_json::Result<()> {
        let package = Package::new("表情包", name);
        let mut group = Self::new(label, 0);
        if items.is_empty() && !properties["item_emoji_list"].is_null() {
            #[derive(Deserialize)]
            struct EmbeddedEmoji {
                name: String,
                #[serde(flatten)]
                properties: EmojiProps,
            }
            let rows: Vec<EmbeddedEmoji> = match &properties["item_emoji_list"] {
                Value::String(s) if !s.trim().is_empty() => serde_json::from_str(s)?,
                list @ Value::Array(_) => serde_json::from_value(list.clone())?,
                _ => vec![],
            };
            for item in rows {
                let mut node = Self::new(item.name, 0);
                emoji(&mut node, item.properties, &package);
                group.push(node);
            }
        } else {
            for item in items {
                let mut node = Self::new(item.name, item.id);
                emoji(&mut node, item.properties, &package);
                group.push(node);
            }
        }
        if let Some(url) = properties["image"].as_str() {
            let mut cover = Self::new("表情包封面", 0);
            cover.file("封面", url, package.stem("image_cover"));
            group.push(cover);
        }
        self.push(group);
        Ok(())
    }

    fn group<T>(
        &mut self,
        label: &str,
        items: Option<Vec<ComponentItem<T>>>,
        fill: impl Fn(&mut Node, T),
    ) {
        let mut group = Self::new(label, 0);
        for item in items.unwrap_or_default() {
            let mut node = Self::new(item.name, item.id);
            fill(&mut node, item.properties);
            group.push(node);
        }
        self.push(group);
    }

    pub(super) fn suit(id: u64, data: SuitComponentResponse) -> serde_json::Result<Self> {
        let SuitComponentResponse {
            name,
            part_id,
            properties,
            mut items,
        } = data;
        let mut root = Self::new(&name, id);
        let mut suit_images = None;
        // 单独的主题部件放在 properties 中，整套装扮则放在 suit_items 中。
        match part_id {
            1 => items.pendant = standalone(id, name, properties)?,
            3 => items.thumbup = standalone(id, name, properties)?,
            4 => items.emoji = standalone(id, name, properties)?,
            5 | 7 => {
                root.emoji_group(
                    "表情包",
                    &name,
                    &properties,
                    items.emoji.take().unwrap_or_default(),
                )?;
            }
            6 => suit_images = Some(properties),
            9 => {
                items.skin = Some(vec![standalone_skin(
                    id,
                    name,
                    properties,
                    items.emoji_package.take(),
                )?])
            }
            10 => items.loading = standalone(id, name, properties)?,
            11 => items.play_icon = standalone(id, name, properties)?,
            _ if properties.get("image1_portrait").is_some()
                || properties.get("image1_landscape").is_some() =>
            {
                items.space_bg = standalone(id, name, properties)?;
            }
            _ if properties.get("image").is_some() => {
                items.card = standalone(id, name, properties)?;
            }
            _ => {}
        }
        let stickers = Package::new("表情包", &root.name);
        root.group("表情包", items.emoji, |node, p| {
            emoji(node, p, &stickers)
        });
        if matches!(part_id, 0 | 6) {
            for package in items.emoji_package.unwrap_or_default() {
                root.emoji_group(
                    &format!("表情包 · {}", package.name),
                    &package.name,
                    &package.properties,
                    package.items,
                )?;
            }
        }
        root.group("动态卡片", items.card, |node, p| {
            node.suit_card(p, "card");
        });
        root.group("卡片背景", items.card_bg, |node, p| {
            node.suit_card(p, "card_bg");
        });
        root.group("头像挂件", items.pendant, |node, p| {
            let package = Package::new("杂项", &node.name);
            node.pendant(p, &package, "pendant");
        });
        root.group("加载动画", items.loading, |node, p| {
            let package = Package::new("主题", &node.name);
            let stem = package.in_folder("loading", "loading");
            node.file("预览", &p.preview, package.preview("loading"));
            node.file("序列帧", &p.frame, stem.clone());
            node.file("动画", &p.animated, stem);
        });
        root.group("播放图标", items.play_icon, play_icon);
        root.group("主题皮肤", items.skin, skin);
        root.group("空间背景", items.space_bg, |node, p| {
            let package = Package::new("主题", &node.name);
            for (n, (landscape, portrait)) in p.images {
                if let Some(url) = landscape {
                    node.file(
                        &format!("横屏_{n}"),
                        &url,
                        package.stem(&format!("background_landscape_{n}")),
                    );
                }
                if let Some(url) = portrait {
                    node.file(
                        &format!("竖屏_{n}"),
                        &url,
                        package.stem(&format!("background_portrait_{n}")),
                    );
                }
            }
            if let Some(url) = p.fan_no_image {
                node.file("粉丝编号", &url, package.stem("fan_no_image"));
            }
            if let Some(url) = p.unlock_image_landscape {
                node.file("横屏解锁背景", &url, package.stem("unlock_image_landscape"));
            }
            if let Some(url) = p.unlock_image_portrait {
                node.file("解锁背景", &url, package.stem("unlock_image_portrait"));
            }
        });
        root.group("点赞动画", items.thumbup, |node, p| {
            let package = Package::new("主题", &node.name);
            let stem = package.in_folder("thumbup", "thumbup");
            // image_ani 经常是 .bin，裁切版也可能与原版共用一个地址。
            for (label, url) in [("动画", p.animation), ("裁切动画", p.animation_cut)] {
                if let Some(mut file) = Asset::parse(label, &url, None, stem.clone())
                    && !node.files.iter().any(|f| f.url == file.url)
                {
                    if file.ext().eq_ignore_ascii_case("bin") {
                        file.format = DownloadFormat::SvgaToApng;
                    }
                    node.files.push(file);
                }
            }
            node.file("预览", &p.image, package.preview("thumbup"));
        });
        if let Some(properties) = suit_images {
            root.suit_images(&properties);
        }
        Ok(root)
    }
}
