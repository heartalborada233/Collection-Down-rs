pub mod bili;
pub mod downloader;
#[cfg(feature = "gui")]
pub mod preview;
#[cfg(feature = "gui")]
pub mod queue;
pub mod resource;
pub mod settings;
pub mod svga;
pub mod task;
pub mod updates;

// Android 上后台服务也可以在 Flutter 引擎创建前独立使用 HTTPS。
pub(crate) fn http_builder() -> reqwest::ClientBuilder {
    let builder = reqwest::Client::builder();
    #[cfg(target_os = "android")]
    {
        let roots =
            rustls::RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
        let provider = rustls::crypto::aws_lc_rs::default_provider();
        let tls = rustls::ClientConfig::builder_with_provider(provider.into())
            .with_safe_default_protocol_versions()
            .expect("default TLS protocol versions")
            .with_root_certificates(roots)
            .with_no_client_auth();
        return builder.tls_backend_preconfigured(tls);
    }
    #[cfg(not(target_os = "android"))]
    builder
}
