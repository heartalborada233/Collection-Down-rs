// Runs with the Flutter SDK's Dart CLI outside the application under test.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

void require(bool condition, String reason) {
  if (!condition) throw StateError(reason);
}

void checkTone(File file) {
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  int u16(int p) => data.getUint16(p, Endian.little);
  int u32(int p) => data.getUint32(p, Endian.little);
  String tag(int p) => String.fromCharCodes(bytes, p, p + 4);
  require(tag(0) == 'RIFF' && tag(8) == 'WAVE', 'Invalid WAVE');
  int rate = 0, channels = 0;
  for (var p = 12; p + 8 <= bytes.length;) {
    final count = u32(p + 4);
    final start = p + 8;
    if (tag(p) == 'fmt ') {
      channels = u16(start + 2);
      rate = u32(start + 4);
      final format = u16(start);
      require(
        (format == 1 || (format == 0xfffe && u16(start + 24) == 1)) &&
            u16(start + 14) == 16 &&
            channels > 0 &&
            rate >= 8000,
        'Expected PCM16',
      );
    } else if (tag(p) == 'data') {
      // Measure 250 ms of the first channel. A pure tone concentrates its
      // energy at 440 Hz. Silence, noise and other tones must all fail.
      final n = rate ~/ 4;
      require(
        n > 0 &&
            count >= n * channels * 2 &&
            bytes.length >= start + n * channels * 2,
        'Short audio',
      );
      double power = 0, re = 0, im = 0;
      for (int i = 0; i < n; i++) {
        final sample =
            data.getInt16(start + i * channels * 2, Endian.little) / 32768;
        final phase = 2 * math.pi * 440 * i / rate;
        power += sample * sample;
        re += sample * math.cos(phase);
        im += sample * math.sin(phase);
      }
      final rms = math.sqrt(power / n);
      final ratio = 2 * (re * re + im * im) / (power * n);
      print('${file.path}: ${rate}Hz, RMS=$rms, 440Hz energy=$ratio');
      require(rms > 0.005 && ratio > 0.65, 'Expected a non-silent 440 Hz tone');
      return;
    }
    p = start + count + count % 2;
  }
  throw StateError('Missing audio samples');
}

void main(List<String> args) {
  final dir = args.single;
  final log = File('$dir/frames.txt').readAsLinesSync();
  final renderer = File('$dir/stdout.txt').readAsStringSync();
  require(log.last == 'complete', 'Incomplete playback check');
  for (final mode in ['d3d11', 'software']) {
    final label = mode == 'd3d11' ? 'D3D11' : 'S/W';
    require(
      renderer.contains('VideoOutput: Using $label rendering.'),
      'Missing $label output',
    );
    final frames = log
        .where((s) => s.startsWith('$mode ') && !s.contains('hwdec='))
        .toList();
    require(frames.length == 2, 'Expected two frames for $mode');
    var previousWidth = 0;
    for (final i in [0, 1]) {
      final parts = frames[i].split(' ');
      final width = int.parse(parts[2]);
      require(
        parts[1] == (i == 0 ? '1' : '4') &&
            width >= 64 &&
            int.parse(parts[3]) >= 36 &&
            width != previousWidth,
        'Wrong size or timestamp: ${frames[i]}',
      );
      previousWidth = width;
      final rgba = int.parse(parts[4], radix: 16);
      final r = rgba >> 24, g = (rgba >> 16) & 255, b = (rgba >> 8) & 255;
      require(
        (rgba & 255) > 240 &&
            g < 60 &&
            (i == 0 ? r > 190 && b < 60 : b > 190 && r < 60),
        'Unexpected frame: ${frames[i]}',
      );
    }
    checkTone(File('$dir/$mode.wav'));
  }
}
