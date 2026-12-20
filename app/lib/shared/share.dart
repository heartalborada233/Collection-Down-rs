import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:zxing2/qrcode.dart';

import '../core/model.dart';

final shareProvider = ChangeNotifierProvider(
  (ref) => ShareReader(ref.read(appProvider)),
);

/// Only accept the two kinds of links the catalog knows. No QR code can
/// launch a browser, execute a command or choose the catalog's network host.
(int, String)? shareTarget(Uri url) {
  if (!{'http', 'https'}.contains(url.scheme) ||
      url.userInfo.isNotEmpty ||
      url.hasPort ||
      !{
        'bilibili.com',
        'www.bilibili.com',
        'm.bilibili.com',
      }.contains(url.host)) {
    return null;
  }
  final path = url.path.replaceFirst(RegExp(r'/+$'), '');
  final mode = switch (path) {
    '/h5/mall/digital-card/home' => 1,
    '/h5/mall/suit/detail' => 2,
    _ => 0,
  };
  if (mode == 0) return null;
  final id = url.queryParameters[mode == 1 ? 'act_id' : 'id'] ?? '';
  if (!RegExp(r'^[0-9]{1,20}$').hasMatch(id)) return null;
  final n = BigInt.parse(id);
  if (n == BigInt.zero || n.bitLength > 64) return null;
  return (mode, n.toString());
}

Future<(int, String)?> resolveShare(String text) async {
  final url = Uri.tryParse(text.trim());
  if (url == null) return null;
  if (url.host != 'b23.tv') return shareTarget(url);
  if (!{'http', 'https'}.contains(url.scheme) ||
      url.hasPort ||
      url.userInfo.isNotEmpty ||
      !RegExp(r'^/[A-Za-z0-9_-]{1,64}$').hasMatch(url.path)) {
    return null;
  }
  // Resolve an official short code once. Never follow an arbitrary redirect.
  const timeout = Duration(seconds: 8);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client
        .getUrl(Uri.https('b23.tv', url.path))
        .timeout(timeout);
    request.followRedirects = false;
    final response = await request.close().timeout(timeout);
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (!response.isRedirect || location == null) return null;
    return shareTarget(url.resolve(location));
  } finally {
    client.close(force: true);
  }
}

String? _decode((int, int, ByteData) frame) {
  final (width, height, rgba) = frame;
  // RGBLuminanceSource weights red and blue equally.
  final pixels = Int32List.view(
    rgba.buffer,
    rgba.offsetInBytes,
    width * height,
  );
  final source = RGBLuminanceSource(width, height, pixels);
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  try {
    return QRCodeReader()
        .decode(BinaryBitmap(HybridBinarizer(source)), hints: hints)
        .text;
  } on ReaderException {
    return null;
  }
}

const _maxBytes = 40 * 1024 * 1024;

Future<String?> decodeShare(Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > _maxBytes) {
    throw const FormatException('请使用不超过 40 MB 的图片。');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? image;
  ui.Codec? codec;
  ui.Image? frame;
  try {
    image = await ui.ImageDescriptor.encoded(buffer);
    if (image.width * image.height > 40000000) {
      throw const FormatException('图片分辨率过高，请裁剪至二维码附近再试。');
    }
    final scale = math.min(1.0, 2048 / math.max(image.width, image.height));
    codec = await image.instantiateCodec(
      targetWidth: math.max(1, (image.width * scale).round()),
      targetHeight: math.max(1, (image.height * scale).round()),
    );
    frame = (await codec.getNextFrame()).image;
    final pixels = await frame.toByteData();
    if (pixels == null) return null;
    return await compute(_decode, (frame.width, frame.height, pixels));
  } finally {
    frame?.dispose();
    codec?.dispose();
    image?.dispose();
    buffer.dispose();
  }
}

typedef WindowsShareReader = ShareReader;

class ShareReader extends ChangeNotifier {
  ShareReader(this.model);
  final AppModel model;
  bool reading = false, _closed = false;

  Future<void> choose() => _read(() async {
    final image = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '二维码图片',
          uniformTypeIdentifiers: ['public.image'],
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
        ),
      ],
    );
    return image == null ? null : _file(image);
  });

  Future<void> drop(String path) => _read(() => _file(XFile(path)));

  Future<void> paste() => _read(() async {
    final bytes = await platform.invokeMethod<Uint8List>('clipboardImage');
    return bytes;
  });

  Future<Uint8List> _file(XFile image) async {
    if (await image.length() > _maxBytes) {
      throw const FormatException('请使用不超过 40 MB 的图片。');
    }
    return image.readAsBytes();
  }

  Future<void> _read(Future<Uint8List?> Function() source) async {
    if (_closed || reading || model.tab != 0 || model.detail || model.busy) {
      return;
    }
    reading = true;
    final revision = model.searchRevision;
    final query = model.query.text;
    bool current() =>
        !_closed &&
        model.tab == 0 &&
        !model.detail &&
        !model.busy &&
        revision == model.searchRevision &&
        query == model.query.text;
    notifyListeners();
    try {
      final bytes = await source();
      if (bytes == null || !current()) return;
      final code = await decodeShare(bytes);
      if (!current()) return;
      if (code == null) throw const FormatException('未找到二维码，请选择清晰完整的分享图片。');
      final target = await resolveShare(code);
      if (!current()) return;
      if (target == null) throw const FormatException('请使用哔哩哔哩收藏集或装扮的分享二维码。');
      model.changeMode(target.$1, text: target.$2, submit: true);
    } on FormatException catch (e) {
      if (current()) model.tell(e.message, failed: true);
    } on SocketException {
      if (current()) model.tell('无法解析分享短链接，请检查网络后重试。', failed: true);
    } catch (_) {
      if (current()) model.tell('无法识别二维码，请检查图片后重试。', failed: true);
    } finally {
      reading = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
