use std::collections::BTreeMap;

use super::errors::BiliError;
use serde::{Deserialize, Deserializer, de};
use serde_json::Value;
/// B 站主站风格接口的统一响应包装，`code` 为 0 表示成功。
#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, bound(deserialize = "T: Deserialize<'de> + Default"))]
pub struct MainApiDataRoot<T> {
    /// 接口返回的状态码，0 表示成功。
    pub code: i32,
    #[serde(deserialize_with = "null_or_default")]
    pub message: String,
    /// 业务数据；接口返回 `null` 时使用 `T::default()`。
    #[serde(deserialize_with = "null_or_default")]
    pub data: T,
}

impl<T> MainApiDataRoot<T> {
    /// 检查响应状态码是否表示成功。
    ///
    /// # 错误
    ///
    /// 当 `code` 非 0 时返回 `BiliError::Api`，携带原始状态码与提示信息。
    pub fn check_valid(&self) -> Result<(), BiliError> {
        if self.code != 0 {
            Err(BiliError::Api {
                code: self.code,
                message: self.message.clone(),
            })
        } else {
            Ok(())
        }
    }
}

fn null_or_default<'de, D, T>(deserializer: D) -> std::result::Result<T, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de> + Default,
{
    Ok(Option::<T>::deserialize(deserializer)?.unwrap_or_default())
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct SearchResponse {
    #[serde(default, deserialize_with = "null_or_default")]
    pub list: Vec<SearchItem>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct SearchItem {
    #[serde(rename = "item_id")]
    pub id: u64,
    #[serde(rename = "part_id")]
    pub part_type: u16,
    pub name: String,
    #[serde(deserialize_with = "null_or_default")]
    pub properties: SearchItemProps,
}

impl SearchItem {
    pub fn supported(mut self) -> Option<Self> {
        if self.id == 0 && matches!(self.properties.item_type, SearchItemType::DLCACT) {
            self.id = self.properties.dlc_act_id.parse().ok()?;
        }
        (self.id > 0 && !matches!(self.properties.item_type, SearchItemType::NONE)).then_some(self)
    }
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct SearchItemProps {
    #[serde(rename = "image_cover", deserialize_with = "null_or_default")]
    pub cover: String,
    #[serde(deserialize_with = "null_or_default")]
    pub dlc_act_id: String,
    #[serde(rename = "type")]
    pub item_type: SearchItemType,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchItemType {
    SUIT,
    DLCACT,
    #[default]
    NONE,
}

impl<'de> Deserialize<'de> for SearchItemType {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let s = null_or_default::<_, String>(deserializer)?;
        Ok(match s.as_str() {
            "dlc_act" => SearchItemType::DLCACT,
            "ip" => SearchItemType::SUIT,
            _ => SearchItemType::NONE,
        })
    }
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct ActDetailResponse {
    #[serde(rename = "act_title")]
    pub title: String,
    #[serde(default, deserialize_with = "null_or_default")]
    pub lottery_list: Vec<LotteryListItem>,
    pub act_y_img: Option<String>,
    pub act_square_img: Option<String>,
    pub horizontal_card_light_url: Option<String>,
    pub horizontal_card_shadow_url: Option<String>,
    pub vertical_card_light_url: Option<String>,
    pub vertical_card_shadow_url: Option<String>,
    #[serde(default)]
    pub animation_info: Value,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct AssetBagResponse {
    #[serde(
        rename = "lottery_simple_list",
        default,
        deserialize_with = "null_or_default"
    )]
    pub lottery_list: Vec<LotteryListItem>,
    #[serde(default, deserialize_with = "null_or_default")]
    pub collect_list: Vec<RedeemItem>,
    #[serde(rename = "item_list", default, deserialize_with = "de_card_item_list")]
    pub card_list: Vec<CardItem>,
}

fn de_card_item_list<'de, D>(deserializer: D) -> Result<Vec<CardItem>, D::Error>
where
    D: Deserializer<'de>,
{
    #[derive(Deserialize)]
    struct ItemEntry {
        card_item: Option<CardItem>,
    }

    let entries = null_or_default::<_, Vec<ItemEntry>>(deserializer)?;
    Ok(entries
        .into_iter()
        .filter_map(|entry| entry.card_item)
        .collect())
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct LotteryListItem {
    #[serde(rename = "lottery_id")]
    pub id: u64,
    #[serde(rename = "lottery_name")]
    pub name: String,
    pub lottery_image: Option<String>,
    pub lottery_square_img: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct LotteryDetailResponse {
    pub name: String,
    #[serde(rename = "card_list")]
    pub cards: Vec<CardItem>,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct RedeemItem {
    #[serde(default)]
    pub lottery_id: Option<u64>,
    #[serde(default)]
    pub anchor_id: u64,
    pub collect_id: u64,
    #[serde(rename = "redeem_item_name")]
    pub name: String,

    #[serde(
        rename = "redeem_item_image",
        default,
        deserialize_with = "null_or_default"
    )]
    pub image: String,

    /// 典藏卡信息，若 `item_type` 为 `RedeemItemType::Card`，则该字段存在
    #[serde(rename = "card_item", default, deserialize_with = "de_card_item")]
    pub card: Option<CardItem>,

    #[serde(rename = "redeem_item_type")]
    pub item_type: RedeemItemType,
    #[serde(
        rename = "redeem_item_id",
        default,
        deserialize_with = "de_redeem_item_ids"
    )]
    /// 物品 ID 列表, 通常在 `RedeemItemType::MaterialCombination` 类型下使用
    pub item_ids: Vec<u64>,
}

fn de_redeem_item_ids<'de, D>(deserializer: D) -> Result<Vec<u64>, D::Error>
where
    D: Deserializer<'de>,
{
    let wrapper = null_or_default::<_, String>(deserializer)?;
    Ok(wrapper
        .split([',', '&'])
        .filter_map(|s| s.trim().parse::<u64>().ok().filter(|id| *id > 0))
        .collect())
}

fn de_card_item<'de, D>(deserializer: D) -> Result<Option<CardItem>, D::Error>
where
    D: Deserializer<'de>,
{
    #[derive(Deserialize)]
    struct CardItemWrapper {
        card_asset_info: Option<CardAssetInfo>,
    }

    #[derive(Deserialize)]
    struct CardAssetInfo {
        card_item: Option<CardItem>,
    }

    let wrapper = Option::<CardItemWrapper>::deserialize(deserializer)?;
    Ok(wrapper
        .and_then(|w| w.card_asset_info)
        .and_then(|a| a.card_item))
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct CardItem {
    #[serde(rename = "card_type_id")]
    pub id: u64,
    #[serde(rename = "card_name")]
    pub name: String,

    pub card_type: CardType,

    #[serde(rename = "card_img", default, deserialize_with = "null_or_default")]
    pub cover: String,
    #[serde(rename = "video_list")]
    pub video: Option<Vec<String>>,

    #[serde(rename = "card_img_download")]
    pub watermarked_cover: Option<String>,
    #[serde(rename = "video_list_download")]
    pub watermark_video: Option<Vec<String>>,

    pub height: Option<u32>,
    pub width: Option<u32>,
}

#[derive(Debug, Clone, Default)]
pub enum CardType {
    #[default]
    Still = 1,
    Animated = 2,
}

impl<'de> Deserialize<'de> for CardType {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        match u64::deserialize(deserializer)? {
            1 => Ok(CardType::Still),
            2 => Ok(CardType::Animated),
            value => Err(de::Error::invalid_value(
                de::Unexpected::Unsigned(value),
                &"1 (Still) or 2 (Animated)",
            )),
        }
    }
}

#[derive(Debug, Clone, Default)]
pub enum RedeemItemType {
    Other = 0,
    #[default]
    Card = 1, // 典藏卡
    Emoji = 2,                     // 表情包
    Pendant = 3,                   // 头像挂件 / 头像框
    Suit = 4,                      // 个性装扮套装
    MaterialCombination = 5,       // 主题 / 主题套装 / 装扮部件组合
    AudioCard = 6,                 // 语音卡
    Jump = 7,                      // 跳转类奖励
    Cdk = 8,                       // 兑换码
    RealGoods = 9,                 // 实体奖励
    LimitMaterialCombination = 10, // 限定主题套装
    CustomReward = 11,             // 自定义奖励
    DynamicEmoji = 15,             // 动态表情包
    OutAvatar = 16,                // 站外头像
    DiamondAvatar = 1000,          // 钻石头像
    CollectorMedal = 1001,         // 收藏集勋章 / 评论背景
}

impl<'de> Deserialize<'de> for RedeemItemType {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        match u64::deserialize(deserializer)? {
            1 => Ok(RedeemItemType::Card),
            2 => Ok(RedeemItemType::Emoji),
            3 => Ok(RedeemItemType::Pendant),
            4 => Ok(RedeemItemType::Suit),
            5 => Ok(RedeemItemType::MaterialCombination),
            6 => Ok(RedeemItemType::AudioCard),
            7 => Ok(RedeemItemType::Jump),
            8 => Ok(RedeemItemType::Cdk),
            9 => Ok(RedeemItemType::RealGoods),
            10 => Ok(RedeemItemType::LimitMaterialCombination),
            11 => Ok(RedeemItemType::CustomReward),
            15 => Ok(RedeemItemType::DynamicEmoji),
            16 => Ok(RedeemItemType::OutAvatar),
            1000 => Ok(RedeemItemType::DiamondAvatar),
            1001 => Ok(RedeemItemType::CollectorMedal),
            _ => Ok(RedeemItemType::Other),
        }
    }
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct SuitComponentResponse {
    pub name: String,
    #[serde(default)]
    pub part_id: u16,
    #[serde(default)]
    pub properties: Value,
    #[serde(rename = "suit_items", default, deserialize_with = "null_or_default")]
    pub items: SuitComponentDetail,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct EmojiPackage {
    #[serde(default, rename = "item_id", alias = "itemId")]
    pub id: u64,
    pub name: String,
    // 独立部件查询时，接口也会把带 CDN 地址的同一部件放进 emoji_package。
    #[serde(default)]
    pub properties: Value,
    #[serde(default, deserialize_with = "null_or_default")]
    pub items: Vec<ComponentItem<EmojiProps>>,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct SuitComponentDetail {
    /// 表情包
    pub emoji: Option<Vec<ComponentItem<EmojiProps>>>,
    pub emoji_package: Option<Vec<EmojiPackage>>,
    /// 装扮动态卡片
    pub card: Option<Vec<ComponentItem<SuitCardProps>>>,
    /// 卡片背景, 与 `card` 相关
    pub card_bg: Option<Vec<ComponentItem<SuitCardProps>>>,
    /// 加载动画
    pub loading: Option<Vec<ComponentItem<LoadingProps>>>,
    /// 头像挂件 / 头像框
    pub pendant: Option<Vec<ComponentItem<PendantProps>>>,
    /// 播放按钮图标
    pub play_icon: Option<Vec<ComponentItem<PlayIconProps>>>,
    /// 装扮部件组合
    pub skin: Option<Vec<ComponentItem<SkinProps>>>,
    /// 空间背景
    pub space_bg: Option<Vec<ComponentItem<SpaceBgProps>>>,
    /// 点赞动画
    pub thumbup: Option<Vec<ComponentItem<ThumbupProps>>>,
}

#[derive(Debug, Clone, Deserialize, Default)]
pub struct ComponentItem<T> {
    #[serde(default, rename = "item_id", alias = "itemId")]
    pub id: u64,
    pub name: String,
    pub properties: T,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct EmojiProps {
    #[serde(deserialize_with = "null_or_default")]
    pub image: String,
    pub image_gif: Option<String>,
    pub image_webp: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct SuitCardProps {
    #[serde(deserialize_with = "null_or_default")]
    pub image: String,
    pub image_preview_small: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct LoadingProps {
    #[serde(rename = "image_preview_small", deserialize_with = "null_or_default")]
    /// 预览图
    pub preview: String,
    #[serde(rename = "loading_frame_url", deserialize_with = "null_or_default")]
    /// 逐帧动画图, 需后期裁切封装
    pub frame: String,
    #[serde(rename = "loading_url", deserialize_with = "null_or_default")]
    /// 动画图, 格式为 webp
    pub animated: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct PendantProps {
    #[serde(deserialize_with = "null_or_default")]
    pub image: String,
    pub image_enhance: Option<String>,
    #[serde(rename = "image_enhance_frame")]
    pub animated: Option<String>,
    pub image_avatar: Option<String>,
    pub garb_avatar: Option<String>,
}

#[derive(Debug, Clone)]
pub enum PlayIconProps {
    /// 新版：Lottie 动画（.json）
    Lottie(LottiePlayIcon),
    /// 旧版：三张 PNG
    LegacyPng(LegacyPlayIcon),
}

impl<'de> Deserialize<'de> for PlayIconProps {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        // 新旧版共用预览字段。按非空动画地址判断，允许某个拖动方向缺图。
        let mut props = Value::deserialize(d)?;
        let Some(fields) = props.as_object_mut() else {
            return Ok(Self::LegacyPng(LegacyPlayIcon::default()));
        };
        fields.retain(|_, v| v.as_str().is_some_and(|s| !s.trim().is_empty()));
        if fields.contains_key("icon") || fields.contains_key("drag_icon") {
            serde_json::from_value(props)
                .map(Self::Lottie)
                .map_err(de::Error::custom)
        } else {
            serde_json::from_value(props)
                .map(Self::LegacyPng)
                .map_err(de::Error::custom)
        }
    }
}

/// Lottie 动画图标属性
#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct LottiePlayIcon {
    pub icon: String,
    pub icon_hash: String,
    pub drag_icon: String,
    pub drag_icon_hash: String,
    pub static_icon_image: String,
    pub squared_image: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct LegacyPlayIcon {
    pub drag_left_png: String,
    pub drag_right_png: String,
    pub middle_png: String,
    pub static_icon_image: String,
    pub squared_image: String,
}

fn de_json_string_vec<'de, D>(deserializer: D) -> Result<Vec<String>, D::Error>
where
    D: Deserializer<'de>,
{
    // 这个可选字段既有 JSON 字符串，也有原生数组。损坏的备用地址不影响其他组件。
    let mut value = Value::deserialize(deserializer)?;
    if let Some(raw) = value.as_str() {
        value = serde_json::from_str(raw).unwrap_or_default();
    }
    Ok(value
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .map(str::to_owned)
        .collect())
}

/// 不同时期的装扮使用单个视频、视频列表或纯静态背景。
#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct SkinProps {
    #[serde(deserialize_with = "de_json_string_vec")]
    pub head_myself_mp4_bg_list: Vec<String>,
    #[serde(deserialize_with = "null_or_default")]
    pub head_myself_mp4_bg: String,
    #[serde(deserialize_with = "null_or_default")]
    pub head_myself_squared_bg: String,
    pub head_myself_bg: Option<String>,
    #[serde(deserialize_with = "null_or_default")]
    pub head_bg: String,
    #[serde(deserialize_with = "null_or_default")]
    pub tail_bg: String,
    #[serde(deserialize_with = "null_or_default")]
    pub tail_icon_ani: String,
    #[serde(deserialize_with = "null_or_default")]
    pub image_cover: String,
    #[serde(deserialize_with = "null_or_default")]
    pub image_preview: String,
    #[serde(deserialize_with = "null_or_default")]
    pub package_url: String,
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Default)]
pub struct SpaceBgProps {
    /// 保留原始编号，缺少某一组时后面的背景仍使用原来的文件名。
    pub images: BTreeMap<u32, (Option<String>, Option<String>)>,
    pub fan_no_image: Option<String>,
    pub unlock_image_landscape: Option<String>,
    pub unlock_image_portrait: Option<String>,
}

impl<'de> Deserialize<'de> for SpaceBgProps {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let map = BTreeMap::<String, Value>::deserialize(d)?;
        let mut out = Self::default();

        for (k, v) in map {
            let Some(url) = v.as_str() else { continue };

            match k.as_str() {
                "fan_no_image" => out.fan_no_image = Some(url.into()),
                "unlock_image_landscape" => out.unlock_image_landscape = Some(url.into()),
                "unlock_image_portrait" => out.unlock_image_portrait = Some(url.into()),
                _ => {
                    let Some((n, kind)) = k.strip_prefix("image").and_then(|s| s.split_once('_'))
                    else {
                        continue;
                    };
                    let Ok(n) = n.parse::<u32>() else { continue };
                    match kind {
                        "landscape" => out.images.entry(n).or_default().0 = Some(url.into()),
                        "portrait" => out.images.entry(n).or_default().1 = Some(url.into()),
                        _ => {}
                    }
                }
            }
        }

        Ok(out)
    }
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
pub struct ThumbupProps {
    #[serde(rename = "image_preview", deserialize_with = "null_or_default")]
    pub image: String,
    #[serde(
        rename = "image_ani",
        alias = "iamge_ani",
        deserialize_with = "null_or_default"
    )]
    pub animation: String,
    #[serde(rename = "image_ani_cut", deserialize_with = "null_or_default")]
    pub animation_cut: String,
}
