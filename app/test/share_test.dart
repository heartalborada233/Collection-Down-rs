import 'dart:io';
import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/share.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxing2/qrcode.dart';

import 'ui_test.dart' show prefs;
import 'flow_test.dart' show Fixture;

const collection =
    'https://www.bilibili.com/h5/mall/digital-card/home?navhide=1&act_id=110542';
const suit = 'https://www.bilibili.com/h5/mall/suit/detail?navhide=1&id=67861';

Future<Uint8List> codeImage(String code) async {
  final matrix = Encoder.encode(code, ErrorCorrectionLevel.m).matrix!;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const scale = 6.0;
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  final brush = ui.Paint()..color = const ui.Color(0xff000000);
  for (int y = 0; y < matrix.height; y++) {
    for (int x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) != 1) continue;
      canvas.drawRect(
        ui.Rect.fromLTWH(32 + x * scale, 36 + y * scale, scale, scale),
        brush,
      );
    }
  }
  final picture = recorder.endRecording();
  final frame = await picture.toImage(480, 420);
  picture.dispose();
  final data = await frame.toByteData(format: ui.ImageByteFormat.png);
  frame.dispose();
  return Uint8List.sublistView(data!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => RustLib.initMock(api: Fixture()));

  test(
    'Share targets allow only official catalog routes and positive u64 IDs',
    () async {
      expect(await resolveShare(collection), (1, '110542'));
      expect(await resolveShare(suit), (2, '67861'));
      for (final input in [
        'file:///tmp/image',
        'javascript:alert(0)',
        '110542',
        collection.replaceFirst('www.bilibili.com', 'bilibili.com.invalid'),
        collection.replaceFirst('www.', 'user@www.'),
        suit.replaceFirst('67861', '-2'),
        suit.replaceFirst('67861', '18446744073709551616'),
        suit.replaceFirst('suit', 'fake'),
        'https://b23.tv/a/b',
      ]) {
        expect(await resolveShare(input), isNull, reason: input);
      }
    },
  );

  test('Local QR screenshot decoding, dropping a file and reading a clipboard image', () async {
    final dir = await Directory.systemTemp.createTemp('collection-share-');
    final file = File('${dir.path}/分享二维码.png');
    addTearDown(() async {
      if (await file.exists()) await file.delete();
      await dir.delete();
    });
    final png = await codeImage(collection);
    expect(await decodeShare(await codeImage(suit)), suit);
    await file.writeAsBytes(png);
    final m = AppModel(prefs());
    final reader = WindowsShareReader(m);
    addTearDown(m.dispose);
    addTearDown(reader.dispose);
    await reader.drop(file.path);
    expect(m.mode, 1);
    expect(m.target?.id, '110542');
    expect(m.detail, isTrue);
    m.back();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(platform, (call) async {
      expect(call.method, 'clipboardImage');
      return png;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
    await reader.paste();
    expect(m.detail, isTrue);
    expect(m.target?.id, '110542');
    expect(reader.reading, isFalse);
    m.back();
    await file.writeAsBytes(await codeImage('https://example.org/other'));
    await reader.drop(file.path);
    expect(m.detail, isFalse);
    expect(m.messageError, isTrue);
    expect(m.message, contains('分享二维码'));
  });
}
