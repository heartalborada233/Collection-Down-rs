import 'package:flutter/widgets.dart';

/// Use WinUI's fast / faster / normal durations for control feedback. Give
/// elements already on screen time to accelerate before they settle.
abstract final class WindowsMotion {
  static const press = Duration(milliseconds: 83);
  static const hover = Duration(milliseconds: 150);
  static const feedback = Duration(milliseconds: 167);
  static const entrance = Duration(milliseconds: 250);
  static const lift = Duration(milliseconds: 260);
  static const dialog = Duration(milliseconds: 220);
  static const dismiss = Duration(milliseconds: 140);

  static const easeInOut = Cubic(.45, 0, .55, 1);
  static const control = Cubic(.2, 0, .2, 1);
  static const reposition = Cubic(.4, 0, .4, 1);
  // Ease into the first rendered frame; a steeper (.1, .9) start made
  // small surfaces cover almost half their distance in 16 ms.
  static const enter = Cubic(.18, .4, .18, 1);
  static const exit = Cubic(.6, 0, .8, .4);
}

/// CurvedAnimation retains the current curve on a mid-flight reversal. Keep
/// the starting scale too if Escape arrives while a dialog is still opening.
class WindowsSurfaceTransition extends StatefulWidget {
  const WindowsSurfaceTransition({
    super.key,
    required this.animation,
    required this.child,
    this.dialog = false,
  });
  final Animation<double> animation;
  final Widget child;
  final bool dialog;

  @override
  State<WindowsSurfaceTransition> createState() =>
      _WindowsSurfaceTransitionState();
}

class _WindowsSurfaceTransitionState extends State<WindowsSurfaceTransition> {
  late CurvedAnimation progress;
  bool entered = false;

  void _attach() {
    progress = CurvedAnimation(
      parent: widget.animation,
      curve: WindowsMotion.enter,
      reverseCurve: WindowsMotion.exit.flipped,
    );
    entered = progress.isCompleted;
    progress.addStatusListener(_status);
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.completed) entered = true;
    if (status == AnimationStatus.dismissed) entered = false;
  }

  void _detach() {
    progress.removeStatusListener(_status);
    progress.dispose();
  }

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(WindowsSurfaceTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _detach();
      _attach();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: progress,
      child: RepaintBoundary(child: widget.child),
      builder: (c, child) {
        final t = progress.value;
        final delta = widget.dialog ? (entered ? -.03 : .05) : -.015;
        return Opacity(
          opacity: t,
          alwaysIncludeSemantics: true,
          child: Transform.scale(
            scale: 1 + delta * (1 - t),
            filterQuality: progress.isAnimating ? FilterQuality.medium : null,
            child: child,
          ),
        );
      },
    );
  }
}

/// A short fade for pointer and selection feedback. Keep hit testing, border
/// thickness and layout fixed even when the user reverses direction mid-fade.
class ControlFill extends StatelessWidget {
  const ControlFill({
    super.key,
    required this.color,
    required this.child,
    this.pressed = false,
    this.radius = 4,
    this.border,
  });
  final Color? color;
  final bool pressed;
  final double radius;
  final BoxBorder? border;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final instant =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color ?? const Color(0x00000000)),
      curve: pressed ? WindowsMotion.control : WindowsMotion.easeInOut,
      duration: instant
          ? Duration.zero
          : pressed
          ? WindowsMotion.press
          : const Duration(milliseconds: 135),
      builder: (_, fill, content) => DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radius),
          border: border,
        ),
        child: content,
      ),
      child: child,
    );
  }
}
