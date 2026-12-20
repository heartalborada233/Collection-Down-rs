import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'tokens.dart';

/// Timing and curve presets calibrated for macOS Tahoe and iOS 26.
/// Every helper returns [Duration.zero] when Reduce Motion is enabled.
abstract final class AppleMotion {
  static const Duration quick = Duration(milliseconds: 140);
  static const Duration standard = Duration(milliseconds: 220);
  static const Duration navigation = Duration(milliseconds: 260);
  static const Curve curve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;

  static Duration duration(BuildContext context, Duration value) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : value;
}

/// Animates only the entering page so shared controllers/focus nodes are never
/// mounted simultaneously in two copies of the tree.
class ApplePageEntrance extends StatelessWidget {
  const ApplePageEntrance({
    super.key,
    required this.child,
    required this.detail,
    required this.desktop,
  });

  final Widget child;
  final bool detail;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final dur = AppleMotion.duration(
      context,
      detail ? AppleMotion.navigation : AppleMotion.standard,
    );
    if (dur == Duration.zero) return child;
    final slideX = detail ? (desktop ? 14.0 : 26.0) : 0.0;
    final slideY = detail ? 0.0 : (desktop ? 6.0 : 8.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: dur,
      curve: AppleMotion.curve,
      child: RepaintBoundary(child: child),
      builder: (_, t, content) => Opacity(
        opacity: t,
        alwaysIncludeSemantics: true,
        child: Transform.translate(
          offset: Offset(slideX * (1.0 - t), slideY * (1.0 - t)),
          child: Transform.scale(
            scale: detail ? (0.99 + 0.01 * t) : (0.988 + 0.012 * t),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Subtle fade + scale switcher for Liquid Glass toolbar capsules and buttons.
class AppleToolbarSwitcher extends StatelessWidget {
  const AppleToolbarSwitcher({
    super.key,
    required this.child,
    this.duration = AppleMotion.standard,
  });

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final dur = AppleMotion.duration(context, duration);
    if (dur == Duration.zero) return child;
    return AnimatedSwitcher(
      duration: dur,
      switchInCurve: AppleMotion.curve,
      switchOutCurve: AppleMotion.exitCurve,
      transitionBuilder: (widget, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
          child: widget,
        ),
      ),
      child: child,
    );
  }
}

enum AppleDownloadState { active, exporting, paused, failed, done }

/// Iconic Apple circular progress ring paired with morphing Pause / Resume /
/// Retry / Open-or-Share glyphs, matching Safari and App Store downloads.
class AppleDownloadControl extends StatefulWidget {
  const AppleDownloadControl({
    super.key,
    required this.state,
    required this.fraction,
    required this.onPressed,
    required this.tooltip,
    this.size = 34,
    this.desktop = false,
    this.doneIcon,
  });

  final AppleDownloadState state;
  final double? fraction;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final bool desktop;
  final IconData? doneIcon;

  @override
  State<AppleDownloadControl> createState() => _AppleDownloadControlState();
}

class _AppleDownloadControlState extends State<AppleDownloadControl>
    with SingleTickerProviderStateMixin {
  AnimationController? _spin;
  bool _hovered = false;
  bool _pressed = false;

  bool get _indeterminate =>
      widget.state == AppleDownloadState.exporting ||
      (widget.state == AppleDownloadState.active && widget.fraction == null);

  void _syncSpin() {
    if (_indeterminate) {
      _spin ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat();
    } else {
      _spin?.dispose();
      _spin = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncSpin();
  }

  @override
  void didUpdateWidget(AppleDownloadControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.state != widget.state) ||
        (oldWidget.fraction == null) != (widget.fraction == null)) {
      _syncSpin();
    }
  }

  @override
  void dispose() {
    _spin?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: widget.desktop);
    final enabled = widget.onPressed != null;
    final reduced = MediaQuery.disableAnimationsOf(context);

    final Color tone = switch (widget.state) {
      AppleDownloadState.active || AppleDownloadState.exporting => pal.accent,
      AppleDownloadState.paused => pal.warning,
      AppleDownloadState.failed => pal.destructive,
      AppleDownloadState.done => pal.accent,
    };

    final IconData glyph = switch (widget.state) {
      AppleDownloadState.active => AppleIcons.pause,
      AppleDownloadState.exporting => AppleIcons.animation,
      AppleDownloadState.paused => AppleIcons.play,
      AppleDownloadState.failed => AppleIcons.retry,
      AppleDownloadState.done => widget.doneIcon ?? AppleIcons.externalOpen,
    };

    final showRing = widget.state != AppleDownloadState.done;
    final targetProgress = widget.state == AppleDownloadState.failed
        ? 1.0
        : (widget.fraction ?? 0.0).clamp(0.0, 1.0);

    final centerGlyph = AnimatedSwitcher(
      duration: AppleMotion.duration(context, AppleMotion.quick),
      switchInCurve: AppleMotion.curve,
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: Icon(
        glyph,
        key: ValueKey(widget.state),
        size: widget.size * 0.42,
        color: tone,
      ),
    );

    final painted = showRing
        ? (_indeterminate
              ? (reduced
                    ? CustomPaint(
                        painter: _RingPainter(
                          progress: 0.28,
                          startAngle: -math.pi / 2,
                          trackColor: pal.fillSecondary,
                          ringColor: tone,
                          strokeWidth: 2.5,
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _spin!,
                        builder: (_, _) => CustomPaint(
                          painter: _RingPainter(
                            progress: 0.28,
                            startAngle:
                                -math.pi / 2 + _spin!.value * math.pi * 2,
                            trackColor: pal.fillSecondary,
                            ringColor: tone,
                            strokeWidth: 2.5,
                          ),
                        ),
                      ))
              : TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: targetProgress),
                  duration: AppleMotion.duration(context, AppleMotion.standard),
                  curve: AppleMotion.curve,
                  builder: (_, p, _) => CustomPaint(
                    painter: _RingPainter(
                      progress: p,
                      startAngle: -math.pi / 2,
                      trackColor: pal.fillSecondary,
                      ringColor: tone,
                      strokeWidth: 2.5,
                    ),
                  ),
                ))
        : DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tone.withValues(alpha: pal.dark ? 0.2 : 0.12),
            ),
          );

    return Semantics(
      button: enabled,
      enabled: enabled,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTap: widget.onPressed,
          child: AnimatedScale(
            duration: AppleMotion.duration(context, AppleMotion.quick),
            scale: _pressed && enabled ? 0.91 : 1.0,
            child: AnimatedOpacity(
              duration: AppleMotion.duration(context, AppleMotion.quick),
              opacity: !enabled ? 0.65 : (_pressed ? 0.72 : 1.0),
              child: AnimatedContainer(
                duration: AppleMotion.duration(context, AppleMotion.quick),
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _hovered && enabled ? pal.hover : null,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    painted,
                    Center(child: centerGlyph),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.startAngle,
    required this.trackColor,
    required this.ringColor,
    required this.strokeWidth,
  });

  final double progress;
  final double startAngle;
  final Color trackColor;
  final Color ringColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final arcPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, math.pi * 2 * progress, false, arcPaint);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.startAngle != startAngle ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.strokeWidth != strokeWidth;
}
