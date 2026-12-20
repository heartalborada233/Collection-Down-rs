// Regenerate the launcher icons with "flutter test tool/icons_test.dart".
import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';

import 'package:collection_down/shared/brand.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> icon(int size) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  const CollectionMark().paint(canvas, Size.square(size.toDouble()));
  final picture = recorder.endRecording();
  final img = await picture.toImage(size, size);
  picture.dispose();
  final bytes = await img.toByteData(format: ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  test('Render launcher sizes', () async {
    if (!const bool.fromEnvironment('WINDOWS_ICONS_ONLY')) {
      for (final entry in {
        'mdpi': 48,
        'hdpi': 72,
        'xhdpi': 96,
        'xxhdpi': 144,
        'xxxhdpi': 192,
      }.entries) {
        File('android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png')
            .writeAsBytesSync(await icon(entry.value));
      }
    }
    const sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256];
    final master = PictureRecorder();
    const WindowsMark().paint(Canvas(master), const Size.square(1024));
    final vector = master.endRecording();
    final sampled = await vector.toImage(1024, 1024);
    vector.dispose();
    final header = ByteData(6 + 16 * sizes.length);
    header.setUint16(2, 1, Endian.little);
    header.setUint16(4, sizes.length, Endian.little);
    final payload = BytesBuilder();
    for (int i = 0; i < sizes.length; i++) {
      final start = 6 + 16 * i;
      final recorder = PictureRecorder();
      final size = sizes[i];
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        sampled,
        const Rect.fromLTWH(0, 0, 1024, 1024),
        Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final frame = await picture.toImage(size, size);
      picture.dispose();
      final png = await frame.toByteData(format: ImageByteFormat.png);
      frame.dispose();
      final data = png!.buffer.asUint8List(
        png.offsetInBytes,
        png.lengthInBytes,
      );
      header.setUint8(start, sizes[i] % 256);
      header.setUint8(start + 1, sizes[i] % 256);
      header.setUint16(start + 4, 1, Endian.little);
      header.setUint16(start + 6, 32, Endian.little);
      header.setUint32(start + 8, data.length, Endian.little);
      header.setUint32(
        start + 12,
        header.lengthInBytes + payload.length,
        Endian.little,
      );
      payload.add(data);
    }
    sampled.dispose();
    File('windows/runner/resources/app_icon.ico').writeAsBytesSync([
      ...header.buffer.asUint8List(),
      ...payload.takeBytes(),
    ]);
  });
}
