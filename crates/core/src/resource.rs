//! 资源树保留业务分组。TreeState 只负责光标和展开状态，折叠不会影响勾选。
use std::path::PathBuf;
use url::Url;

use crate::{
    bili::data::{CardItem, SearchItemType},
    downloader::DownloadFormat,
};
use output::Package;

mod activity;
mod load;
mod output;
mod suit;
pub mod video;
use video::VideoSource;
#[cfg(test)]
mod tests;

impl SearchItemType {
    pub fn label(self) -> &'static str {
        match self {
            Self::DLCACT => "收藏集",
            Self::SUIT => "装扮",
            Self::NONE => "未知",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Target {
    pub kind: SearchItemType,
    pub id: u64,
    pub name: String,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Image,
    Video,
    Other,
    MarkedImage,
    MarkedVideo,
}

impl Kind {
    pub const ALL: [Self; 5] = [
        Self::Image,
        Self::Video,
        Self::Other,
        Self::MarkedImage,
        Self::MarkedVideo,
    ];
    pub fn label(self) -> &'static str {
        match self {
            Self::Image => "原图",
            Self::Video => "视频",
            Self::Other => "动画及其他文件",
            Self::MarkedImage => "水印图",
            Self::MarkedVideo => "水印视频",
        }
    }
}

pub const DEFAULT_KINDS: [bool; 5] = [true, true, true, false, false];

#[derive(Debug)]
pub struct Asset {
    pub label: String,
    pub url: Url,
    mirrors: Vec<Url>,
    source: Option<VideoSource>,
    pub kind: Kind,
    format: DownloadFormat,
    /// 相对来源目录的路径，扩展名和重名序号在生成下载请求时补齐。
    stem: PathBuf,
}

impl Asset {
    fn url(raw: &str) -> Option<Url> {
        let raw = raw.trim();
        let url = if raw.starts_with("//") {
            Url::parse(&format!("https:{raw}"))
        } else {
            Url::parse(raw)
        }
        .ok()?;
        (matches!(url.scheme(), "http" | "https") && url.host_str().is_some()).then_some(url)
    }

    fn parse(label: &str, raw: &str, kind: Option<Kind>, stem: PathBuf) -> Option<Self> {
        let url = Self::url(raw)?;
        let ext = extension(&url).to_ascii_lowercase();
        let kind = kind.unwrap_or(match ext.as_str() {
            "png" | "jpg" | "jpeg" | "bmp" | "avif" => Kind::Image,
            "mp4" | "webm" | "mov" => Kind::Video,
            _ => Kind::Other,
        });
        Some(Self {
            label: label.into(),
            url,
            mirrors: Vec::new(),
            source: None,
            kind,
            format: if ext == "svga" {
                DownloadFormat::SvgaToApng
            } else {
                DownloadFormat::Original
            },
            stem,
        })
    }

    fn add_mirror(&mut self, url: Url) {
        if url != self.url && !self.mirrors.contains(&url) {
            self.mirrors.push(url);
        }
    }

    fn ext(&self) -> &str {
        match self.format {
            DownloadFormat::Original => extension(&self.url),
            DownloadFormat::SvgaToApng => "png",
            DownloadFormat::LottieJson => "json",
        }
    }

    pub fn format_label(&self) -> String {
        let format = match self.format {
            DownloadFormat::Original => self.ext().to_ascii_uppercase(),
            DownloadFormat::SvgaToApng => "SVGA → APNG".into(),
            DownloadFormat::LottieJson => "Lottie JSON".into(),
        };
        if self.mirrors.is_empty() {
            format
        } else {
            format!("{format} · {} 条备用线路", self.mirrors.len())
        }
    }
}

fn extension(url: &Url) -> &str {
    url.path()
        .rsplit('/')
        .next()
        .and_then(|name| name.split('@').next())
        .and_then(|name| name.rsplit_once('.'))
        .map(|(_, ext)| ext)
        .filter(|ext| {
            !ext.is_empty() && ext.len() <= 8 && ext.bytes().all(|b| b.is_ascii_alphanumeric())
        })
        .unwrap_or("bin")
}

#[derive(Default, Debug)]
pub struct Node {
    pub name: String,
    pub id: u64,
    pub dimensions: Option<(u32, u32)>,
    pub children: Vec<Node>,
    pub files: Vec<Asset>,
    pub checked: bool,
}

impl Node {
    pub fn new(name: impl Into<String>, id: u64) -> Self {
        let name: String = name.into().chars().filter(|c| !c.is_control()).collect();
        Self {
            name: if name.trim().is_empty() {
                "未命名".into()
            } else {
                name
            },
            id,
            ..Self::default()
        }
    }

    fn push(&mut self, child: Self) {
        if !child.files.is_empty() || !child.children.is_empty() {
            self.children.push(child);
        }
    }

    fn file(&mut self, label: &str, raw: &str, stem: PathBuf) {
        if let Some(file) = Asset::parse(label, raw, None, stem)
            && !self
                .files
                .iter()
                .any(|f| f.url == file.url && f.stem == file.stem && f.label == file.label)
        {
            self.files.push(file);
        }
    }

    pub fn card(pool: &str, card: CardItem, act_id: u64, pool_id: u64) -> Self {
        let package = Package::new("收藏集", pool);
        let mut node = Self::new(card.name, card.id);
        node.dimensions = card
            .width
            .zip(card.height)
            .filter(|(w, h)| *w > 0 && *h > 0);
        let variant = |url: &str, kind: Kind, dir| {
            let stem = package.in_folder(dir, &node.name);
            Asset::parse(kind.label(), url, Some(kind), stem)
        };
        // video_list 中的不同 CDN 提供同一个文件。
        let video = |list: Option<Vec<String>>, kind, dir| {
            let mut urls = list?.into_iter();
            let mut file = urls.find_map(|url| variant(&url, kind, dir))?;
            for url in urls.filter_map(|url| Asset::url(&url)) {
                file.add_mirror(url);
            }
            file.source = Some(VideoSource::Card {
                act_id,
                pool_id,
                card_id: card.id,
                marked: kind == Kind::MarkedVideo,
            });
            Some(file)
        };
        node.files = [
            variant(&card.cover, Kind::Image, "static"),
            video(card.video, Kind::Video, "video"),
            variant(
                card.watermarked_cover.as_deref().unwrap_or_default(),
                Kind::MarkedImage,
                "static_watermarked",
            ),
            video(card.watermark_video, Kind::MarkedVideo, "video_watermarked"),
        ]
        .into_iter()
        .flatten()
        .collect();
        node
    }

    pub fn at(&self, path: &[usize]) -> Option<&Self> {
        path.iter()
            .try_fold(self, |node, &index| node.children.get(index))
    }

    /// 返回树结构是否保持不变，只有不变时才能沿用基于索引的光标和展开状态。
    pub fn restore_selection(&mut self, old: &Self) -> bool {
        self.checked = old.checked && !self.files.is_empty();
        let mut unchanged = self.children.len() == old.children.len();
        let mut by_key = std::collections::HashMap::new();
        for (i, child) in old.children.iter().enumerate().rev() {
            by_key
                .entry((child.id, child.name.clone()))
                .or_insert_with(Vec::new)
                .push((i, child));
        }
        for (i, child) in self.children.iter_mut().enumerate() {
            if let Some((j, previous)) = by_key
                .get_mut(&(child.id, child.name.clone()))
                .and_then(Vec::pop)
            {
                unchanged &= child.restore_selection(previous) && i == j;
            } else {
                unchanged = false;
            }
        }
        unchanged
    }

    pub fn at_mut(&mut self, path: &[usize]) -> Option<&mut Self> {
        path.iter()
            .try_fold(self, |node, &index| node.children.get_mut(index))
    }

    pub fn set_checked(&mut self, checked: bool) {
        self.checked = checked && !self.files.is_empty();
        for child in &mut self.children {
            child.set_checked(checked);
        }
    }

    pub fn counts(&self) -> (usize, usize) {
        let mut counts = (
            usize::from(self.checked),
            usize::from(!self.files.is_empty()),
        );
        for child in &self.children {
            let (selected, total) = child.counts();
            counts.0 += selected;
            counts.1 += total;
        }
        counts
    }

    pub fn file_counts(&self) -> [usize; 5] {
        self.count_files(true)
    }

    pub fn available_counts(&self) -> [usize; 5] {
        self.count_files(false)
    }

    fn count_files(&self, checked_only: bool) -> [usize; 5] {
        let mut counts = [0; 5];
        self.visit_files(&mut |checked, file| {
            if !checked_only || checked {
                counts[file.kind as usize] += 1;
            }
        });
        counts
    }

    fn visit_files(&self, visit: &mut impl FnMut(bool, &Asset)) {
        for file in &self.files {
            visit(self.checked, file);
        }
        for child in &self.children {
            child.visit_files(visit);
        }
    }
}

#[derive(Debug)]
pub struct Catalog {
    pub target: Target,
    pub root: Node,
    pub warnings: Vec<String>,
}
