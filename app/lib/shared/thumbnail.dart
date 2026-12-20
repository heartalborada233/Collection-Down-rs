import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/bridge/api.dart' as api;
import '../platforms/windows/motion.dart';

/// Stable buckets keep similar cells on the same on-disk and decoded cache
/// entry. Widths are physical pixels, including the current display scale.
int thumbnailWidth(double logicalWidth, double pixelRatio) {
  final pixels = logicalWidth * pixelRatio;
  for (final width in const [
    64,
    96,
    128,
    160,
    192,
    256,
    320,
    384,
    480,
    640,
    768,
  ]) {
    if (pixels <= width) return width;
  }
  return 960;
}

/// Resolve through Flutter's image cache *before* crossing the native bridge.
/// Even animated or untransformed fallback files expose a single bounded frame.
@immutable
class ThumbnailImage extends ImageProvider<ThumbnailImage> {
  const ThumbnailImage(this.url, this.width);
  final String url;
  final int width;

  @override
  Future<ThumbnailImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    ThumbnailImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(key._frame(decode));

  Future<ImageInfo> _frame(ImageDecoderCallback decode) async {
    final path = await api.thumbnail(url: url, width: width);
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await decode(
      buffer,
      getTargetSize: (w, h) {
        final height = width * 3 ~/ 2;
        if (w <= width && h <= height) return ui.TargetImageSize();
        return w * height >= h * width
            ? ui.TargetImageSize(width: width)
            : ui.TargetImageSize(height: height);
      },
    );
    try {
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } finally {
      codec.dispose();
    }
  }

  @override
  int get hashCode => Object.hash(url, width);

  @override
  bool operator ==(Object other) =>
      other is ThumbnailImage && url == other.url && width == other.width;
}

/// Thumbnails stay still. The preview window handles animation and playback.
/// Only expose two newly decoded covers per frame to the Flutter compositor.
class CoverThumbnail extends StatefulWidget {
  const CoverThumbnail({
    super.key,
    required this.provider,
    required this.fit,
    required this.placeholder,
    this.onAspectRatio,
    this.fadeIn = false,
    this.filterQuality = FilterQuality.high,
  });
  final ImageProvider provider;
  final BoxFit fit;
  final Widget placeholder;
  final ValueChanged<double>? onAspectRatio;
  final bool fadeIn;
  final FilterQuality filterQuality;

  @override
  State<CoverThumbnail> createState() => _CoverThumbnailState();
}

class _CoverThumbnailState extends State<CoverThumbnail> {
  static final _ready = <_CoverThumbnailState>{};
  static bool _scheduled = false;
  late final _scrollContext = DisposableBuildContext(this);
  ImageStream? stream;
  Object? streamKey;
  ThumbnailImage? _requested;
  Timer? _resize;
  ImageInfo? visible, pending;
  bool fade = false;
  late final ImageStreamListener listener = ImageStreamListener(
    _decoded,
    onError: (_, _) => _stop(),
  );

  void _stop() {
    stream?.removeListener(listener);
    stream = null;
  }

  static void _schedule() {
    if (_scheduled || _ready.isEmpty) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      for (var i = 0; i < 2 && _ready.isNotEmpty; i++) {
        final cover = _ready.first;
        _ready.remove(cover);
        cover._display();
      }
      _schedule();
    });
  }

  void _decoded(ImageInfo frame, bool synchronous) {
    _stop();
    fade = widget.fadeIn && !synchronous && visible == null;
    pending?.dispose();
    pending = frame;
    _ready.add(this);
    _schedule();
  }

  void _display() {
    final image = pending!.image;
    widget.onAspectRatio?.call(image.width / image.height);
    setState(() {
      visible?.dispose();
      visible = pending;
      pending = null;
    });
  }

  void _clear({bool keepVisible = false}) {
    _ready.remove(this);
    _stop();
    pending?.dispose();
    pending = null;
    if (!keepVisible) {
      visible?.dispose();
      visible = null;
    }
  }

  void _resolve({bool settled = false}) {
    _resize?.cancel();
    final old = _requested;
    final requested = widget.provider;
    final sameImage =
        old != null && requested is ThumbnailImage && old.url == requested.url;
    if (sameImage) {
      if (old.width >= requested.width) return;
      // While the navigation pane or window is moving, retain the current
      // frame and fetch at most the final, sharper variant.
      if (!settled) {
        _resize = Timer(
          const Duration(milliseconds: 250),
          () => _resolve(settled: true),
        );
        return;
      }
    }
    final next = ScrollAwareImageProvider(
      context: _scrollContext,
      imageProvider: widget.provider,
    ).resolve(createLocalImageConfiguration(context));
    if (streamKey == next.key) return;
    _clear(keepVisible: sameImage);
    streamKey = next.key;
    _requested = requested is ThumbnailImage ? requested : null;
    stream = next;
    next.addListener(listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(CoverThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) _resolve();
  }

  @override
  void dispose() {
    _resize?.cancel();
    _scrollContext.dispose();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = visible;
    if (frame == null) return widget.placeholder;
    final image = RawImage(
      image: frame.image,
      scale: frame.scale,
      width: double.infinity,
      height: double.infinity,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
    );
    if (!fade || MediaQuery.disableAnimationsOf(context)) return image;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: WindowsMotion.feedback,
      curve: WindowsMotion.enter,
      builder: (_, t, child) => Opacity(opacity: t, child: child),
      child: image,
    );
  }
}
