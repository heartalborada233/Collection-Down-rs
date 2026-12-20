use super::{Node, Package};
use crate::bili::data::ActDetailResponse;
use serde_json::Value;

impl Node {
    /// 保持卡池和典藏卡的选择范围不变，活动素材单独勾选。
    pub(super) fn activity(detail: &ActDetailResponse) -> Self {
        let package = Package::new("杂项", &detail.title);
        let mut media = Self::new("活动素材", 0);
        for (name, url) in [
            ("活动竖图", &detail.act_y_img),
            ("活动方图", &detail.act_square_img),
            ("横卡高光", &detail.horizontal_card_light_url),
            ("横卡阴影", &detail.horizontal_card_shadow_url),
            ("竖卡高光", &detail.vertical_card_light_url),
            ("竖卡阴影", &detail.vertical_card_shadow_url),
        ] {
            if let Some(url) = url {
                media.image_or_animation(&package, name, url);
            }
        }
        for (field, name) in [
            ("animation_entry_url", "入场动画"),
            ("animation_draw_url", "抽卡动画"),
        ] {
            match &detail.animation_info[field] {
                Value::String(url) => media.image_or_animation(&package, name, url),
                Value::Object(animations) => {
                    for (variant, value) in animations {
                        if let Some(url) = value.as_str() {
                            media.image_or_animation(&package, &format!("{name}_{variant}"), url);
                        }
                    }
                }
                _ => {}
            }
        }
        for pool in &detail.lottery_list {
            let package = Package::new("杂项", &pool.name);
            let mut covers = Self::new(format!("卡池封面 · {}", pool.name), pool.id);
            for (name, url) in [
                ("卡池封面", &pool.lottery_image),
                ("卡池方图", &pool.lottery_square_img),
            ] {
                if let Some(url) = url {
                    covers.file(name, url, package.stem(name));
                }
            }
            media.push(covers);
        }
        media
    }

    fn image_or_animation(&mut self, package: &Package, name: &str, url: &str) {
        let mut item = Self::new(name, 0);
        item.file(name, url, package.stem(name));
        self.push(item);
    }
}
