use reqwest::{Method, Request, RequestBuilder, Response, header::*};
use serde::de::DeserializeOwned;

use crate::bili::{core::BiliSimpleClient, errors::BiliError};

pub(crate) const CHROME160_UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/160.0.0.0 Safari/537.36";
const MAX_DIAGNOSTIC_BODY_CHARS: usize = 16 * 1024;

pub trait BiliPreprocess {
    fn with_bili_preprocess(self) -> Self;
}

impl BiliPreprocess for RequestBuilder {
    fn with_bili_preprocess(self) -> Self {
        self.header(USER_AGENT, CHROME160_UA)
            .header(REFERER, "https://www.bilibili.com/")
            .header(ORIGIN, "https://www.bilibili.com/")
            .header(ACCEPT_LANGUAGE, "zh-CN,zh;q=0.9")
    }
}

impl BiliSimpleClient {
    pub async fn get_json<T: DeserializeOwned>(&self, url: &str) -> Result<T, BiliError> {
        self.execute_json(self.req_c.request(Method::GET, url))
            .await
    }

    pub fn redact_response_body(bytes: &[u8]) -> String {
        // Only structured JSON is included in diagnostics. Unstructured upstream
        // bodies may contain credentials and are omitted rather than guessed at.
        fn redact(value: &mut serde_json::Value) {
            match value {
                serde_json::Value::Object(map) => {
                    for (key, value) in map {
                        let key = key.to_ascii_lowercase().replace(['_', '-'], "");
                        if [
                            "cookie",
                            "token",
                            "password",
                            "tel",
                            "phone",
                            "idcard",
                            "personalid",
                            "sessdata",
                            "csrf",
                            "bili_jct",
                        ]
                        .iter()
                        .any(|s| key.contains(s))
                        {
                            *value = serde_json::Value::String("[REDACTED]".into());
                        } else {
                            redact(value);
                        }
                    }
                }
                serde_json::Value::Array(values) => {
                    for value in values {
                        redact(value);
                    }
                }
                _ => {}
            }
        }
        let Ok(mut value) = serde_json::from_slice::<serde_json::Value>(bytes) else {
            return "[non-JSON response omitted]".into();
        };
        redact(&mut value);
        let mut body = serde_json::to_string(&value).unwrap_or_default();
        if body.chars().count() > MAX_DIAGNOSTIC_BODY_CHARS {
            body = body.chars().take(MAX_DIAGNOSTIC_BODY_CHARS).collect();
            body.push_str("…[truncated]");
        }
        body
    }

    pub async fn execute_json<T: DeserializeOwned>(
        &self,
        builder: RequestBuilder,
    ) -> Result<T, BiliError> {
        let req = builder
            .with_bili_preprocess()
            .timeout(std::time::Duration::from_secs(20))
            .build()?;
        let method = req.method().clone();
        let response = self.execute_transport(req).await?;
        let status = response.status();
        let endpoint = response.url().to_string();
        let content_type = response
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|value| value.to_str().ok())
            .unwrap_or("unknown")
            .to_owned();
        let bytes = response.bytes().await?;
        if !status.is_success() {
            return Err(BiliError::Http {
                status: status.as_u16(),
                status_text: status.canonical_reason().unwrap_or_default().into(),
                method: method.to_string(),
                url: endpoint.clone(),
            });
        }
        match serde_json::from_slice::<serde_json::Value>(&bytes) {
            Ok(value) => {
                serde_path_to_error::deserialize(value).map_err(|error| BiliError::ResponseDecode {
                    status: status.as_u16(),
                    content_type: content_type.clone(),
                    url: endpoint.clone(),
                    body: String::new(),
                    decode_error: format!("invalid response field {}", error.path()),
                })
            }
            Err(error) => Err(BiliError::ResponseDecode {
                status: status.as_u16(),
                content_type,
                url: endpoint,
                body: Self::redact_response_body(&bytes),
                decode_error: error.to_string(),
            }),
        }
    }

    pub async fn execute_transport(&self, req: Request) -> Result<Response, BiliError> {
        self.req_c.execute(req).await.map_err(BiliError::Request)
    }
}
