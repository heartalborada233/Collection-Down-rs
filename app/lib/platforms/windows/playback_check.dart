import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/bridge/api.dart' show PreviewView;
import '../../features/video_sources.dart';

/// Opt-in diagnostic for the packaged executable. Run in an empty scratch
/// directory containing the known sample. Never open the download database.
Future<Never> checkWindowsPlayback() async {
  final sample = File('playback.mp4').absolute;
  final log = File('frames.txt');
  void record(Object value) =>
      log.writeAsStringSync('$value\n', mode: FileMode.append);

  if (!sample.existsSync() || log.existsSync()) exit(2);
  FlutterError.onError = (details) {
    record(details);
    exit(1);
  };
  try {
    for (final mode in ['d3d11', 'software']) {
      final audio = File('$mode.wav').absolute;
      if (audio.existsSync()) throw StateError('Expected a clean directory');
      final player = Player();
      final native = player.platform as NativePlayer;
      final controller = VideoController(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: mode == 'd3d11',
          hwdec: mode == 'd3d11' ? 'auto' : 'no',
        ),
      );
      final key = GlobalKey();
      final width = ValueNotifier<double>(640);
      runApp(
        MaterialApp(
          home: Center(
            child: ValueListenableBuilder<double>(
              valueListenable: width,
              builder: (_, value, child) =>
                  SizedBox(width: value, height: value * 9 / 16, child: child),
              child: RepaintBoundary(
                key: key,
                child: Video(controller: controller, controls: NoVideoControls),
              ),
            ),
          ),
        ),
      );
      await controller.platform.future;
      // The hosted machines have no guaranteed audio endpoint. Capture
      // decoded samples from this player rather than using a null sink.
      await native.setProperty('ao', 'pcm');
      await native.setProperty('ao-pcm-file', audio.path);
      await native.setProperty('audio-format', 's16');
      final sources = VideoSources(
        PreviewView(location: sample.path, mirrors: const [], agent: ''),
      );
      await player.open(await sources.next());
      await Future<void>.delayed(const Duration(seconds: 1));
      await player.pause();
      record('$mode hwdec=${await native.getProperty("hwdec-current")}');
      for (final second in [1, 4]) {
        await player.seek(Duration(seconds: second));
        width.value = second == 1 ? 640 : 480;
        await Future<void>.delayed(const Duration(milliseconds: 850));
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 0.5);
        try {
          final rgba = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final offset =
              4 * ((image.height ~/ 2) * image.width + image.width ~/ 2);
          final color = rgba
              .getUint32(offset)
              .toRadixString(16)
              .padLeft(8, '0');
          record('$mode $second ${image.width} ${image.height} $color');
        } finally {
          image.dispose();
        }
      }
      runApp(const SizedBox.shrink());
      await WidgetsBinding.instance.endOfFrame;
      await player.dispose();
      width.dispose();
    }
    record('complete');
    exit(0);
  } catch (error, stack) {
    record('$error\n$stack');
    exit(1);
  }
}
