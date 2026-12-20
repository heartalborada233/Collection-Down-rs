use thiserror::Error;

#[derive(Debug, Error)]
pub enum BiliError {
    /// API 返回了非 0 的业务错误码
    #[error("B 站返回错误 {code} · {message}")]
    Api { code: i32, message: String },
    /// HTTP 请求返回了非成功状态码
    #[error("请求失败 · HTTP {status} ({status_text})")]
    Http {
        status: u16,
        status_text: String,
        method: String,
        url: String,
    },
    /// 响应体解码或反序列化失败
    #[error("无法解析响应 · HTTP {status} · {decode_error}")]
    ResponseDecode {
        status: u16,
        content_type: String,
        url: String,
        body: String,
        decode_error: String,
    },
    /// 底层 HTTP 请求错误
    #[error(transparent)]
    Request(#[from] reqwest::Error),
    /// JSON 序列化或反序列化错误
    #[error(transparent)]
    Json(#[from] serde_json::Error),
    /// URL 解析错误
    #[error(transparent)]
    Url(#[from] url::ParseError),
    /// 通用错误消息
    #[error("{0}")]
    Fallback(String),
}
