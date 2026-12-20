//! SVGA 2.x → 透明 APNG。仅处理离线渲染和导出，无需浏览器或播放器。
mod apng;
mod proto;
mod render;
mod shapes;
#[cfg(test)]
pub(crate) mod tests;

use flate2::{Decompress, FlushDecompress, Status};
use prost::Message;
use std::io::Write;
use thiserror::Error;

pub(crate) const MAX_INPUT: usize = 64 * 1024 * 1024;
const MAX_INFLATED: usize = 96 * 1024 * 1024;
const MAX_FRAME_PIXELS: u64 = 16 * 1024 * 1024;
const MAX_TOTAL_PIXELS: u64 = 1024 * 1024 * 1024;

#[derive(Debug, Error)]
pub enum Error {
    #[error("SVGA 数据无效 · {0}")]
    Invalid(&'static str),
    #[error("SVGA 超出渲染限制 · {0}")]
    Limit(&'static str),
    #[error("无法解压 SVGA · {0}")]
    Inflate(#[from] flate2::DecompressError),
    #[error("无法解析 SVGA · {0}")]
    Decode(#[from] prost::DecodeError),
    #[error("无法读取 SVGA 内嵌图片 · {0}")]
    Image(#[from] image::ImageError),
    #[error("无法解析 SVGA 矢量路径 · {0}")]
    Path(#[from] svgtypes::Error),
    #[error("APNG 编码失败 · {0}")]
    Png(#[from] png::EncodingError),
    #[error("SVGA 渲染已取消")]
    Cancelled,
}

#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub struct MovieInfo {
    pub width: u32,
    pub height: u32,
    pub frames: u32,
    pub fps: u16,
}

impl MovieInfo {
    fn from_movie(movie: &proto::Movie) -> Result<Self, Error> {
        let params = movie.params.ok_or(Error::Invalid("缺少动画参数"))?;
        if !movie.version.is_empty() && !movie.version.starts_with("2.") {
            return Err(Error::Invalid("仅支持 SVGA 2.x"));
        }
        if !params.width.is_finite()
            || !params.height.is_finite()
            || params.width < 1.0
            || params.height < 1.0
            || params.frames < 1
            || !(1..=u16::MAX as i32).contains(&params.fps)
        {
            return Err(Error::Invalid("尺寸、帧数或帧率无效"));
        }
        let info = Self {
            width: params.width as u32,
            height: params.height as u32,
            frames: params.frames as u32,
            fps: params.fps as u16,
        };
        let pixels = u64::from(info.width) * u64::from(info.height);
        if info.width > 8192
            || info.height > 8192
            || pixels > MAX_FRAME_PIXELS
            || info.frames > 10_000
            || pixels * u64::from(info.frames) > MAX_TOTAL_PIXELS
        {
            return Err(Error::Limit("画布或总帧数过大"));
        }
        if !movie.sprites.iter().any(|sprite| !sprite.frames.is_empty()) {
            return Err(Error::Invalid("缺少可绘制的图层"));
        }
        Ok(info)
    }
}

fn decode(input: &[u8]) -> Result<proto::Movie, Error> {
    if input.len() > MAX_INPUT {
        return Err(Error::Limit("源文件过大"));
    }
    if input.starts_with(b"PK\x03\x04") {
        return Err(Error::Invalid("仅支持 SVGA 2.x，无法读取旧版 ZIP 动画"));
    }
    // 必须收到完整的 zlib 尾部，避免把截断的网络响应当作可导出的动画。
    let mut zlib = Decompress::new(true);
    let mut data = Vec::new();
    let mut block = [0u8; 32 * 1024];
    loop {
        let read = zlib.total_in() as usize;
        let written = zlib.total_out() as usize;
        let status = zlib.decompress(&input[read..], &mut block, FlushDecompress::None)?;
        let len = zlib.total_out() as usize - written;
        if data.len() + len > MAX_INFLATED {
            return Err(Error::Limit("解压后的数据过大"));
        }
        data.extend_from_slice(&block[..len]);
        if status == Status::StreamEnd {
            break;
        }
        if len == 0 && zlib.total_in() as usize == read {
            return Err(Error::Invalid("压缩数据不完整"));
        }
    }
    Ok(proto::Movie::decode(data.as_slice())?)
}

/// 将 zlib 压缩的 SVGA 2.x 数据按原尺寸和帧率导出为无限循环的 APNG。
pub fn render_apng(input: &[u8], output: impl Write) -> Result<MovieInfo, Error> {
    render_with_progress(input, output, |_, _| true)
}

pub(crate) fn render_with_progress(
    input: &[u8],
    output: impl Write,
    mut progress: impl FnMut(u32, u32) -> bool,
) -> Result<MovieInfo, Error> {
    let movie = decode(input)?;
    let info = MovieInfo::from_movie(&movie)?;
    if !progress(0, info.frames) {
        return Err(Error::Cancelled);
    }
    let mut renderer = render::Renderer::new(movie, info)?;
    let mut encoder = png::Encoder::new(output, info.width, info.height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.set_animated(info.frames, 0)?;
    encoder.set_frame_delay(1, info.fps)?;
    // 每帧都从透明画布开始，透明像素也要覆盖上一帧，防止残影。
    encoder.set_blend_op(png::BlendOp::Source)?;
    encoder.set_dispose_op(png::DisposeOp::None)?;
    encoder.validate_sequence(true);
    let mut writer = encoder.write_header()?;
    let mut previous = Vec::new();
    for index in 0..info.frames {
        let pixels = renderer.frame(index as usize)?;
        apng::write_frame(&mut writer, &mut previous, pixels, info.width as usize)?;
        if !progress(index + 1, info.frames) {
            return Err(Error::Cancelled);
        }
    }
    writer.finish()?;
    Ok(info)
}
