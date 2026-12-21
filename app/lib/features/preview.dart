import 'dart:async';
import 'dart:io';
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:lottie/lottie.dart';

import '../core/bridge/api.dart' as api;
import '../core/model.dart';
import 'video_sources.dart';
import '../platforms/controls.dart';
import '../platforms/ios/views.dart' show IosPreviewWindow;
import '../platforms/ios/video.dart';
import '../platforms/macos/views.dart' show MacPreviewWindow;
import '../platforms/windows/preview.dart' as desktop;
import '../platforms/windows/dialog.dart';
import '../platforms/windows/motion.dart';
import '../platforms/windows/controls.dart' show Waiting;
import '../shared/components.dart' show windows, Notice;

const previewTypes = {
  '.png',
  '.apng',
  '.webp',
  '.jpg',
  '.jpeg',
  '.gif',
  '.bmp',
  '.mp4',
  '.mov',
  '.webm',
  '.m4v',
  '.json',
};

/// media_kit creates a new Video on its fullscreen route. Apply the insets
/// inside the controls builder so both routes track rotation and system UI.
class MobileVideoControls extends StatelessWidget {
  const MobileVideoControls({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final view = MediaQuery.viewPaddingOf(context);
    final gestures = MediaQuery.systemGestureInsetsOf(context);
    // Apply insets to the bars only. The dimming layer and video stay edge-to-edge.
    final left = max(view.left + 16, gestures.left + 8);
    final right = max(view.right + 16, gestures.right + 8);
    final bottom = max(view.bottom, gestures.bottom);
    final seek = EdgeInsets.fromLTRB(left, 0, right, bottom);
    MaterialVideoControlsThemeData theme(MaterialVideoControlsThemeData base) =>
        base.copyWith(
          seekBarMargin: seek,
          seekBarAlignment: Alignment.center,
          seekBarContainerHeight: 40,
          bottomButtonBarMargin: EdgeInsets.fromLTRB(
            left,
            0,
            right - 8,
            bottom + 32,
          ),
        );
    return MediaQuery.removePadding(
      context: context,
      removeLeft: true,
      removeRight: true,
      removeBottom: true,
      child: MaterialVideoControlsTheme(
        key: ValueKey(seek),
        normal: theme(kDefaultMaterialVideoControlsThemeData),
        fullscreen: theme(kDefaultMaterialVideoControlsThemeDataFullscreen),
        child: child,
      ),
    );
  }
}

Widget _mobileControls(VideoState state) =>
    MobileVideoControls(child: MaterialVideoControls(state));

const videoTypes = {'.mp4', '.mov', '.webm', '.m4v'};

Future<void> showPreview(
  BuildContext c,
  int version,
  AssetView asset, {
  ResourceView? resource,
}) {
  final siblings = resource?.assets;
  final index = siblings?.indexOf(asset) ?? -1;
  final gallery =
      windows(c) && siblings != null && siblings.length > 1 && index >= 0;
  return _present(
    c,
    gallery
        ? _GalleryViewer(
            version: version,
            assets: siblings,
            initialIndex: index,
          )
        : _Viewer(version: version, asset: asset, name: asset.relative),
    aspectRatio: resource != null && resource.width > 0 && resource.height > 0
        ? resource.width / resource.height
        : null,
  );
}

Future<void> showLocal(BuildContext c, TaskView task) {
  return _present(
    c,
    _Viewer(
      name: task.relative,
      local: task.uri.isEmpty ? task.path : task.uri,
    ),
  );
}

Future<void> _present(BuildContext c, Widget view, {double? aspectRatio}) {
  if (windows(c)) {
    return showWindowsDialog<void>(
      context: c,
      barrierDismissible: true,
      builder: (_) =>
          desktop.PreviewSurface(aspectRatio: aspectRatio, child: view),
    );
  }
  final isApple = appleDesktop(c) || applePhone(c);
  final isBreeze = breeze(c);
  final reduced = MediaQuery.disableAnimationsOf(c);
  return Navigator.of(c, rootNavigator: true).push<void>(
    PageRouteBuilder(
      pageBuilder: (_, _, _) => view,
      transitionDuration: reduced
          ? Duration.zero
          : isApple
          ? const Duration(milliseconds: 240)
          : isBreeze
          ? const Duration(milliseconds: 160)
          : const Duration(milliseconds: 250),
      reverseTransitionDuration: reduced
          ? Duration.zero
          : isApple
          ? const Duration(milliseconds: 200)
          : isBreeze
          ? const Duration(milliseconds: 130)
          : const Duration(milliseconds: 180),
      transitionsBuilder: (_, a, _, child) {
        final curve = CurvedAnimation(
          parent: a,
          curve: isApple || isBreeze
              ? Curves.easeOutCubic
              : const Cubic(0.05, 0.7, 0.1, 1.0),
          reverseCurve: isApple || isBreeze
              ? Curves.easeInCubic
              : const Cubic(0.3, 0.0, 0.8, 0.15),
        );
        final beginScale = isApple
            ? 0.94
            : isBreeze
            ? 0.97
            : 0.95;
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: beginScale, end: 1.0).animate(curve),
            child: child,
          ),
        );
      },
    ),
  );
}

class _GalleryViewer extends StatefulWidget {
  const _GalleryViewer({
    required this.version,
    required this.assets,
    required this.initialIndex,
  });
  final int version;
  final List<AssetView> assets;
  final int initialIndex;

  @override
  State<_GalleryViewer> createState() => _GalleryViewerState();
}

class _GalleryViewerState extends State<_GalleryViewer> {
  late int index = widget.initialIndex;

  void _step(int delta) {
    setState(() => index = (index + delta) % widget.assets.length);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.assets[index];
    return _Viewer(
      key: ValueKey((current.relative, index)),
      version: widget.version,
      asset: current,
      name: current.relative,
      counter: '${index + 1} / ${widget.assets.length}',
      onPrev: () => _step(-1),
      onNext: () => _step(1),
    );
  }
}

class _Viewer extends StatefulWidget {
  const _Viewer({
    super.key,
    required this.name,
    this.asset,
    this.version,
    this.local,
    this.counter,
    this.onPrev,
    this.onNext,
  });
  final int? version;
  final AssetView? asset;
  final String? local;
  final String name;
  final String? counter;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  static int _tokenCounter = 0;
  final token = ++_tokenCounter;
  api.PreviewView? nativeVideo;
  Player? player;
  VideoController? controller;
  StreamSubscription<String>? errors;
  File? temporary;
  String? path, error;
  bool animated = false, playing = true, recovering = false;
  bool retryPending = false, multiFrame = false;
  final transform = TransformationController();
  late final VideoSources sources;
  String get ext => p.extension(widget.name).toLowerCase();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    errors?.cancel();
    transform.dispose();
    final file = temporary;
    unawaited(
      () async {
        await player?.dispose();
        if (animated) await api.closeAnimation(token: token);
        if (file != null && await file.exists()) await file.delete();
      }().catchError((Object _) {}),
    );
    super.dispose();
  }

  Future<api.PreviewView> network(bool refresh) => api.getPreview(
    version: widget.version!,
    index: widget.asset!.index,
    refresh: refresh,
  );
  Future<void> load() async {
    try {
      if (!previewTypes.contains(ext)) throw Exception('暂不支持此格式的预览，可下载后打开');
      var local = widget.local;
      if (local == null && Platform.isAndroid) {
        // This also finds files after the user cleared their queue history.
        local = await platform.invokeMethod<String>('find', {
          'relative': widget.name,
          'tree': (await api.getSettings()).tree,
        });
      }
      if (!mounted) return;
      var view = local == null
          ? await network(false)
          : api.PreviewView(location: local, mirrors: const [], agent: '');
      // media_kit can open a content URI as a descriptor, without copying
      // a potentially large video into the app cache.
      if (!videoTypes.contains(ext) && view.location.startsWith('content://')) {
        try {
          final file = await platform.invokeMethod<String>('local', {
            'uri': view.location,
            'extension': ext,
          });
          temporary = File(file!);
          if (!mounted) {
            await temporary!.delete();
            return;
          }
          view = api.PreviewView(location: file, mirrors: const [], agent: '');
        } catch (e) {
          if (widget.local != null) rethrow;
          view = await network(true);
        }
      }
      if (!mounted) return;
      if (videoTypes.contains(ext)) {
        if (Platform.isIOS && ext != '.webm') {
          setState(() => nativeVideo = view);
        } else {
          await openMediaKit(view);
        }
      } else {
        if (ext == '.png' || ext == '.apng') {
          animated = await api.openAnimation(path: view.location, token: token);
          if (!mounted && animated) {
            await api.closeAnimation(token: token);
            return;
          }
        }
        if (mounted) setState(() => path = view.location);
      }
    } catch (e) {
      if (mounted) setState(() => error = readable(e));
    }
  }

  Future<void> openMediaKit(api.PreviewView view) async {
    if (!mounted || player != null) return;
    try {
      nativeVideo = null;
      final client = Player();
      player = client;
      controller = VideoController(
        client,
        configuration: Platform.isAndroid
            ? const VideoControllerConfiguration(
                vo: 'mediacodec_embed',
                hwdec: 'mediacodec',
              )
            : const VideoControllerConfiguration(),
      );
      // The Windows renderer must have a real texture before attempting URLs.
      // Failure to initialize it cannot be fixed by trying a mirror.
      setState(() {});
      if (Platform.isWindows) {
        await controller!.platform.future.timeout(const Duration(seconds: 15));
        if (!mounted) return;
      }
      sources = VideoSources(
        view,
        refresh: widget.local == null ? () => network(true) : null,
      );
      errors = client.stream.error.listen((message) {
        // libmpv can continue rendering video without an audio output.
        if (Platform.isIOS &&
            message.contains('Could not open/initialize audio device')) {
          return;
        }
        if (mounted && error == null) unawaited(playNext());
      });
      await playNext();
    } catch (e) {
      if (mounted) setState(() => error = readable(e));
    }
  }

  Future<void> playNext() async {
    if (!mounted) return;
    if (recovering) {
      retryPending = true;
      return;
    }
    recovering = true;
    try {
      do {
        retryPending = false;
        final media = await sources.next();
        if (!mounted) return;
        try {
          await player!.open(media);
        } catch (_) {
          retryPending = true;
        }
      } while (mounted && retryPending);
    } catch (e) {
      if (mounted) setState(() => error = readable(e));
    } finally {
      recovering = false;
    }
  }

  Widget content() {
    final win = windows(context);
    if (win && error != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Notice(error!, error: true),
        ),
      );
    }
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error!, style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    final native = nativeVideo;
    if (native != null) {
      return IosVideo(native, onFailed: () => openMediaKit(native));
    }
    if (controller != null) {
      return win
          ? Video(
              controller: controller!,
              controls: (_) => desktop.VideoControls(player!),
            )
          : Video(
              controller: controller!,
              controls:
                  applePhone(context) ||
                      Theme.of(context).platform == TargetPlatform.android
                  ? _mobileControls
                  : AdaptiveVideoControls,
            );
    }
    if (path == null) {
      if (win) return const Center(child: Waiting('正在加载预览…'));
      if (applePhone(context)) {
        return const Center(
          child: cu.CupertinoActivityIndicator(radius: 14, color: Colors.white),
        );
      }
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final file = File(path!);
    Widget fallback() => win
        ? const Center(child: Notice('无法解码此媒体', error: true))
        : const Center(
            child: Text('无法解码此媒体', style: TextStyle(color: Colors.white)),
          );
    final body = animated
        ? _AnimatedPng(token: token, playing: playing)
        : ext == '.json'
        ? Lottie.file(
            file,
            fit: BoxFit.contain,
            animate: playing,
            errorBuilder: (_, _, _) => fallback(),
          )
        : TickerMode(
            enabled: playing,
            child: Image.file(
              file,
              fit: BoxFit.contain,
              filterQuality: win ? FilterQuality.high : FilterQuality.medium,
              frameBuilder: (context, child, frame, sync) {
                if (!multiFrame && frame != null && frame > 0) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !multiFrame) {
                      setState(() => multiFrame = true);
                    }
                  });
                }
                if (!win || sync || MediaQuery.disableAnimationsOf(context)) {
                  return child;
                }
                return AnimatedOpacity(
                  duration: WindowsMotion.feedback,
                  curve: WindowsMotion.enter,
                  opacity: frame == null ? 0 : 1,
                  child: child,
                );
              },
              errorBuilder: (_, _, _) => fallback(),
            ),
          );
    final viewer = InteractiveViewer(
      transformationController: transform,
      maxScale: 10,
      minScale: .5,
      child: SizedBox.expand(child: body),
    );
    if (win) return viewer;
    return GestureDetector(
      onDoubleTap: () => transform.value = Matrix4.identity(),
      child: viewer,
    );
  }

  @override
  Widget build(BuildContext c) {
    if (windows(c)) {
      final image = controller == null && error == null && path != null;
      return desktop.PreviewWindow(
        name: p.basename(widget.name),
        counter: widget.counter,
        onPrev: widget.onPrev,
        onNext: widget.onNext,
        transform: transform,
        playing: playing,
        zoomable: image,
        toggle: image && (animated || multiFrame || ext == '.json')
            ? () => setState(() => playing = !playing)
            : null,
        child: content(),
      );
    }
    if (appleDesktop(c)) {
      final image = controller == null && error == null && path != null;
      return MacPreviewWindow(
        name: p.basename(widget.name),
        transform: transform,
        playing: playing,
        zoomable: image,
        toggle: image && (animated || multiFrame || ext == '.json')
            ? () => setState(() => playing = !playing)
            : null,
        child: content(),
      );
    }
    if (applePhone(c)) {
      final image = controller == null && error == null && path != null;
      return IosPreviewWindow(
        name: p.basename(widget.name),
        playing: playing,
        toggle: image && (animated || multiFrame || ext == '.json')
            ? () => setState(() => playing = !playing)
            : null,
        child: content(),
      );
    }
    final isBreeze = breeze(c);
    final zoomable = controller == null && error == null && path != null;
    void zoom(double factor) {
      final current = transform.value.entry(0, 0).abs();
      final target = (current * factor).clamp(0.5, 10.0) / current;
      transform.value = transform.value.clone()
        ..scaleByDouble(target, target, 1, 1);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(c),
        if (isBreeze && zoomable)
          const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
              zoom(1.25),
        if (isBreeze && zoomable)
          const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
              zoom(0.8),
        if (isBreeze && zoomable)
          const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
              transform.value = Matrix4.identity(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xff101114),
          appBar: AppBar(
            backgroundColor: const Color(0xff101114),
            foregroundColor: Colors.white,
            leading: CloseButton(onPressed: () => Navigator.maybePop(c)),
            title: Text(
              p.basename(widget.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            actions: [
              if (animated || multiFrame || ext == '.json')
                IconButton(
                  onPressed: () => setState(() => playing = !playing),
                  tooltip: playing ? '暂停' : '播放',
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
              if (isBreeze && zoomable) ...[
                IconButton(
                  onPressed: () => zoom(0.8),
                  tooltip: '缩小',
                  icon: const Icon(Icons.zoom_out),
                ),
                TextButton(
                  onPressed: () => transform.value = Matrix4.identity(),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('100%'),
                ),
                IconButton(
                  onPressed: () => zoom(1.25),
                  tooltip: '放大',
                  icon: const Icon(Icons.zoom_in),
                ),
              ],
            ],
          ),
          body: !isBreeze && controller != null && error == null
              ? content()
              : SafeArea(child: content()),
        ),
      ),
    );
  }
}

class _AnimatedPng extends StatefulWidget {
  const _AnimatedPng({required this.token, required this.playing});
  final int token;
  final bool playing;
  @override
  State<_AnimatedPng> createState() => _AnimatedPngState();
}

class _AnimatedPngState extends State<_AnimatedPng> {
  ui.Image? image;
  Timer? timer;
  bool decoding = false;
  String? error;
  @override
  void initState() {
    super.initState();
    next();
  }

  @override
  void didUpdateWidget(_AnimatedPng old) {
    super.didUpdateWidget(old);
    if (widget.playing && !old.playing) next();
  }

  Future<void> next() async {
    if (!mounted || !widget.playing || decoding) return;
    decoding = true;
    timer?.cancel();
    final clock = Stopwatch()..start();
    try {
      final frame = await api.nextFrame(token: widget.token);
      if (!mounted) return;
      final pixels = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        frame.bytes,
        frame.width,
        frame.height,
        ui.PixelFormat.rgba8888,
        pixels.complete,
      );
      final value = await pixels.future;
      if (!mounted) {
        value.dispose();
        return;
      }
      final previous = image;
      setState(() => image = value);
      previous?.dispose();
      timer = Timer(
        Duration(
          milliseconds: (frame.millis - clock.elapsedMilliseconds).clamp(
            1,
            60000,
          ),
        ),
        next,
      );
    } catch (e) {
      if (mounted) setState(() => error = readable(e));
    } finally {
      decoding = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => error == null
      ? RawImage(image: image, fit: BoxFit.contain)
      : Center(
          child: windows(c)
              ? Notice(error!, error: true)
              : Text(error!, style: const TextStyle(color: Colors.white)),
        );
}
