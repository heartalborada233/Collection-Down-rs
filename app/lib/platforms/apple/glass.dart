import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Colors;

import 'motion.dart';
import 'tokens.dart';

enum GlassVariant { regular, clear }

/// Liquid Glass container intended strictly for navigation and control layers.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.radius = AppleRadii.macSidebar,
    this.borderRadius,
    this.variant = GlassVariant.regular,
    this.padding,
    this.blurSigma = 24,
    this.shadow = true,
    this.border = true,
    this.desktop,
  });

  final Widget child;
  final double radius;
  final BorderRadius? borderRadius;
  final GlassVariant variant;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool shadow;
  final bool border;
  final bool? desktop;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: desktop);
    final br = borderRadius ?? BorderRadius.circular(radius);
    final isClear = variant == GlassVariant.clear;
    final fill = isClear ? p.glassClear : p.glassRegular;
    final hairline = isClear ? p.glassClearHairline : p.glassHairline;
    final useBlur = !p.highContrast && blurSigma > 0;

    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: br,
        border: border
            ? Border.all(color: hairline, width: p.highContrast ? 1.0 : 0.7)
            : null,
        gradient: !isClear && !p.highContrast
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(
                    p.glassTopHighlight.withValues(alpha: p.dark ? 0.14 : 0.35),
                    fill,
                  ),
                  fill,
                ],
                stops: const [0.0, 0.38],
              )
            : null,
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    final clipped = ClipRRect(
      borderRadius: br,
      child: useBlur
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: box,
            )
          : box,
    );

    if (!shadow || p.highContrast) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: Color(p.dark || isClear ? 0x52000000 : 0x16000000),
            blurRadius: isClear ? 22 : 24,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
          if (!p.dark && !isClear)
            const BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 4,
              offset: Offset(0, 1),
            ),
        ],
      ),
      child: clipped,
    );
  }
}

/// Pill-shaped floating toolbar or HUD control group.
class LiquidGlassCapsule extends StatelessWidget {
  const LiquidGlassCapsule({
    super.key,
    required this.child,
    this.variant = GlassVariant.regular,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    this.height,
    this.shadow = true,
    this.desktop,
  });

  final Widget child;
  final GlassVariant variant;
  final EdgeInsetsGeometry padding;
  final double? height;
  final bool shadow;
  final bool? desktop;

  @override
  Widget build(BuildContext context) {
    final surface = LiquidGlassSurface(
      radius: AppleRadii.capsule,
      variant: variant,
      padding: padding,
      shadow: shadow,
      desktop: desktop,
      child: child,
    );
    return height == null ? surface : SizedBox(height: height, child: surface);
  }
}

/// Interactive hover/press icon button with zero Material splash.
class LiquidGlassIconButton extends StatefulWidget {
  const LiquidGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 32,
    this.iconSize = 17,
    this.color,
    this.variant = GlassVariant.regular,
    this.standalone = false,
    this.desktop,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? color;
  final GlassVariant variant;
  final bool standalone;
  final bool? desktop;

  @override
  State<LiquidGlassIconButton> createState() => _LiquidGlassIconButtonState();
}

class _LiquidGlassIconButtonState extends State<LiquidGlassIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: widget.desktop);
    final enabled = widget.onPressed != null;
    final clear = widget.variant == GlassVariant.clear;
    final fg = widget.color ?? (clear ? const Color(0xFFF5F5F7) : p.label);
    final hoverColor = clear ? const Color(0x28FFFFFF) : p.hover;

    Widget content = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: !enabled ? 0.35 : (_pressed ? 0.55 : 1.0),
          child: AnimatedContainer(
            duration: AppleMotion.duration(context, AppleMotion.quick),
            curve: AppleMotion.curve,
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _hovered && enabled ? hoverColor : Colors.transparent,
            ),
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );

    if (widget.standalone) {
      content = LiquidGlassSurface(
        radius: AppleRadii.capsule,
        variant: widget.variant,
        desktop: widget.desktop,
        blurSigma: 20,
        child: content,
      );
    }

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      child: widget.tooltip != null && widget.tooltip!.isNotEmpty
          ? _SimpleTooltip(message: widget.tooltip!, child: content)
          : content,
    );
  }
}

/// Compact capsule text button used inside toolbars, nav bars, and action bars.
class LiquidGlassCapsuleButton extends StatefulWidget {
  const LiquidGlassCapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tinted = false,
    this.destructive = false,
    this.height = 30,
    this.horizontalPadding = 12,
    this.fontSize,
    this.standalone = false,
    this.desktop,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool tinted;
  final bool destructive;
  final double height;
  final double horizontalPadding;
  final double? fontSize;
  final bool standalone;
  final bool? desktop;

  @override
  State<LiquidGlassCapsuleButton> createState() =>
      _LiquidGlassCapsuleButtonState();
}

class _LiquidGlassCapsuleButtonState extends State<LiquidGlassCapsuleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: widget.desktop);
    final t = AppleTypography.of(context, desktop: widget.desktop);
    final enabled = widget.onPressed != null;

    final Color bg;
    final Color fg;
    if (widget.tinted) {
      final base = widget.destructive ? p.destructive : p.accentFill;
      bg = enabled ? base : p.fillSecondary;
      fg = enabled ? const Color(0xFFFFFFFF) : p.tertiaryLabel;
    } else {
      bg = _hovered && enabled ? p.hover : Colors.transparent;
      fg = !enabled
          ? p.tertiaryLabel
          : widget.destructive
          ? p.destructive
          : p.label;
    }

    Widget button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: _pressed && enabled ? 0.6 : 1.0,
          child: AnimatedContainer(
            duration: AppleMotion.duration(context, AppleMotion.quick),
            curve: AppleMotion.curve,
            height: widget.height,
            padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppleRadii.capsule),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    size: (widget.fontSize ?? 13) + 1,
                    color: fg,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.label,
                  textScaler: p.desktop
                      ? null
                      : MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.6),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: t.headline.copyWith(
                    fontSize: widget.fontSize ?? (p.desktop ? 12.5 : 14),
                    fontWeight: widget.tinted
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.standalone && !widget.tinted) {
      button = LiquidGlassSurface(
        radius: AppleRadii.capsule,
        desktop: widget.desktop,
        blurSigma: 20,
        child: button,
      );
    }

    return Semantics(button: true, enabled: enabled, child: button);
  }
}

/// Compact circular/pill badge for active download counts.
class AppleBadge extends StatelessWidget {
  const AppleBadge({
    super.key,
    required this.count,
    this.color,
    this.compact = false,
  });

  final int count;
  final Color? color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final visible = count > 0;
    final text = count > 99 ? '99+' : '$count';
    final bg = color ?? p.destructive;
    final minSize = compact ? 16.0 : 18.0;
    final dur = AppleMotion.duration(context, AppleMotion.quick);
    return AnimatedScale(
      scale: visible ? 1.0 : 0.0,
      duration: dur,
      curve: AppleMotion.curve,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: dur,
        child: visible
            ? Container(
                constraints: BoxConstraints(
                  minWidth: minSize,
                  minHeight: minSize,
                ),
                padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(AppleRadii.capsule),
                  border: p.highContrast
                      ? Border.all(color: const Color(0xFFFFFFFF), width: 1)
                      : null,
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    fontFamilyFallback: appleFontFallback,
                    fontSize: compact ? 10 : 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFFFFFFF),
                    height: 1.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    decoration: TextDecoration.none,
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _SimpleTooltip extends StatelessWidget {
  const _SimpleTooltip({required this.message, required this.child});
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
