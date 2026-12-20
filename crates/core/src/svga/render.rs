use super::{
    Error, MovieInfo, proto,
    shapes::{self, Drawing},
};
use image::{DynamicImage, ImageDecoder, ImageReader, Limits};
use std::{collections::HashMap, io::Cursor};
use tiny_skia::{Color, ColorU8, FillRule, FilterQuality, Mask, Pixmap, PixmapPaint};

const MAX_IMAGE_PIXELS: u64 = 48 * 1024 * 1024;

fn bitmap(data: &[u8], budget: &mut u64) -> Result<Pixmap, Error> {
    let mut reader = ImageReader::new(Cursor::new(data))
        .with_guessed_format()
        .map_err(|_| Error::Invalid("内嵌图片格式无效"))?;
    let mut limits = Limits::default();
    limits.max_image_width = Some(8192);
    limits.max_image_height = Some(8192);
    limits.max_alloc = Some(128 * 1024 * 1024);
    reader.limits(limits);
    let decoder = reader.into_decoder()?;
    let (width, height) = decoder.dimensions();
    let pixels = u64::from(width) * u64::from(height);
    if pixels > super::MAX_FRAME_PIXELS || pixels > *budget {
        return Err(Error::Limit("内嵌图片过大"));
    }
    *budget -= pixels;
    let raw = DynamicImage::from_decoder(decoder)?.into_rgba8();
    let mut pixmap = Pixmap::new(width, height).ok_or(Error::Invalid("图片尺寸无效"))?;
    for (dst, src) in pixmap.pixels_mut().iter_mut().zip(raw.pixels()) {
        let [r, g, b, a] = src.0;
        *dst = ColorU8::from_rgba(r, g, b, a).premultiply();
    }
    Ok(pixmap)
}

struct Layer {
    sprite: proto::Sprite,
    drawings: Vec<Drawing>,
}

pub(super) struct Renderer {
    layers: Vec<Layer>,
    images: HashMap<String, Pixmap>,
    canvas: Pixmap,
    mask: Option<Mask>,
    rgba: Vec<u8>,
}

impl Renderer {
    pub fn new(movie: proto::Movie, info: MovieInfo) -> Result<Self, Error> {
        let mut images = HashMap::new();
        let mut budget = MAX_IMAGE_PIXELS;
        let mut sources = movie.images;
        let mut layers = Vec::new();
        for sprite in movie.sprites {
            let key = &sprite.image_key;
            if !key.starts_with("audio")
                && let Some(source) = sources.remove(key)
            {
                images.insert(key.clone(), bitmap(&source, &mut budget)?);
            }
            layers.push(Layer {
                sprite,
                drawings: Vec::new(),
            });
        }
        if images.is_empty()
            && !layers.iter().any(|layer| {
                layer
                    .sprite
                    .frames
                    .iter()
                    .any(|frame| frame.shapes.iter().any(|s| s.geometry.is_some()))
            })
        {
            return Err(Error::Invalid("缺少内嵌图片和矢量图形"));
        }
        let canvas = Pixmap::new(info.width, info.height).ok_or(Error::Invalid("画布尺寸无效"))?;
        Ok(Self {
            layers,
            images,
            rgba: vec![0; canvas.data().len()],
            canvas,
            mask: None,
        })
    }

    /// 按播放顺序处理。每层只保留当前的绘图指令，不缓存整段动画。
    pub fn frame(&mut self, index: usize) -> Result<&mut [u8], Error> {
        self.canvas.fill(Color::TRANSPARENT);
        for layer in &mut self.layers {
            let Some(frame) = layer.sprite.frames.get(index) else {
                continue;
            };
            // 隐藏帧也可能定义下一帧要 KEEP 的形状。
            Drawing::update(&mut layer.drawings, &frame.shapes)?;
            if !frame.alpha.is_finite() || frame.alpha < 0.05 {
                continue;
            }
            let opacity = frame.alpha.min(1.);
            let transform = shapes::transform(frame.transform)?;
            let mask = if frame.clip_path.is_empty() {
                None
            } else {
                let Some(path) = shapes::path(&frame.clip_path)? else {
                    continue;
                };
                if self.mask.is_none() {
                    self.mask = Mask::new(self.canvas.width(), self.canvas.height());
                }
                let m = self.mask.as_mut().ok_or(Error::Invalid("裁剪尺寸无效"))?;
                m.clear();
                m.fill_path(&path, FillRule::Winding, true, transform);
                Some(&*m)
            };

            if let Some(image) = self.images.get(&layer.sprite.image_key) {
                // Web-Lite 将位图原点设为 (0, 0)，平移由帧矩阵决定。
                let width = image.width() as f32;
                let height = image.height() as f32;
                let size = frame.layout.unwrap_or(proto::Layout { width, height });
                if size.width > 0.
                    && size.height > 0.
                    && size.width.is_finite()
                    && size.height.is_finite()
                {
                    let scale = transform.pre_scale(size.width / width, size.height / height);
                    let paint = PixmapPaint {
                        opacity,
                        quality: FilterQuality::Bilinear,
                        ..Default::default()
                    };
                    self.canvas
                        .draw_pixmap(0, 0, image.as_ref(), &paint, scale, mask);
                }
            }

            for drawing in &layer.drawings {
                drawing.draw(&mut self.canvas, transform, opacity, mask);
            }
        }
        // tiny-skia 内部使用预乘颜色，PNG 存储直通 alpha。
        for (dst, src) in self
            .rgba
            .as_chunks_mut::<4>()
            .0
            .iter_mut()
            .zip(self.canvas.pixels())
        {
            let color = src.demultiply();
            *dst = [color.red(), color.green(), color.blue(), color.alpha()];
        }
        Ok(&mut self.rgba)
    }
}
