import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> probe() async {
  final log = File('probe.txt');
  void report(Object? o) =>
      log.writeAsStringSync('$o\n', mode: FileMode.append);
  try {
    report('start');
    final player = Player();
    final native = player.platform as NativePlayer;
    player.stream.error.listen(report);
    player.stream.log.listen((e) => report(e.text));
    final controller = VideoController(player);
    final key = GlobalKey();
    runApp(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: Video(controller: controller, controls: NoVideoControls),
        ),
      ),
    );
    await controller.platform.future;
    report('ready');
    await native.setProperty('ao', 'pcm');
    await native.setProperty('ao-pcm-file', File('audio.wav').absolute.path);
    await native.setProperty('audio-format', 's16');
    await player.open(Media(File('playback.mp4').absolute.path));
    for (final ms in [1000, 4000]) {
      await Future<void>.delayed(const Duration(seconds: 1));
      await player.pause();
      await player.seek(Duration(milliseconds: ms));
      await Future<void>.delayed(const Duration(seconds: 1));
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 0.5);
      final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      report(
        't=${player.state.position} color=${data.getUint32(4 * ((img.height ~/ 2) * img.width + img.width ~/ 2)).toRadixString(16)}',
      );
      img.dispose();
      await player.play();
    }
    await player.dispose();
    report('done');
    exit(0);
  } catch (e, s) {
    report('$e $s');
    exit(1);
  }
}
