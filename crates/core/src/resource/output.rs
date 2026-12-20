//! 路径沿用 Collection-Down 的来源、资源包、文件类型三层规则，独立于界面树。
use super::{Asset, Catalog, Node, SearchItemType, VideoSource};
use crate::downloader::DownloadRequest;
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
};

pub(super) struct Package(PathBuf);

impl Package {
    pub(super) fn new(category: &'static str, name: &str) -> Self {
        let mut dir = PathBuf::from(category);
        if !name.trim().is_empty() {
            dir.push(safe_name(name));
        }
        Self(dir)
    }

    pub(super) fn in_folder(&self, folder: &'static str, name: &str) -> PathBuf {
        self.0.join(folder).join(safe_name(name))
    }

    pub(super) fn preview(&self, prefix: &'static str) -> PathBuf {
        self.in_folder(prefix, &format!("{prefix}_preview"))
    }

    pub(super) fn stem(&self, name: &str) -> PathBuf {
        self.0.join(safe_name(name))
    }
}

impl Asset {
    fn relative_path(&self, index: usize) -> String {
        let stem = self.stem.display();
        let ext = self.ext().to_ascii_lowercase();
        if index == 0 {
            format!("{stem}.{ext}")
        } else {
            format!("{stem}_{index}.{ext}")
        }
    }
}

impl Catalog {
    pub fn directory(&self, base: &Path) -> PathBuf {
        let source = match self.target.kind {
            SearchItemType::SUIT => "主题",
            kind => kind.label(),
        };
        base.join(format!("{source}-{}", self.target.id))
    }

    /// 单项的各个版本可能分布在不同子目录，详情显示它们的公共目录。
    pub fn resource_directory(&self, base: &Path, node: &Node) -> Option<PathBuf> {
        let (first, rest) = node.files.split_first()?;
        let mut folder = first.stem.parent()?;
        for asset in rest {
            while !asset.stem.starts_with(folder) {
                folder = folder.parent()?;
            }
        }
        Some(self.directory(base).join(folder))
    }

    pub fn downloads(
        &self,
        base: &Path,
        kinds: &[bool; 5],
    ) -> Vec<(DownloadRequest, Option<VideoSource>)> {
        self.plan_files(base, |checked, asset| checked && kinds[asset.kind as usize])
    }

    /// GUI 先生成稳定路径，之后按目录中的文件序号选择，避免对每次勾选重新编号。
    pub fn all_files(&self) -> Vec<(DownloadRequest, Option<VideoSource>)> {
        self.plan_files(Path::new(""), |_, _| true)
    }

    fn plan_files(
        &self,
        base: &Path,
        mut include: impl FnMut(bool, &Asset) -> bool,
    ) -> Vec<(DownloadRequest, Option<VideoSource>)> {
        let dir = self.directory(base);
        let mut files = Vec::new();
        // 先保留全部原名，避免给重名项分配的序号占用已有的“名称_1”。
        let mut next = HashMap::new();
        self.root.visit_files(&mut |_, asset| {
            next.insert(asset.relative_path(0).to_lowercase(), 0);
        });
        self.root.visit_files(&mut |checked, asset| {
            // 未勾选的文件也参与编号，单独勾选或重试时仍使用同一路径。
            let mut path = asset.relative_path(0);
            let key = path.to_lowercase();
            let mut index = next[&key];
            if index > 0 {
                path = asset.relative_path(index);
                while next.contains_key(&path.to_lowercase()) {
                    index += 1;
                    path = asset.relative_path(index);
                }
            }
            next.insert(key, index + 1);
            if include(checked, asset) {
                let request = DownloadRequest {
                    url: asset.url.to_string(),
                    mirrors: asset.mirrors.iter().map(ToString::to_string).collect(),
                    destination: dir.join(path),
                    format: asset.format,
                };
                files.push((request, asset.source.clone()));
            }
        });
        files
    }
}

pub(super) fn safe_name(name: &str) -> String {
    let name = name.trim();
    if name.is_empty() {
        return "unknown".into();
    }
    // 为重名序号、扩展名和 .part.json 预留空间。
    let value: String = name[..name.floor_char_boundary(180)]
        .chars()
        .map(|c| {
            if c.is_control() || r#"<>:"/\|?*"#.contains(c) {
                '_'
            } else {
                c
            }
        })
        .collect();
    let value = value.trim_end_matches([' ', '.']);
    let base = value
        .split('.')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_uppercase();
    let device = ["COM", "LPT"].iter().any(|p| {
        base.strip_prefix(p)
            .is_some_and(|n| n.chars().count() == 1 && "0123456789¹²³".contains(n))
    });
    if value.is_empty()
        || matches!(
            base.as_str(),
            "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
        )
        || device
    {
        format!("_{value}")
    } else {
        value.into()
    }
}
