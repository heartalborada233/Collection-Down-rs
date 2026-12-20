use super::{proto::*, *};
use flate2::{Compression, write::ZlibEncoder};
use image::{AnimationDecoder, codecs::png::PngDecoder};
use std::io::Cursor;

fn compress(movie: &Movie) -> Vec<u8> {
    let mut zlib = ZlibEncoder::new(Vec::new(), Compression::fast());
    zlib.write_all(&movie.encode_to_vec()).unwrap();
    zlib.finish().unwrap()
}

fn png(color: [u8; 4]) -> Vec<u8> {
    let mut data = Vec::new();
    let mut encoder = png::Encoder::new(&mut data, 1, 1);
    encoder.set_color(png::ColorType::Rgba);
    encoder
        .write_header()
        .unwrap()
        .write_image_data(&color)
        .unwrap();
    data
}

fn translation(x: f32, y: f32) -> Matrix {
    Matrix {
        a: 1.,
        d: 1.,
        tx: x,
        ty: y,
        ..Default::default()
    }
}

fn movie() -> Movie {
    let red = Frame {
        alpha: 1.,
        layout: Some(Layout {
            width: 6.,
            height: 4.,
        }),
        transform: Some(translation(1., 1.)),
        clip_path: "M0,0 h3 v4 h-3 Z".into(),
        ..Default::default()
    };
    let blue = Frame {
        alpha: 0.5,
        layout: Some(Layout {
            width: 4.,
            height: 2.,
        }),
        transform: Some(translation(2., 2.)),
        ..Default::default()
    };
    Movie {
        version: "2.1.0".into(),
        params: Some(Params {
            width: 10.,
            height: 8.,
            fps: 24,
            frames: 2,
        }),
        images: [
            ("red".into(), png([255, 0, 0, 255])),
            ("blue".into(), png([0, 0, 255, 255])),
            ("audio_0".into(), vec![1, 2, 3]),
        ]
        .into(),
        sprites: vec![
            Sprite {
                image_key: "red".into(),
                frames: vec![
                    red,
                    Frame {
                        alpha: 0.01,
                        ..Default::default()
                    },
                ],
            },
            Sprite {
                image_key: "blue".into(),
                frames: vec![
                    blue.clone(),
                    Frame {
                        alpha: 1.,
                        transform: Some(Matrix {
                            b: 1.,
                            c: -1.,
                            tx: 9.,
                            ty: 3.,
                            ..Default::default()
                        }),
                        ..blue
                    },
                ],
            },
        ],
    }
}

pub(crate) fn fixture() -> Vec<u8> {
    compress(&movie())
}

fn pixel(data: &[u8], x: usize, y: usize) -> [u8; 4] {
    let start = (y * 10 + x) * 4;
    data[start..start + 4].try_into().unwrap()
}

fn render(movie: Movie) -> Vec<Vec<u8>> {
    let mut encoded = Vec::new();
    let mut events = vec![];
    let info = render_with_progress(&compress(&movie), &mut encoded, |n, total| {
        events.push((n, total));
        true
    })
    .unwrap();
    assert_eq!(
        info,
        MovieInfo {
            width: 10,
            height: 8,
            frames: 2,
            fps: 24
        }
    );
    assert_eq!(events, [(0, 2), (1, 2), (2, 2)]);
    let mut reader = png::Decoder::new(Cursor::new(&encoded))
        .read_info()
        .unwrap();
    let anim = reader.info().animation_control.unwrap();
    assert_eq!((anim.num_frames, anim.num_plays), (2, 0));
    for index in 0..anim.num_frames {
        let mut data = vec![0; reader.output_buffer_size().unwrap()];
        let frame = reader.next_frame(&mut data).unwrap();
        if index == 0 {
            assert_eq!((frame.width, frame.height), (10, 8));
        }
        let ctrl = reader.info().frame_control.unwrap();
        assert_eq!((ctrl.delay_num, ctrl.delay_den), (1, 24));
        assert_eq!(ctrl.blend_op, png::BlendOp::Source);
    }
    PngDecoder::new(Cursor::new(encoded))
        .unwrap()
        .apng()
        .unwrap()
        .into_frames()
        .map(|frame| frame.unwrap().into_buffer().into_raw())
        .collect()
}

#[test]
fn identical_frames_keep_their_duration_and_transparency() {
    let mut data = movie();
    for sprite in &mut data.sprites {
        sprite.frames[1] = sprite.frames[0].clone();
    }
    let frames = render(data);
    assert_eq!(frames[0], frames[1]);
}

#[test]
fn bitmap_layers_follow_order_clip_opacity_and_affine_transform() {
    let frames = render(movie());
    let first = &frames[0];
    assert_eq!(pixel(first, 1, 1), [255, 0, 0, 255]);
    assert_eq!(pixel(first, 4, 1), [0; 4]);
    let [r, g, b, a] = pixel(first, 2, 2);
    assert_eq!((g, a), (0, 255));
    assert!(r.abs_diff(128) <= 1 && b.abs_diff(128) <= 1);
    let [r, g, b, a] = pixel(first, 5, 2);
    assert_eq!([r, g, b], [0, 0, 255]);
    assert!(a.abs_diff(128) <= 1);
    assert_eq!(pixel(&frames[1], 1, 1), [0; 4]);
    assert_eq!(pixel(&frames[1], 7, 5), [0, 0, 255, 255]);
    assert_eq!(pixel(&frames[1], 6, 5), [0; 4]);
}

#[test]
fn keep_reuses_shapes_but_applies_current_frame_transform() {
    let mut data = movie();
    data.images.clear();
    let mut shape = Shape {
        kind: 1,
        geometry: Some(Geometry::Rect(Rect {
            x: 0.,
            y: 0.,
            width: 4.,
            height: 4.,
            radius: 2.,
        })),
        styles: Some(Styles {
            fill: Some(Rgba {
                r: 1.,
                a: 1.,
                ..Default::default()
            }),
            ..Default::default()
        }),
        transform: Some(translation(1., 0.)),
    };
    let rect = shape.clone();
    shape.kind = 2;
    shape.geometry = Some(Geometry::Ellipse(Ellipse {
        x: 6.,
        y: 2.,
        radius_x: 1.8,
        radius_y: 1.8,
    }));
    let ellipse = shape.clone();
    shape.kind = 0;
    shape.geometry = Some(Geometry::Path(Bezier {
        d: "M0 4 q2 0 4 0 C5 4 5 4 6 4 L6 6 H0 Z".into(),
    }));
    let path = shape;
    data.sprites = vec![Sprite {
        image_key: "vectors".into(),
        frames: vec![
            Frame {
                alpha: 1.,
                shapes: vec![rect, ellipse, path],
                ..Default::default()
            },
            Frame {
                alpha: 0.5,
                transform: Some(translation(0., 2.)),
                shapes: vec![Shape {
                    kind: 3,
                    ..Default::default()
                }],
                ..Default::default()
            },
        ],
    }];
    let frames = render(data);
    assert!(pixel(&frames[0], 1, 0)[3] < 180);
    for (x, y) in [(2, 1), (7, 1), (3, 5)] {
        assert_eq!(pixel(&frames[0], x, y), [255, 0, 0, 255]);
        assert!(pixel(&frames[1], x, y + 2)[3].abs_diff(128) <= 1);
    }
    assert_eq!(pixel(&frames[1], 2, 1), [0; 4]);
}

#[test]
fn hidden_frame_can_define_a_dashed_stroke_for_keep() {
    let mut data = movie();
    data.images.clear();
    let stroke = Shape {
        geometry: Some(Geometry::Path(Bezier {
            d: "M0 3.5 h10".into(),
        })),
        styles: Some(Styles {
            stroke: Some(Rgba {
                g: 1.,
                a: 1.,
                ..Default::default()
            }),
            width: 1.,
            dash_i: 2.,
            dash_ii: 2.,
            ..Default::default()
        }),
        ..Default::default()
    };
    data.sprites = vec![Sprite {
        image_key: "vectors".into(),
        frames: vec![
            Frame {
                shapes: vec![stroke],
                ..Default::default()
            },
            Frame {
                alpha: 1.,
                shapes: vec![Shape {
                    kind: 3,
                    ..Default::default()
                }],
                ..Default::default()
            },
        ],
    }];
    let frames = render(data);
    assert!(frames[0].iter().all(|&n| n == 0));
    assert_eq!(pixel(&frames[1], 1, 3), [0, 255, 0, 255]);
    assert_eq!(pixel(&frames[1], 2, 3), [0; 4]);
    assert_eq!(pixel(&frames[1], 4, 3), [0, 255, 0, 255]);
}

#[test]
fn malformed_and_oversized_movies_do_not_start_encoding() {
    let valid = fixture();
    let mut huge = movie();
    huge.params.as_mut().unwrap().width = 100_000.;
    let mut invalid = movie();
    invalid.params.as_mut().unwrap().fps = 0;
    let mut corrupt = movie();
    corrupt.images.insert("red".into(), vec![1, 2, 3]);
    for bytes in [
        vec![],
        b"PK\x03\x04".to_vec(),
        b"not SVGA".to_vec(),
        valid[..valid.len() - 1].to_vec(),
        compress(&huge),
        compress(&invalid),
        compress(&corrupt),
    ] {
        let mut result = Vec::new();
        assert!(render_apng(&bytes, &mut result).is_err());
        assert!(result.is_empty());
    }
}

#[test]
fn cancelled_render_stops_after_current_frame() {
    let result = render_with_progress(&fixture(), Vec::new(), |n, _| n < 1);
    assert!(matches!(result, Err(Error::Cancelled)));
}
