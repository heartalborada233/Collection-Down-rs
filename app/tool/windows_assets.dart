// Keep the shared Flutter bundle intact for Android. Only the Windows
// install copy needs the Windows icon font. Use the same codec as Flutter.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:standard_message_codec/standard_message_codec.dart';

void main(List<String> arguments) {
  final directory = Directory(arguments.single);
  File asset(String path) => File('${directory.path}/$path');
  const keep = 'packages/fluent_ui/fonts/SegoeIcons.ttf';
  const unused = {
    'fonts/MaterialIcons-Regular.otf',
    'packages/fluent_ui/fonts/FluentIcons.ttf',
    // The native media_kit backend uses mpv, never the web HLS shim.
    'packages/media_kit/assets/web/hls1.4.10.js',
    // Both Material libraries select InkSparkle only on Android.
    'packages/material_ui/shaders/ink_sparkle.frag',
    'shaders/ink_sparkle.frag',
  };
  final fonts = asset('FontManifest.json');
  final items = jsonDecode(fonts.readAsStringSync()) as List<dynamic>;
  final binaries = asset('AssetManifest.bin');
  const codec = StandardMessageCodec();
  final assets = codec.decodeMessage(
    ByteData.sublistView(binaries.readAsBytesSync()),
  ) as Map<Object?, Object?>;
  if (!asset(keep).existsSync() || !assets.containsKey(keep)) {
    throw StateError('Windows bundle is missing the Segoe icon font.');
  }
  items.removeWhere(
    (item) => (item['fonts'] as List<dynamic>).every(
      (font) => unused.contains(font['asset']),
    ),
  );
  assets.removeWhere((key, _) => unused.contains(key));
  final data = codec.encodeMessage(assets)!;
  fonts.writeAsStringSync(jsonEncode(items));
  binaries.writeAsBytesSync(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  for (final path in unused) {
    final file = asset(path);
    if (file.existsSync()) file.deleteSync();
  }
}
