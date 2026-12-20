use super::{DownloadError, DownloadProgress, RenderProgress};
use std::{
    io::{BufWriter, ErrorKind, Write},
    path::Path,
};
use tokio::sync::{Semaphore, oneshot, watch};

// 位图解码、绘制和 PNG 压缩都在阻塞线程完成。限制同时驻留的画布和图片集数量。
static RENDERERS: Semaphore = Semaphore::const_new(2);

/// 同一目录下的播放和拖动图标共用一份说明，不覆盖用户已有的文件。
pub(super) async fn lottie_note(destination: &Path) -> Result<(), DownloadError> {
    use tokio::io::AsyncWriteExt;
    let note = destination.with_file_name("readme.txt");
    match tokio::fs::File::create_new(&note).await {
        Ok(mut file) => {
            let text =
                "此目录中的 JSON 文件是播放图标的 Lottie 动画，可用支持 Lottie 的工具打开。\r\n";
            file.write_all(text.as_bytes())
                .await
                .map_err(|e| DownloadError::io(&note, e))?;
            file.flush().await.map_err(|e| DownloadError::io(&note, e))
        }
        Err(e) if e.kind() == ErrorKind::AlreadyExists => Ok(()),
        Err(e) => Err(DownloadError::io(note, e)),
    }
}

pub(super) async fn svga(
    source: &Path,
    destination: &Path,
    overwrite: bool,
    progress: Option<watch::Sender<DownloadProgress>>,
) -> Result<(), DownloadError> {
    let slot = RENDERERS
        .acquire()
        .await
        .map_err(|_| DownloadError::SemaphoreClosed)?;
    let source = source.to_owned();
    let destination = destination.to_owned();
    // 外层任务被取消后，阻塞线程在下一帧停止并丢弃临时输出。
    let (cancelled, _receiver) = oneshot::channel::<()>();
    tokio::task::spawn_blocking(move || {
        let _slot = slot;
        let input = std::fs::read(&source).map_err(|e| DownloadError::io(&source, e))?;
        let dir = destination
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or(Path::new("."));
        let mut output =
            tempfile::NamedTempFile::new_in(dir).map_err(|e| DownloadError::io(dir, e))?;
        {
            let mut writer = BufWriter::new(output.as_file_mut());
            crate::svga::render_with_progress(&input, &mut writer, |written, total| {
                if let Some(tx) = &progress {
                    tx.send_modify(|p| p.render = Some(RenderProgress { written, total }));
                }
                !cancelled.is_closed()
            })?;
            writer
                .flush()
                .map_err(|e| DownloadError::io(&destination, e))?;
        }
        if cancelled.is_closed() {
            return Err(crate::svga::Error::Cancelled.into());
        }
        let result = if overwrite {
            output.persist(&destination)
        } else {
            output.persist_noclobber(&destination)
        };
        result.map(|_| ()).map_err(|e| {
            if e.error.kind() == ErrorKind::AlreadyExists {
                DownloadError::AlreadyExists(destination)
            } else {
                DownloadError::io(destination, e.error)
            }
        })
    })
    .await?
}
