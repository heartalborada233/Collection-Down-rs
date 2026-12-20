use super::{Error, proto};
use svgtypes::{SimplePathSegment as Segment, SimplifyingPathParser};
use tiny_skia::{
    Color, FillRule, LineCap, LineJoin, Mask, Paint, Path, PathBuilder, Pixmap, Rect, Stroke,
    StrokeDash, Transform,
};

pub(super) fn transform(matrix: Option<proto::Matrix>) -> Result<Transform, Error> {
    let Some(m) = matrix else {
        return Ok(Transform::identity());
    };
    let t = Transform::from_row(m.a, m.b, m.c, m.d, m.tx, m.ty);
    if !t.is_finite() {
        return Err(Error::Invalid("图层变换参数无效"));
    }
    Ok(t)
}

pub(super) fn path(data: &str) -> Result<Option<Path>, Error> {
    let mut builder = PathBuilder::new();
    for (index, segment) in SimplifyingPathParser::from(data).enumerate() {
        if index >= 100_000 {
            return Err(Error::Limit("矢量路径过长"));
        }
        match segment? {
            Segment::MoveTo { x, y } => builder.move_to(x as f32, y as f32),
            Segment::LineTo { x, y } => builder.line_to(x as f32, y as f32),
            Segment::CurveTo {
                x1,
                y1,
                x2,
                y2,
                x,
                y,
            } => {
                builder.cubic_to(
                    x1 as f32, y1 as f32, x2 as f32, y2 as f32, x as f32, y as f32,
                );
            }
            Segment::Quadratic { x1, y1, x, y } => {
                builder.quad_to(x1 as f32, y1 as f32, x as f32, y as f32);
            }
            Segment::ClosePath => builder.close(),
        }
    }
    Ok(builder.finish())
}

fn rectangle(rect: &proto::Rect) -> Option<Path> {
    let bounds = Rect::from_xywh(rect.x, rect.y, rect.width, rect.height)?;
    let r = rect.radius.min(rect.width / 2.).min(rect.height / 2.);
    if r <= 0. {
        return Some(PathBuilder::from_rect(bounds));
    }
    // 各个圆角用四分之一圆的三阶贝塞尔近似。
    let k = r * 0.552_284_8;
    let (l, t, b, right) = (bounds.left(), bounds.top(), bounds.bottom(), bounds.right());
    let mut p = PathBuilder::new();
    p.move_to(l + r, t);
    p.line_to(right - r, t);
    p.cubic_to(right - r + k, t, right, t + r - k, right, t + r);
    p.line_to(right, b - r);
    p.cubic_to(right, b - r + k, right - r + k, b, right - r, b);
    p.line_to(l + r, b);
    p.cubic_to(l + r - k, b, l, b - r + k, l, b - r);
    p.line_to(l, t + r);
    p.cubic_to(l, t + r - k, l + r - k, t, l + r, t);
    p.close();
    p.finish()
}

fn stroke_style(s: &proto::Styles) -> Stroke {
    let mut dashes = vec![s.dash_i.max(0.), s.dash_ii.max(0.), s.dash_iii.max(0.)];
    while dashes.last() == Some(&0.) {
        dashes.pop();
    }
    if dashes.len() % 2 == 1 {
        dashes.extend_from_within(..);
    }
    Stroke {
        width: if s.width > 0. { s.width } else { 1. },
        miter_limit: if s.miter_limit > 0. {
            s.miter_limit
        } else {
            10.
        },
        line_cap: match s.cap {
            1 => LineCap::Round,
            2 => LineCap::Square,
            _ => LineCap::Butt,
        },
        line_join: match s.join {
            1 => LineJoin::Round,
            2 => LineJoin::Bevel,
            _ => LineJoin::Miter,
        },
        dash: StrokeDash::new(dashes, 0.),
    }
}

fn paint(c: proto::Rgba, opacity: f32) -> Paint<'static> {
    let mut paint = Paint::default();
    let channel = |n: f32| n.clamp(0., 1.);
    let color = Color::from_rgba(
        channel(c.r),
        channel(c.g),
        channel(c.b),
        channel(c.a) * opacity,
    );
    paint.set_color(color.unwrap_or(Color::TRANSPARENT));
    paint
}

pub(super) struct Drawing {
    path: Path,
    transform: Transform,
    fill: Option<proto::Rgba>,
    stroke: Option<(proto::Rgba, Stroke)>,
}

impl Drawing {
    /// KEEP 指令沿用上一帧的几何形状，并应用当前帧的新变换和透明度。
    pub fn update(drawings: &mut Vec<Self>, shapes: &[proto::Shape]) -> Result<(), Error> {
        const KEEP: i32 = 3;
        if shapes.first().is_some_and(|shape| shape.kind == KEEP) {
            return Ok(());
        }
        drawings.clear();
        for shape in shapes {
            let (Some(styles), Some(geometry)) = (&shape.styles, &shape.geometry) else {
                continue;
            };
            let path = match geometry {
                proto::Geometry::Path(bezier) => path(&bezier.d)?,
                proto::Geometry::Rect(rect) => rectangle(rect),
                proto::Geometry::Ellipse(e) => Rect::from_xywh(
                    e.x - e.radius_x,
                    e.y - e.radius_y,
                    e.radius_x * 2.,
                    e.radius_y * 2.,
                )
                .and_then(PathBuilder::from_oval),
            };
            if let Some(path) = path {
                drawings.push(Self {
                    path,
                    transform: transform(shape.transform)?,
                    fill: styles.fill,
                    stroke: styles.stroke.map(|color| (color, stroke_style(styles))),
                });
            }
        }
        Ok(())
    }

    pub fn draw(&self, canvas: &mut Pixmap, parent: Transform, opacity: f32, mask: Option<&Mask>) {
        let transform = parent.pre_concat(self.transform);
        if let Some(fill) = self.fill {
            canvas.fill_path(
                &self.path,
                &paint(fill, opacity),
                FillRule::Winding,
                transform,
                mask,
            );
        }
        if let Some((color, style)) = &self.stroke {
            canvas.stroke_path(&self.path, &paint(*color, opacity), style, transform, mask);
        }
    }
}
