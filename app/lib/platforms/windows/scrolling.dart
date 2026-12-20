import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';

import 'motion.dart';

/// Only ease discrete vertical wheel steps. Flutter continues to handle
/// touch drags, trackpad pan/zoom, keyboard commands and scrollbar dragging.
class WindowsScrollController extends ScrollController {
  WindowsScrollController({super.initialScrollOffset, super.keepScrollOffset});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _WheelPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
  );
}

class _WheelPosition extends ScrollPositionWithSingleContext {
  _WheelPosition({
    required super.physics,
    required super.context,
    required super.initialPixels,
    required super.keepScrollOffset,
    required super.oldPosition,
  });

  double? _destination;

  @override
  void beginActivity(ScrollActivity? newActivity) {
    _destination = null;
    super.beginActivity(newActivity);
  }

  @override
  void pointerScroll(double delta) {
    if (delta.abs() < 16 ||
        MediaQuery.disableAnimationsOf(context.storageContext)) {
      super.pointerScroll(delta);
      return;
    }
    // Accumulate notches in one direction. On reversal the user is
    // pointing at the current frame, so discard the outstanding distance.
    final previous = _destination ?? pixels;
    final from = (previous - pixels) * delta > 0 ? previous : pixels;
    final to = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if (to == _destination) return;
    updateUserScrollDirection(
      delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    );
    animateTo(
      to,
      duration: WindowsMotion.feedback,
      curve: WindowsMotion.control,
    );
    _destination = to;
  }
}

/// Keep the overlay thumb outside the hit areas of trailing row commands.
/// A short page retains its full, symmetrical content width.
class WindowsScrollBehavior extends f.FluentScrollBehavior {
  const WindowsScrollBehavior({this.transient = false});
  final bool transient;

  @override
  TargetPlatform getPlatform(BuildContext context) => TargetPlatform.windows;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (axisDirectionToAxis(details.direction) != Axis.vertical) return child;
    return _OverlayScrollbar(
      controller: details.controller,
      transient: transient,
      child: _Gutter(child, details.controller?.initialScrollOffset ?? 0),
    );
  }

  static double insetOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Inset>()?.width ?? 0;
}

/// Pointer detection is intentionally wider than the thumb. Do not shrink
/// the draggable surface while the pointer is down or resize the list on hover.
class _OverlayScrollbar extends StatefulWidget {
  const _OverlayScrollbar({
    required this.controller,
    required this.transient,
    required this.child,
  });
  final ScrollController? controller;
  final bool transient;
  final Widget child;

  @override
  State<_OverlayScrollbar> createState() => _OverlayScrollbarState();
}

class _OverlayScrollbarState extends State<_OverlayScrollbar> {
  bool over = false, dragging = false;

  void _hover(bool next) {
    if (over != next) setState(() => over = next);
  }

  void _drag(bool next) {
    if (dragging != next) setState(() => dragging = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    final expanded = over || dragging;
    final ink = theme.resources.textFillColorPrimary;
    final left = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (c, box) {
        void track(Offset local) =>
            _hover((left ? local.dx : box.maxWidth - local.dx) <= 14);
        return MouseRegion(
          onEnter: (e) => track(e.localPosition),
          onHover: (e) => track(e.localPosition),
          onExit: (_) => _hover(false),
          child: Listener(
            onPointerDown: (_) => _drag(over),
            onPointerUp: (_) => _drag(false),
            onPointerCancel: (_) => _drag(false),
            child: TweenAnimationBuilder<double>(
              duration: MediaQuery.disableAnimationsOf(c)
                  ? Duration.zero
                  : WindowsMotion.feedback,
              curve: theme.animationCurve,
              tween: Tween(end: expanded ? 1 : 0),
              child: widget.child,
              builder: (_, t, child) => RawScrollbar(
                controller: widget.controller,
                thumbVisibility: !widget.transient || expanded,
                trackVisibility: expanded,
                radius: const Radius.circular(4),
                trackRadius: const Radius.circular(4),
                thumbColor: contrast
                    ? ink
                    : ink.withValues(alpha: dragging ? .8 : .40 + .22 * t),
                trackColor: contrast
                    ? theme.resources.solidBackgroundFillColorBase
                    : ink.withValues(alpha: .07 * t),
                trackBorderColor: const Color(0x00000000),
                thickness: 3 + 3 * t,
                minThumbLength: 36,
                crossAxisMargin: 2.5 - 1.5 * t,
                mainAxisMargin: 2,
                padding: EdgeInsets.zero,
                interactive: true,
                child: child!,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Inset extends InheritedWidget {
  const _Inset(this.width, {required super.child});
  final double width;
  @override
  bool updateShouldNotify(_Inset oldWidget) => oldWidget.width != width;
}

class _Gutter extends StatefulWidget {
  const _Gutter(this.child, this.initialOffset);
  final double initialOffset;
  final Widget child;
  @override
  State<_Gutter> createState() => _GutterState();
}

class _GutterState extends State<_Gutter> {
  // Restore the gutter on the very first layout as well. A masonry grid
  // would otherwise change column widths after restoring its scroll offset.
  late bool reserve = _restoredPosition();

  bool _restoredPosition() {
    if (widget.initialOffset > 0) return true;
    final offset = PageStorage.maybeOf(context)?.readState(context);
    return offset is double && offset > 0;
  }

  @override
  Widget build(BuildContext context) {
    final inset = reserve ? 10.0 : 0.0;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notice) {
        if (notice.depth != 0) return false;
        final next =
            notice.metrics.maxScrollExtent - notice.metrics.minScrollExtent > 1;
        if (next != reserve) setState(() => reserve = next);
        return false;
      },
      child: _Inset(
        inset,
        child: Padding(
          padding: EdgeInsetsDirectional.only(end: inset),
          child: widget.child,
        ),
      ),
    );
  }
}
