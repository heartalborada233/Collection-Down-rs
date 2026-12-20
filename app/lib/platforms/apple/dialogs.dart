import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart'
    show Colors, SelectableText, Theme, TargetPlatform;

import 'glass.dart';
import 'icons.dart';
import 'motion.dart';
import 'tokens.dart';

bool _isMac(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.macOS;

Widget _wrapThemes(
  BuildContext originContext,
  Widget child,
) {
  final cuTheme = cu.CupertinoTheme.of(originContext);
  final macTheme = mac.MacosTheme.maybeOf(originContext);
  Widget wrapped = cu.CupertinoTheme(data: cuTheme, child: child);
  if (macTheme != null) {
    wrapped = mac.MacosTheme(data: macTheme, child: wrapped);
  }
  return wrapped;
}

Future<bool> showAppleConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirm = '确定',
  String cancel = '取消',
  bool destructive = false,
}) async {
  if (!_isMac(context)) {
    final result = await cu.showCupertinoDialog<bool>(
      context: context,
      builder: (d) => _wrapThemes(
        context,
        cu.CupertinoAlertDialog(
          title: Text(title),
          content: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(message),
          ),
          actions: [
            cu.CupertinoDialogAction(
              onPressed: () => Navigator.pop(d, false),
              child: Text(cancel),
            ),
            cu.CupertinoDialogAction(
              isDestructiveAction: destructive,
              isDefaultAction: !destructive,
              onPressed: () => Navigator.pop(d, true),
              child: Text(confirm),
            ),
          ],
        ),
      ),
    );
    return result ?? false;
  }

  final p = ApplePalette.of(context, desktop: true);
  final t = AppleTypography.of(context, desktop: true);
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: cancel,
    barrierColor: const Color(0x48000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (d, _, _) => _wrapThemes(
      context,
      CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.pop(d, false),
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: LiquidGlassSurface(
              radius: AppleRadii.macSheet,
              desktop: true,
              blurSigma: 28,
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 296),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (destructive ? p.destructive : p.accent)
                            .withValues(alpha: 0.14),
                      ),
                      child: Icon(
                        destructive ? AppleIcons.warning : AppleIcons.info,
                        size: 24,
                        color: destructive ? p.destructive : p.accent,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: t.title.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: t.subheadline.copyWith(height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _MacAlertButton(
                            label: cancel,
                            onPressed: () => Navigator.pop(d, false),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MacAlertButton(
                            label: confirm,
                            primary: true,
                            destructive: destructive,
                            onPressed: () => Navigator.pop(d, true),
                          ),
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
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}

Future<void> showAppleInfoDialog(
  BuildContext context, {
  required String title,
  required String body,
  String closeLabel = '关闭',
  String? actionLabel,
  VoidCallback? onAction,
}) async {
  if (!_isMac(context)) {
    await cu.showCupertinoDialog<void>(
      context: context,
      builder: (d) => _wrapThemes(
        context,
        cu.CupertinoAlertDialog(
          title: Text(title),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          actions: [
            cu.CupertinoDialogAction(
              onPressed: () => Navigator.pop(d),
              child: Text(closeLabel),
            ),
            if (actionLabel != null && onAction != null)
              cu.CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () {
                  Navigator.pop(d);
                  onAction();
                },
                child: Text(actionLabel),
              ),
          ],
        ),
      ),
    );
    return;
  }

  final t = AppleTypography.of(context, desktop: true);
  final p = ApplePalette.of(context, desktop: true);
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: closeLabel,
    barrierColor: const Color(0x48000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (d, _, _) => _wrapThemes(
      context,
      CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.pop(d),
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: LiquidGlassSurface(
              radius: AppleRadii.macSheet,
              desktop: true,
              blurSigma: 28,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: t.title.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.fillTertiary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SelectableText(
                        body,
                        style: t.subheadline.copyWith(color: p.label),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _MacAlertButton(
                            label: closeLabel,
                            onPressed: () => Navigator.pop(d),
                          ),
                        ),
                        if (actionLabel != null && onAction != null) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: _MacAlertButton(
                              label: actionLabel,
                              primary: true,
                              onPressed: () {
                                Navigator.pop(d);
                                onAction();
                              },
                            ),
                          ),
                        ],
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
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Centered modal sheet on macOS; rounded bottom-docked modal sheet on iOS.
Future<T?> showAppleSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double macMaxWidth = 440,
  double macMaxHeight = 560,
}) {
  if (_isMac(context)) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: const Color(0x48000000),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (d, _, _) {
        final p = ApplePalette.of(context, desktop: true);
        return _wrapThemes(
          context,
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.pop(d),
            },
            child: Focus(
              autofocus: true,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: macMaxWidth,
                      maxHeight: macMaxHeight,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(
                          AppleRadii.macSheet,
                        ),
                        border: Border.all(
                          color: p.glassHairline,
                          width: p.highContrast ? 1.0 : 0.7,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x3D000000),
                            blurRadius: 36,
                            spreadRadius: -4,
                            offset: Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppleRadii.macSheet,
                        ),
                        child: builder(d),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  return cu.showCupertinoModalPopup<T>(
    context: context,
    barrierColor: const Color(0x52000000),
    builder: (d) {
      final p = ApplePalette.of(context, desktop: false);
      final bottomInset = MediaQuery.viewInsetsOf(d).bottom;
      return _wrapThemes(
        context,
        Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(d).height * 0.88,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.canvas,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppleRadii.iosSheet),
                ),
                border: Border(
                  top: BorderSide(color: p.glassHairline, width: 0.6),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x28000000),
                    blurRadius: 28,
                    offset: Offset(0, -6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppleRadii.iosSheet),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 36,
                        height: 5,
                        decoration: BoxDecoration(
                          color: p.tertiaryLabel.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(
                            AppleRadii.capsule,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Flexible(child: builder(d)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _MacAlertButton extends StatefulWidget {
  const _MacAlertButton({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool primary;
  final bool destructive;

  @override
  State<_MacAlertButton> createState() => _MacAlertButtonState();
}

class _MacAlertButtonState extends State<_MacAlertButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final bg = widget.primary
        ? (widget.destructive ? p.destructive : p.accentFill)
        : (_hovered ? p.selectionPill : p.fillSecondary);
    final fg = widget.primary ? const Color(0xFFFFFFFF) : p.label;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 100),
          opacity: _pressed ? 0.68 : 1.0,
          child: Container(
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppleRadii.capsule),
            ),
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.headline.copyWith(color: fg, fontSize: 12.5),
            ),
          ),
        ),
      ),
    );
  }
}

class AppleNotice extends StatelessWidget {
  const AppleNotice(
    this.text, {
    super.key,
    this.error = false,
    this.close,
    this.retry,
    this.desktop,
  });

  final String text;
  final bool error;
  final VoidCallback? close;
  final VoidCallback? retry;
  final bool? desktop;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: desktop);
    final t = AppleTypography.of(context, desktop: desktop);
    final tone = error ? p.destructive : p.accent;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: p.dark ? 0.2 : 0.11),
          borderRadius: BorderRadius.circular(p.desktop ? 12 : 14),
          border: Border.all(
            color: tone.withValues(alpha: p.highContrast ? 0.8 : 0.28),
            width: 0.7,
          ),
        ),
        child: Row(
          children: [
            Icon(
              error ? AppleIcons.warning : AppleIcons.check,
              size: p.desktop ? 15 : 17,
              color: tone,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: t.subheadline.copyWith(
                  color: p.label,
                  fontSize: p.desktop ? 12 : 13.5,
                ),
              ),
            ),
            if (retry != null) ...[
              const SizedBox(width: 6),
              LiquidGlassCapsuleButton(
                label: '重试',
                height: p.desktop ? 24 : 28,
                horizontalPadding: 10,
                fontSize: p.desktop ? 11.5 : 12.5,
                tinted: true,
                onPressed: retry,
                desktop: p.desktop,
              ),
            ],
            if (close != null) ...[
              const SizedBox(width: 2),
              LiquidGlassIconButton(
                icon: AppleIcons.close,
                tooltip: '关闭',
                size: p.desktop ? 24 : 28,
                iconSize: p.desktop ? 12 : 14,
                color: p.secondaryLabel,
                onPressed: close,
                desktop: p.desktop,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum AppleProgressState { active, paused, error }

/// Capsule-shaped 4pt progress track used across Apple download and search views.
class AppleProgressBar extends StatefulWidget {
  const AppleProgressBar({
    super.key,
    required this.value,
    this.color,
    this.state = AppleProgressState.active,
    this.height = 4,
  });

  final double? value;
  final Color? color;
  final AppleProgressState state;
  final double height;

  @override
  State<AppleProgressBar> createState() => _AppleProgressBarState();
}

class _AppleProgressBarState extends State<AppleProgressBar>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  void _syncAnimation() {
    if (widget.value == null) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1150),
      )..repeat();
    } else {
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(AppleProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.value == null) != (widget.value == null)) {
      _syncAnimation();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final fill =
        widget.color ??
        switch (widget.state) {
          AppleProgressState.active => p.accent,
          AppleProgressState.paused => p.warning,
          AppleProgressState.error => p.destructive,
        };
    final radius = BorderRadius.circular(AppleRadii.capsule);
    final dur = AppleMotion.duration(context, AppleMotion.standard);
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        height: widget.height,
        color: p.fillSecondary,
        child: widget.value != null
            ? TweenAnimationBuilder<double>(
                tween: Tween<double>(end: widget.value!.clamp(0.0, 1.0)),
                duration: dur,
                curve: AppleMotion.curve,
                builder: (_, fraction, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: fraction,
                    child: AnimatedContainer(
                      duration: dur,
                      curve: AppleMotion.curve,
                      height: widget.height,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: radius,
                      ),
                    ),
                  ),
                ),
              )
            : MediaQuery.disableAnimationsOf(context)
            ? ColoredBox(color: fill.withValues(alpha: 0.6))
            : AnimatedBuilder(
                animation: _controller!,
                builder: (_, _) {
                  final pos = Curves.easeInOutCubic.transform(
                    _controller!.value,
                  );
                  return FractionallySizedBox(
                    alignment: Alignment(-1.0 + pos * 2.0, 0.0),
                    widthFactor: 0.34,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: radius,
                      ),
                      child: SizedBox(height: widget.height),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class AppleEmptyView extends StatelessWidget {
  const AppleEmptyView({
    super.key,
    required this.icon,
    required this.title,
    required this.caption,
    this.control,
    this.desktop,
  });

  final IconData icon;
  final String title;
  final String caption;
  final Widget? control;
  final bool? desktop;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: desktop);
    final t = AppleTypography.of(context, desktop: desktop);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              AppleIcons.fromMaterial(icon),
              size: p.desktop ? 44 : 52,
              color: p.tertiaryLabel,
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: t.title.copyWith(fontSize: p.desktop ? 16 : 19),
            ),
            const SizedBox(height: 6),
            Text(
              caption,
              textAlign: TextAlign.center,
              style: t.subheadline.copyWith(color: p.secondaryLabel),
            ),
            if (control != null) ...[const SizedBox(height: 18), control!],
          ],
        ),
      ),
    );
  }
}

/// Subtle grouped container helper used on macOS System Settings & lists.
class AppleGroupedCard extends StatelessWidget {
  const AppleGroupedCard({
    super.key,
    required this.children,
    this.radius = AppleRadii.macCard,
    this.dividerIndent = 14,
    this.desktop,
  });

  final List<Widget> children;
  final double radius;
  final double dividerIndent;
  final bool? desktop;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: desktop);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: p.separator,
          width: p.highContrast ? 1.0 : 0.6,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < children.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: EdgeInsets.only(left: dividerIndent),
                  child: ColoredBox(
                    color: p.separator,
                    child: const SizedBox(height: 0.6, width: double.infinity),
                  ),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Simple hover-aware row container for Apple desktop and mobile lists.
class AppleHoverRow extends StatefulWidget {
  const AppleHoverRow({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.borderRadius,
    this.padding,
    this.desktop,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool? desktop;

  @override
  State<AppleHoverRow> createState() => _AppleHoverRowState();
}

class _AppleHoverRowState extends State<AppleHoverRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: widget.desktop);
    final enabled = widget.onTap != null;
    final bg = widget.selected
        ? p.selectionPill
        : (_hovered && enabled ? p.hover : Colors.transparent);

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 90),
          opacity: _pressed && enabled ? 0.65 : 1.0,
          child: AnimatedContainer(
            duration: AppleMotion.duration(context, AppleMotion.quick),
            curve: AppleMotion.curve,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: widget.borderRadius,
            ),
            child: widget.padding == null
                ? widget.child
                : Padding(padding: widget.padding!, child: widget.child),
          ),
        ),
      ),
    );
  }
}
