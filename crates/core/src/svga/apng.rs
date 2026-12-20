use std::io::Write;

use super::Error;

/// 首帧必须覆盖整个画布。后续帧只写入有变化的最小矩形，保留每一帧的时长。
pub(super) fn write_frame<W: Write>(
    writer: &mut png::Writer<W>,
    previous: &mut Vec<u8>,
    frame: &mut [u8],
    width: usize,
) -> Result<(), Error> {
    if previous.is_empty() {
        previous.extend_from_slice(frame);
        writer.write_image_data(frame)?;
        return Ok(());
    }

    let stride = width * 4;
    let (mut left, mut top, mut right, mut bottom) = (width, frame.len() / stride, 0, 0);
    let rows = frame
        .chunks_exact(stride)
        .zip(previous.chunks_exact(stride));
    for (y, (current, old)) in rows.enumerate() {
        if current == old {
            continue;
        }
        let pixels = current
            .as_chunks::<4>()
            .0
            .iter()
            .zip(old.as_chunks::<4>().0);
        let start = pixels.clone().take_while(|(a, b)| a == b).count();
        let end = width - pixels.rev().take_while(|(a, b)| a == b).count();
        left = left.min(start);
        right = right.max(end);
        top = top.min(y);
        bottom = y + 1;
    }
    if bottom == 0 {
        // 完全相同的帧重写左上角一个像素，避免生成零尺寸帧。
        (left, top, right, bottom) = (0, 0, 1, 1);
    }
    previous.copy_from_slice(frame);
    let row_bytes = (right - left) * 4;
    for row in 0..bottom - top {
        let offset = (top + row) * stride + left * 4;
        frame.copy_within(offset..offset + row_bytes, row * row_bytes);
    }
    writer.reset_frame_position()?;
    writer.set_frame_dimension((right - left) as u32, (bottom - top) as u32)?;
    writer.set_frame_position(left as u32, top as u32)?;
    writer.write_image_data(&frame[..(bottom - top) * row_bytes])?;
    Ok(())
}
