import 'package:material_ui/material_ui.dart';

enum MaterialProgressState { active, paused, error }

/// Material Design 3 linear progress indicator with rounded active segment,
/// 4dp gap, inactive track, and trailing stop-indicator dot on determinate bars.
class MaterialProgressBar extends StatefulWidget {
  const MaterialProgressBar({
    super.key,
    required this.value,
    this.state = MaterialProgressState.active,
    this.height = 4,
  });

  final double? value;
  final MaterialProgressState state;
  final double height;

  @override
  State<MaterialProgressBar> createState() => _MaterialProgressBarState();
}

class _MaterialProgressBarState extends State<MaterialProgressBar>
    with SingleTickerProviderStateMixin {
  static const _emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  AnimationController? _controller;

  void _sync() {
    if (widget.value == null) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1200),
      )..repeat();
    } else {
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MaterialProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.value == null) != (widget.value == null)) _sync();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final activeColor = switch (widget.state) {
      MaterialProgressState.active => s.primary,
      MaterialProgressState.paused => s.tertiary,
      MaterialProgressState.error => s.error,
    };
    final trackColor = widget.state == MaterialProgressState.error
        ? s.errorContainer
        : s.secondaryContainer;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final dur = reduced ? Duration.zero : const Duration(milliseconds: 220);

    if (widget.value == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.height),
        child: Container(
          height: widget.height,
          color: trackColor,
          child: reduced
              ? ColoredBox(color: activeColor.withValues(alpha: 0.65))
              : AnimatedBuilder(
                  animation: _controller!,
                  builder: (_, _) {
                    final pos = Curves.easeInOutCubic.transform(
                      _controller!.value,
                    );
                    return FractionallySizedBox(
                      alignment: Alignment(-1.0 + pos * 2.0, 0.0),
                      widthFactor: 0.36,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: activeColor,
                          borderRadius: BorderRadius.circular(widget.height),
                        ),
                      ),
                    );
                  },
                ),
        ),
      );
    }

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final target = widget.value!.clamp(0.0, 1.0);
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(end: target),
            duration: dur,
            curve: _emphasized,
            builder: (_, v, _) {
              const gap = 4.0;
              final activeWidth = width * v;
              final showTrack = activeWidth + gap < width - widget.height;
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (showTrack)
                    Positioned(
                      left: activeWidth + (v > 0 ? gap : 0),
                      right: 0,
                      child: Container(
                        height: widget.height,
                        decoration: BoxDecoration(
                          color: trackColor,
                          borderRadius: BorderRadius.circular(widget.height),
                        ),
                      ),
                    ),
                  if (v > 0)
                    AnimatedContainer(
                      duration: dur,
                      curve: _emphasized,
                      width: activeWidth.clamp(widget.height, width),
                      height: widget.height,
                      decoration: BoxDecoration(
                        color: activeColor,
                        borderRadius: BorderRadius.circular(widget.height),
                      ),
                    ),
                  if (v < 0.995)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        width: widget.height,
                        height: widget.height,
                        decoration: BoxDecoration(
                          color: activeColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// MD3 single-page entrance using Shared-Axis X for detail drill-in and
/// Fade-Through for top-level destination switches.
class MaterialPageEntrance extends StatelessWidget {
  const MaterialPageEntrance({
    super.key,
    required this.child,
    required this.detail,
  });

  final Widget child;
  final bool detail;

  static const _decelerate = Cubic(0.05, 0.7, 0.1, 1.0);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: detail ? 250 : 220),
      curve: _decelerate,
      child: RepaintBoundary(child: child),
      builder: (_, t, content) => Opacity(
        opacity: t,
        alwaysIncludeSemantics: true,
        child: detail
            ? Transform.translate(
                offset: Offset(24.0 * (1.0 - t), 0.0),
                child: content,
              )
            : Transform.scale(scale: 0.96 + 0.04 * t, child: content),
      ),
    );
  }
}
