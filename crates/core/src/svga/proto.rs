//! SVGA 2.x 绘制所需的 protobuf 字段，与 SVGAPlayer-Web-Lite 的
//! src/parser/svga-proto.ts 对应。音轨等无关字段由 prost 跳过。
use prost::Message;
use std::collections::HashMap;

#[derive(Clone, Message)]
pub(super) struct Movie {
    #[prost(string, tag = "1")]
    pub version: String,
    #[prost(message, optional, tag = "2")]
    pub params: Option<Params>,
    #[prost(map = "string, bytes", tag = "3")]
    pub images: HashMap<String, Vec<u8>>,
    #[prost(message, repeated, tag = "4")]
    pub sprites: Vec<Sprite>,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Params {
    #[prost(float, tag = "1")]
    pub width: f32,
    #[prost(float, tag = "2")]
    pub height: f32,
    #[prost(int32, tag = "3")]
    pub fps: i32,
    #[prost(int32, tag = "4")]
    pub frames: i32,
}

#[derive(Clone, Message)]
pub(super) struct Sprite {
    #[prost(string, tag = "1")]
    pub image_key: String,
    #[prost(message, repeated, tag = "2")]
    pub frames: Vec<Frame>,
}

#[derive(Clone, Message)]
pub(super) struct Frame {
    #[prost(float, tag = "1")]
    pub alpha: f32,
    #[prost(message, optional, tag = "2")]
    pub layout: Option<Layout>,
    #[prost(message, optional, tag = "3")]
    pub transform: Option<Matrix>,
    #[prost(string, tag = "4")]
    pub clip_path: String,
    #[prost(message, repeated, tag = "5")]
    pub shapes: Vec<Shape>,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Layout {
    #[prost(float, tag = "3")]
    pub width: f32,
    #[prost(float, tag = "4")]
    pub height: f32,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Matrix {
    #[prost(float, tag = "1")]
    pub a: f32,
    #[prost(float, tag = "2")]
    pub b: f32,
    #[prost(float, tag = "3")]
    pub c: f32,
    #[prost(float, tag = "4")]
    pub d: f32,
    #[prost(float, tag = "5")]
    pub tx: f32,
    #[prost(float, tag = "6")]
    pub ty: f32,
}

#[derive(Clone, Message)]
pub(super) struct Shape {
    #[prost(int32, tag = "1")]
    pub kind: i32,
    #[prost(oneof = "Geometry", tags = "2, 3, 4")]
    pub geometry: Option<Geometry>,
    #[prost(message, optional, tag = "10")]
    pub styles: Option<Styles>,
    #[prost(message, optional, tag = "11")]
    pub transform: Option<Matrix>,
}

#[derive(Clone, prost::Oneof)]
pub(super) enum Geometry {
    #[prost(message, tag = "2")]
    Path(Bezier),
    #[prost(message, tag = "3")]
    Rect(Rect),
    #[prost(message, tag = "4")]
    Ellipse(Ellipse),
}

#[derive(Clone, Message)]
pub(super) struct Bezier {
    #[prost(string, tag = "1")]
    pub d: String,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Rect {
    #[prost(float, tag = "1")]
    pub x: f32,
    #[prost(float, tag = "2")]
    pub y: f32,
    #[prost(float, tag = "3")]
    pub width: f32,
    #[prost(float, tag = "4")]
    pub height: f32,
    #[prost(float, tag = "5")]
    pub radius: f32,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Ellipse {
    #[prost(float, tag = "1")]
    pub x: f32,
    #[prost(float, tag = "2")]
    pub y: f32,
    #[prost(float, tag = "3")]
    pub radius_x: f32,
    #[prost(float, tag = "4")]
    pub radius_y: f32,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Styles {
    #[prost(message, optional, tag = "1")]
    pub fill: Option<Rgba>,
    #[prost(message, optional, tag = "2")]
    pub stroke: Option<Rgba>,
    #[prost(float, tag = "3")]
    pub width: f32,
    #[prost(int32, tag = "4")]
    pub cap: i32,
    #[prost(int32, tag = "5")]
    pub join: i32,
    #[prost(float, tag = "6")]
    pub miter_limit: f32,
    #[prost(float, tag = "7")]
    pub dash_i: f32,
    #[prost(float, tag = "8")]
    pub dash_ii: f32,
    #[prost(float, tag = "9")]
    pub dash_iii: f32,
}

#[derive(Clone, Copy, Message)]
pub(super) struct Rgba {
    #[prost(float, tag = "1")]
    pub r: f32,
    #[prost(float, tag = "2")]
    pub g: f32,
    #[prost(float, tag = "3")]
    pub b: f32,
    #[prost(float, tag = "4")]
    pub a: f32,
}
