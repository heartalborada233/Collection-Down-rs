import 'dart:async';
import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart' show Player;
import 'package:media_kit_video/media_kit_video.dart';

import 'controls.dart';
import 'motion.dart';

/// Limit the viewer to the content area. The transparent space around this
/// surface belongs to the dialog route's dismissible modal barrier.
class PreviewSurface extends StatelessWidget {
  const PreviewSurface({super.key, required this.child, this.aspectRatio});
  final Widget child;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final maxWidth = math.min(
        920.0,
        box.maxWidth - (box.maxWidth * .2).clamp(40.0, 260.0),
      );
      final maxHeight = math.min(700.0, box.maxHeight * .82);
      // Portrait art needs much less side space than a video. Leave room
      // for the title and controls, even when dimensions are unavailable.
      final ratio = aspectRatio ?? 4 / 3;
      final width = math.min(
        maxWidth,
        math.max(460.0, (maxHeight - 48) * ratio),
      );
      final height = math.min(maxHeight, math.max(320.0, width / ratio + 48));
      final radius = BorderRadius.circular(8);
      return Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: c.colors.solidBackgroundFillColorBase,
            boxShadow: c.contrast
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x50000000),
                      blurRadius: 36,
                      offset: Offset(0, 12),
                    ),
                  ],
          ),
          child: Container(
            width: math.max(0, width),
            height: height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.fromBorderSide(c.flyoutBorder),
            ),
            child: Semantics(
              container: true,
              scopesRoute: true,
              explicitChildNodes: true,
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

class PreviewWindow extends StatefulWidget {
  const PreviewWindow({
    super.key,
    required this.name,
    required this.transform,
    required this.playing,
    required this.toggle,
    required this.zoomable,
    required this.child,
    this.counter,
    this.onPrev,
    this.onNext,
  });
  final String name;
  final String? counter;
  final VoidCallback? onPrev, onNext;
  final TransformationController transform;
  final bool playing, zoomable;
  final VoidCallback? toggle;
  final Widget child;

  @override
  State<PreviewWindow> createState() => _PreviewWindowState();
}

class _PreviewWindowState extends State<PreviewWindow>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: WindowsMotion.feedback,
  )..addListener(_tick);
  Matrix4Tween? zoomChange;
  final viewport = GlobalKey();

  void _tick() {
    widget.transform.value = zoomChange!.transform(
      WindowsMotion.control.transform(motion.value),
    );
  }

  void _animate(Matrix4 target) {
    motion.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.transform.value = target;
      return;
    }
    zoomChange = Matrix4Tween(
      begin: widget.transform.value.clone(),
      end: target,
    );
    motion.forward(from: 0);
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PreviewWindow(:name, :toggle, :playing, :zoomable, :child) = widget;
    void reset() => _animate(Matrix4.identity());
    void close() => Navigator.maybePop(context);
    return ColoredBox(
      color: context.fluent.scaffoldBackgroundColor,
      child: LayoutBuilder(
        builder: (c, box) {
          void zoom(double factor) {
            // Accumulate rapid key repeats from the target, starting each
            // animation at the current on-screen matrix. Direct manipulation
            // always takes priority over this interpolation.
            final base = motion.isAnimating
                ? zoomChange!.end!
                : widget.transform.value;
            // The z axis remains 1 even when the image is zoomed out.
            final current = base.entry(0, 0).abs();
            final scale = (current * factor).clamp(.5, 10) / current;
            final center = MatrixUtils.transformPoint(
              Matrix4.inverted(base),
              (viewport.currentContext?.size ?? box.biggest).center(
                Offset.zero,
              ),
            );
            _animate(
              base.clone()
                ..translateByDouble(center.dx, center.dy, 0, 1)
                ..scaleByDouble(scale, scale, 1, 1)
                ..translateByDouble(-center.dx, -center.dy, 0, 1),
            );
          }

          final tools = <Widget>[
            if (widget.onPrev != null)
              Command(
                '上一项',
                f.WindowsIcons.chevron_left,
                widget.onPrev,
                iconOnly: true,
                shortcut: '←',
              ),
            if (widget.onNext != null)
              Command(
                '下一项',
                f.WindowsIcons.chevron_right,
                widget.onNext,
                iconOnly: true,
                shortcut: '→',
              ),
            if (toggle != null)
              Command(
                playing ? '暂停' : '播放',
                playing ? f.WindowsIcons.pause : f.WindowsIcons.play,
                toggle,
                iconOnly: true,
                shortcut: 'Space',
              ),
            if (zoomable) ...[
              Command(
                '缩小',
                f.WindowsIcons.remove,
                () => zoom(.8),
                iconOnly: true,
                shortcut: 'Ctrl+−',
              ),
              Command(
                '放大',
                f.WindowsIcons.add,
                () => zoom(1.25),
                iconOnly: true,
                shortcut: 'Ctrl++',
              ),
              Command(
                '适应窗口',
                f.WindowsIcons.fit_page,
                reset,
                iconOnly: true,
                shortcut: 'Ctrl+0',
              ),
            ],
          ];
          final twoRows =
              tools.isNotEmpty &&
              box.maxWidth <
                  56 +
                      32 * tools.length +
                      c.scaled(widget.counter == null ? 100 : 164);
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): close,
              const SingleActivator(LogicalKeyboardKey.space): ?toggle,
              if (widget.onPrev != null)
                const SingleActivator(LogicalKeyboardKey.arrowLeft):
                    widget.onPrev!,
              if (widget.onNext != null)
                const SingleActivator(LogicalKeyboardKey.arrowRight):
                    widget.onNext!,
              if (zoomable) ...{
                const SingleActivator(
                  LogicalKeyboardKey.equal,
                  control: true,
                ): () =>
                    zoom(1.25),
                const SingleActivator(
                  LogicalKeyboardKey.minus,
                  control: true,
                ): () =>
                    zoom(.8),
                const SingleActivator(LogicalKeyboardKey.digit0, control: true):
                    reset,
              },
            },
            child: Focus(
              autofocus: true,
              skipTraversal: true,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: f.Tooltip(
                            message: name,
                            excludeFromSemantics: true,
                            child: Semantics(
                              headingLevel: 1,
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: c.type.bodyStrong,
                              ),
                            ),
                          ),
                        ),
                        if (widget.counter != null) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * .38,
                            ),
                            child: Text(
                              widget.counter!,
                              style: c.caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (!twoRows) ...tools,
                        Command(
                          '关闭预览',
                          f.WindowsIcons.cancel,
                          close,
                          iconOnly: true,
                          shortcut: 'Esc',
                        ),
                      ],
                    ),
                  ),
                  if (twoRows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: tools,
                      ),
                    ),
                  const Rule(),
                  Expanded(
                    child: ColoredBox(
                      color: c.colors.solidBackgroundFillColorBase,
                      child: SizedBox.expand(
                        key: viewport,
                        child: zoomable
                            ? Listener(
                                onPointerDown: (_) => motion.stop(),
                                onPointerSignal: (_) => motion.stop(),
                                onPointerPanZoomStart: (_) => motion.stop(),
                                child: GestureDetector(
                                  onDoubleTap: reset,
                                  child: child,
                                ),
                              )
                            : child,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The same controls and shortcuts are built in the normal and full-screen
/// media_kit routes. Only the transport panel listens for position updates.
class VideoControls extends StatefulWidget {
  const VideoControls(this.player, {super.key});
  final Player player;
  @override
  State<VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<VideoControls> {
  Player get player => widget.player;
  final shortcuts = FocusNode(debugLabel: '视频快捷键');
  final subscriptions = <StreamSubscription<Object>>[];
  double? dragging;
  double unmuted = 100;
  Timer? timer;
  bool shown = true, overPanel = false, panelFocused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        shortcuts.requestFocus();
      }
    });
    final stream = player.stream;
    for (final events in <Stream<Object>>[
      stream.duration,
      stream.playing,
      stream.completed,
      stream.buffering,
      stream.volume,
    ]) {
      subscriptions.add(
        events.listen((_) {
          if (mounted) {
            setState(() {});
            reveal();
          }
        }),
      );
    }
    reveal();
  }

  @override
  void dispose() {
    shortcuts.dispose();
    for (final sub in subscriptions) {
      sub.cancel();
    }
    timer?.cancel();
    super.dispose();
  }

  void reveal() {
    timer?.cancel();
    if (!mounted) return;
    if (!shown) setState(() => shown = true);
    timer = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          player.state.playing &&
          !overPanel &&
          !panelFocused &&
          dragging == null) {
        setState(() => shown = false);
      }
    });
  }

  void skip(int seconds) {
    final target = player.state.position + Duration(seconds: seconds);
    player.seek(
      Duration(
        milliseconds: target.inMilliseconds.clamp(
          0,
          player.state.duration.inMilliseconds,
        ),
      ),
    );
    reveal();
  }

  void mute() {
    if (player.state.volume > 0) {
      unmuted = player.state.volume;
      player.setVolume(0);
    } else {
      player.setVolume(unmuted);
    }
  }

  @override
  Widget build(BuildContext c) {
    final state = player.state;
    final full = isFullscreen(c);
    final playing = state.playing && !state.completed;
    void fullscreen() => toggleFullscreen(c);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (full) {
            exitFullscreen(c);
          } else {
            Navigator.maybePop(c);
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyF): fullscreen,
        const SingleActivator(LogicalKeyboardKey.keyM): mute,
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
            player.playOrPause,
        const SingleActivator(LogicalKeyboardKey.mediaPlay): player.play,
        const SingleActivator(LogicalKeyboardKey.mediaPause): player.pause,
        const SingleActivator(LogicalKeyboardKey.space): player.playOrPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => skip(-5),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => skip(5),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            player.setVolume(math.min(100, state.volume + 5)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            player.setVolume(math.max(0, state.volume - 5)),
      },
      child: Focus(
        focusNode: shortcuts,
        skipTraversal: true,
        onKeyEvent: (_, _) {
          reveal();
          return KeyEventResult.ignored;
        },
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: '视频播放',
          child: MouseRegion(
            onHover: (_) => reveal(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: player.playOrPause,
                  onDoubleTap: fullscreen,
                ),
                Center(
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    excludeSemantics: true,
                    label: state.buffering ? '正在缓冲' : '',
                    child: SizedBox.square(
                      dimension: 32,
                      child: state.buffering ? const f.ProgressRing() : null,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Focus(
                    canRequestFocus: false,
                    onFocusChange: (v) {
                      panelFocused = v;
                      if (mounted) reveal();
                    },
                    child: MouseRegion(
                      onEnter: (_) {
                        overPanel = true;
                        reveal();
                      },
                      onExit: (_) {
                        overPanel = false;
                        reveal();
                      },
                      child: IgnorePointer(
                        ignoring: !shown,
                        child: AnimatedOpacity(
                          duration: c.duration(
                            shown
                                ? WindowsMotion.feedback
                                : WindowsMotion.dismiss,
                          ),
                          curve: WindowsMotion.control,
                          opacity: shown ? 1 : 0,
                          alwaysIncludeSemantics: true,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.fluent.scaffoldBackgroundColor,
                              border: Border(top: c.cardBorder),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _timeline(),
                                Row(
                                  children: [
                                    Command(
                                      playing ? '暂停' : '播放',
                                      playing
                                          ? f.WindowsIcons.pause
                                          : f.WindowsIcons.play,
                                      player.playOrPause,
                                      iconOnly: true,
                                      shortcut: 'Space',
                                    ),
                                    Command(
                                      '后退 5 秒',
                                      f.WindowsIcons.rewind,
                                      () => skip(-5),
                                      iconOnly: true,
                                      shortcut: '←',
                                    ),
                                    Command(
                                      '前进 5 秒',
                                      f.WindowsIcons.fast_forward,
                                      () => skip(5),
                                      iconOnly: true,
                                      shortcut: '→',
                                    ),
                                    const Spacer(),
                                    Command(
                                      state.volume == 0 ? '取消静音' : '静音',
                                      state.volume == 0
                                          ? f.WindowsIcons.volume_disabled
                                          : f.WindowsIcons.volume3,
                                      mute,
                                      iconOnly: true,
                                      shortcut: 'M',
                                    ),
                                    SizedBox(
                                      width: 96,
                                      child: MediaSlider(
                                        name: '音量',
                                        value: state.volume.clamp(0.0, 100.0),
                                        max: 100,
                                        step: 5,
                                        format: (v) => '${v.round()}%',
                                        change: player.setVolume,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Command(
                                      full ? '退出全屏' : '全屏',
                                      full
                                          ? f.WindowsIcons.back_to_window
                                          : f.WindowsIcons.full_screen,
                                      fullscreen,
                                      iconOnly: true,
                                      shortcut: 'F',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _timeline() => StreamBuilder<Duration>(
    stream: player.stream.position,
    initialData: player.state.position,
    builder: (c, value) {
      final duration = player.state.duration;
      final total = math.max(1, duration.inMilliseconds).toDouble();
      final time =
          dragging ??
          (value.data ?? Duration.zero).inMilliseconds.toDouble().clamp(
            0,
            total,
          );
      final elapsed = _time(Duration(milliseconds: time.round()));
      final end = _time(duration);
      return Row(
        children: [
          ExcludeSemantics(child: Text(elapsed, style: c.caption)),
          const SizedBox(width: 12),
          Expanded(
            child: MediaSlider(
              name: '播放进度',
              value: time.clamp(0.0, total),
              max: total,
              step: 5000,
              format: (v) =>
                  '${_time(Duration(milliseconds: v.round()))} / $end',
              drag: (v) => setState(() => dragging = v),
              change: duration == Duration.zero
                  ? null
                  : (v) {
                      player.seek(Duration(milliseconds: v.round()));
                      setState(() => dragging = null);
                      reveal();
                    },
            ),
          ),
          const SizedBox(width: 12),
          ExcludeSemantics(child: Text(end, style: c.caption)),
        ],
      );
    },
  );

  static String _time(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    final h = d.inHours == 0 ? '' : '${d.inHours}:';
    return '$h${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }
}

/// A single named range control for Windows. Keep the time or volume value in
/// the same semantics node during playback. A nested slider overlay can
/// orphan the video subtree in the Windows accessibility bridge.
class MediaSlider extends StatefulWidget {
  const MediaSlider({
    super.key,
    required this.name,
    required this.value,
    required this.max,
    required this.step,
    required this.format,
    required this.change,
    this.drag,
  });
  final String name;
  final double value, max, step;
  final String Function(double) format;
  final ValueChanged<double>? change, drag;
  @override
  State<MediaSlider> createState() => _MediaSliderState();
}

class _MediaSliderState extends State<MediaSlider> {
  final focus = FocusNode();
  bool focused = false, hover = false;
  double? dragging;

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final set = widget.change;
    final next = math.min(widget.max, widget.value + widget.step);
    final previous = math.max(0.0, widget.value - widget.step);
    final label = widget.format(widget.value);
    return Semantics(
      container: true,
      excludeSemantics: true,
      slider: true,
      label: widget.name,
      value: label,
      enabled: set != null,
      focusable: set != null,
      focused: focused,
      increasedValue: widget.format(next),
      decreasedValue: widget.format(previous),
      onIncrease: set == null ? null : () => set(next),
      onDecrease: set == null ? null : () => set(previous),
      child: Focus(
        focusNode: focus,
        canRequestFocus: set != null,
        onFocusChange: (v) => setState(() => focused = v),
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent || set == null) return KeyEventResult.ignored;
          final target = switch (event.logicalKey) {
            LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowUp => next,
            LogicalKeyboardKey.arrowLeft ||
            LogicalKeyboardKey.arrowDown => previous,
            LogicalKeyboardKey.home => 0.0,
            LogicalKeyboardKey.end => widget.max,
            _ => null,
          };
          if (target == null) return KeyEventResult.ignored;
          set(target);
          return KeyEventResult.handled;
        },
        child: f.FocusBorder(focused: focused, child: _track(c)),
      ),
    );
  }

  Widget _track(BuildContext c) {
    final change = widget.change;
    final color = change == null ? c.colors.textFillColorDisabled : c.accent;
    final thumb = dragging != null
        ? 8.0
        : hover
        ? 14.0
        : 10.0;
    return LayoutBuilder(
      builder: (c, box) {
        final width = math.max(1.0, box.maxWidth - 20);
        final offset = width * (dragging ?? widget.value) / widget.max;
        double value(Offset at) =>
            ((at.dx - 10) / width).clamp(0.0, 1.0) * widget.max;
        void drag(Offset at) {
          final v = value(at);
          setState(() => dragging = v);
          (widget.drag ?? change)?.call(v);
        }

        void commit() {
          final v = dragging;
          setState(() => dragging = null);
          if (v != null) change?.call(v);
        }

        Widget bar(double w, Color fill) => PositionedDirectional(
          start: 10,
          width: w,
          height: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
        return MouseRegion(
          cursor: change == null ? MouseCursor.defer : SystemMouseCursors.click,
          onEnter: (_) => setState(() => hover = true),
          onExit: (_) => setState(() => hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: change == null
                ? null
                : (e) {
                    focus.requestFocus();
                    change(value(e.localPosition));
                  },
            onHorizontalDragStart: change == null
                ? null
                : (e) {
                    focus.requestFocus();
                    drag(e.localPosition);
                  },
            onHorizontalDragUpdate: change == null
                ? null
                : (e) => drag(e.localPosition),
            onHorizontalDragEnd: change == null ? null : (_) => commit(),
            onHorizontalDragCancel: change == null ? null : commit,
            child: SizedBox(
              height: 32,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  bar(width, c.colors.controlStrongFillColorDefault),
                  bar(offset, color),
                  PositionedDirectional(
                    start: offset,
                    width: 20,
                    height: 20,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.colors.controlSolidFillColorDefault,
                        shape: BoxShape.circle,
                        border: Border.fromBorderSide(c.cardBorder),
                      ),
                      child: Center(
                        child: AnimatedContainer(
                          duration: c.duration(c.fluent.fastAnimationDuration),
                          curve: c.fluent.animationCurve,
                          width: thumb,
                          height: thumb,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
