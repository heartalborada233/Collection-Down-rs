import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'motion.dart';
import 'scrolling.dart';

part 'picker.dart';

extension WindowsContext on BuildContext {
  f.FluentThemeData get fluent => f.FluentTheme.of(this);
  f.ResourceDictionary get colors => fluent.resources;
  f.Typography get type => fluent.typography;
  bool get contrast => MediaQuery.highContrastOf(this);
  Color get accent => contrast
      ? colors.textFillColorPrimary
      : fluent.accentColor.defaultBrushFor(fluent.brightness);
  Duration duration(Duration value) =>
      MediaQuery.disableAnimationsOf(this) ? Duration.zero : value;
  Color get secondary => colors.textFillColorSecondary;
  Color get flyoutFill => contrast
      ? colors.solidBackgroundFillColorBase
      : fluent.brightness == Brightness.dark
      ? const Color(0xff2c2c2c)
      : const Color(0xfffcfcfc);
  BorderSide get flyoutBorder => contrast
      ? cardBorder
      : BorderSide(color: colors.surfaceStrokeColorFlyout);
  TextStyle? get caption => type.caption?.copyWith(color: secondary);
  double scaled(double value) => MediaQuery.textScalerOf(this).scale(value);
  BorderSide get cardBorder =>
      BorderSide(color: colors.cardStrokeColorDefault, width: contrast ? 2 : 1);
}

// Segoe UI Variable has a real semibold face. The CJK fallback can map
// semibold to synthetic bold, so keep its original regular weight.
final _strongRuns = RegExp(r'[A-Za-z0-9]+');
Text titleText(String label, TextStyle? style, {int? maxLines}) {
  final runs = <TextSpan>[];
  var offset = 0;
  for (final m in _strongRuns.allMatches(label)) {
    if (m.start > offset) {
      runs.add(TextSpan(text: label.substring(offset, m.start)));
    }
    runs.add(
      TextSpan(
        text: m[0],
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
    offset = m.end;
  }
  final overflow = maxLines == null ? null : TextOverflow.ellipsis;
  if (runs.isEmpty) {
    return Text(label, style: style, maxLines: maxLines, overflow: overflow);
  }
  if (offset < label.length) runs.add(TextSpan(text: label.substring(offset)));
  return Text.rich(
    TextSpan(children: runs),
    semanticsLabel: label,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
  );
}

class Heading extends StatelessWidget {
  const Heading(this.label, {super.key, this.level = 2, this.maxLines});
  final String label;
  final int level;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Semantics(
    headingLevel: level,
    child: titleText(label, switch (level) {
      1 => context.type.title,
      2 => context.type.subtitle,
      _ => context.type.bodyStrong,
    }, maxLines: maxLines),
  );
}

WidgetStateProperty<BoxDecoration> inputDecoration(BuildContext c) =>
    WidgetStateProperty.resolveWith((states) {
      final r = c.colors;
      final dark = c.fluent.brightness == Brightness.dark;
      final focused = states.contains(WidgetState.focused);
      final disabled = states.contains(WidgetState.disabled);
      return BoxDecoration(
        color: disabled
            ? r.controlFillColorDisabled
            : focused
            ? r.controlFillColorInputActive
            : states.contains(WidgetState.hovered)
            ? r.controlFillColorSecondary
            : r.controlFillColorDefault,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: c.contrast
              ? r.controlStrokeColorDefault
              : dark
              ? const Color(0x0bffffff)
              : const Color(0x0f000000),
        ),
      );
    });

WidgetStateProperty<BoxDecoration> inputForegroundDecoration(BuildContext c) =>
    WidgetStateProperty.resolveWith((states) {
      final r = c.colors;
      final dark = c.fluent.brightness == Brightness.dark;
      if (states.contains(WidgetState.disabled)) {
        return const BoxDecoration();
      }
      if (states.contains(WidgetState.focused)) {
        return BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border(bottom: BorderSide(color: c.accent, width: 2)),
        );
      }
      return BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border(
          bottom: BorderSide(
            color: c.contrast
                ? r.controlStrongStrokeColorDefault
                : dark
                ? const Color(0x8affffff)
                : const Color(0x72000000),
            width: 1,
          ),
        ),
      );
    });

/// Shared card for a single task or related settings. Rows use a denser inset.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 8,
  });
  final double radius;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: context.colors.cardBackgroundFillColorDefault,
      border: Border.fromBorderSide(context.cardBorder),
    ),
    child: child,
  );
}

class Rule extends StatelessWidget {
  const Rule({super.key});
  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: context.colors.dividerStrokeColorDefault);
}

class Command extends StatelessWidget {
  const Command(
    this.label,
    this.icon,
    this.invoke, {
    super.key,
    this.primary = false,
    this.shortcut,
    this.iconOnly = false,
    this.focusNode,
    this.inactive = false,
    this.iconSize,
    this.iconBuilder,
  });
  final String label;
  final IconData icon;
  final VoidCallback? invoke;
  final bool primary, iconOnly, inactive;
  final double? iconSize;
  final Widget Function(Widget icon)? iconBuilder;
  final String? shortcut;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final button = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          height: 18,
          child: Center(child: Icon(icon, size: iconSize ?? 13.5)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Transform.translate(
            offset: const Offset(0, -0.5),
            child: Text(
              label,
              textAlign: TextAlign.center,
              textHeightBehavior: const TextHeightBehavior(
                applyHeightToFirstAscent: false,
                applyHeightToLastDescent: false,
              ),
            ),
          ),
        ),
      ],
    );
    final glyph = Icon(icon, size: iconSize ?? 16, semanticLabel: label);
    final result = iconOnly
        ? f.IconButton(
            focusNode: focusNode,
            onPressed: invoke,
            style: f.ButtonStyle(
              backgroundColor: invoke == null
                  ? const WidgetStatePropertyAll(Color(0x00000000))
                  : null,
              foregroundColor: inactive
                  ? WidgetStateProperty.resolveWith(
                      (states) =>
                          states.contains(WidgetState.hovered) ||
                              states.contains(WidgetState.pressed)
                          ? context.colors.textFillColorPrimary
                          : context.colors.textFillColorDisabled,
                    )
                  : null,
            ),
            icon: SizedBox.square(
              dimension: 16,
              child: Center(child: iconBuilder?.call(glyph) ?? glyph),
            ),
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: primary
                ? f.FilledButton(
                    focusNode: focusNode,
                    onPressed: invoke,
                    child: button,
                  )
                : f.Button(
                    focusNode: focusNode,
                    onPressed: invoke,
                    child: button,
                  ),
          );
    if (!iconOnly && shortcut == null) return result;
    return f.Tooltip(
      excludeFromSemantics: true,
      message: shortcut == null ? label : '$label ($shortcut)',
      child: result,
    );
  }
}

/// One focus stop per action, shared by cards, resource names and file links.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.onPressed,
    required this.child,
    this.selected,
    this.label,
    this.padding = const EdgeInsets.all(12),
    this.focusNode,
    this.outline = false,
    this.lift = true,
    this.transparent = false,
  });
  final VoidCallback onPressed;
  final Widget child;
  final bool? selected;
  final String? label;
  final EdgeInsetsGeometry padding;
  final FocusNode? focusNode;
  final bool outline, lift, transparent;
  @override
  Widget build(BuildContext context) {
    final r = context.colors;
    return f.HoverButton(
      onPressed: onPressed,
      focusNode: focusNode,
      builder: (c, states) {
        final hover = states.contains(WidgetState.hovered);
        final pressed = states.contains(WidgetState.pressed);
        final active = selected == true;
        final stroke = c.contrast && (active || hover || pressed)
            ? BorderSide(color: r.textFillColorPrimary, width: 2)
            : outline
            ? c.cardBorder
            : BorderSide.none;
        final row = Semantics(
          button: true,
          selected: selected,
          label: label,
          child: f.FocusBorder(
            focused: states.contains(WidgetState.focused),
            renderOutside: false,
            child: ControlFill(
              pressed: pressed,
              color: transparent
                  ? null
                  : pressed
                  ? r.subtleFillColorTertiary
                  : active || hover
                  ? r.subtleFillColorSecondary
                  : outline
                  ? r.cardBackgroundFillColorDefault
                  : null,
              radius: outline ? 8 : 4,
              border: Border.fromBorderSide(stroke),
              child: Padding(
                padding: outline
                    ? padding.add(EdgeInsets.all(c.cardBorder.width))
                    : padding,
                child: child,
              ),
            ),
          ),
        );
        if (!outline || !lift || MediaQuery.disableAnimationsOf(c)) return row;
        return TweenAnimationBuilder<double>(
          tween: Tween(
            end: pressed
                ? -.65
                : hover
                ? 1
                : 0,
          ),
          curve: WindowsMotion.control,
          duration: pressed ? WindowsMotion.press : WindowsMotion.lift,
          builder: (_, t, child) => Transform.translate(
            offset: Offset(0, -2 * math.max(0, t)),
            child: Transform.scale(
              scale: 1 + math.min(0, t) * .02,
              child: child,
            ),
          ),
          child: row,
        );
      },
    );
  }
}

class Announcement extends StatelessWidget {
  const Announcement(this.text, {super.key, this.style, this.align});
  final String text;
  final TextStyle? style;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Text(text, style: style, textAlign: align),
  );
}

/// A mutually exclusive view selector. Its width budget includes the text
/// metrics of every localized label and the inner spacing of each button.
class ViewSelector extends StatefulWidget {
  const ViewSelector({
    super.key,
    required this.name,
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final String name;
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<ViewSelector> createState() => _ViewSelectorState();
}

class _ViewSelectorState extends State<ViewSelector> {
  late final nodes = List.generate(
    widget.labels.length,
    (i) => FocusNode(
      debugLabel: '${widget.name} $i',
      skipTraversal: i != widget.index,
    ),
  );
  @override
  void didUpdateWidget(ViewSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      nodes[oldWidget.index].skipTraversal = true;
      nodes[widget.index].skipTraversal = false;
    }
  }

  @override
  void dispose() {
    for (final node in nodes) {
      node.dispose();
    }
    super.dispose();
  }

  void move(int by) {
    final next = (widget.index + by) % widget.labels.length;
    widget.onChanged(next);
    nodes[next].requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final style = context.type.bodyStrong;
    final measure = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final widths = <double>[];
    for (final label in labels) {
      measure.text = TextSpan(text: label, style: style);
      measure.layout();
      widths.add(measure.width.ceilToDouble() + 28);
    }
    final height = math.max(32.0, measure.height.ceilToDouble() + 12);
    measure.dispose();
    double offset(int count) =>
        widths.take(count).fold<double>(0, (a, b) => a + b);
    final needed = offset(labels.length);
    return LayoutBuilder(
      builder: (c, box) {
        if (box.maxWidth < needed) {
          return WindowsPicker<int>(
            label: widget.name,
            value: widget.index,
            choices: labels.asMap(),
            onChanged: widget.onChanged,
          );
        }
        final r = c.colors;
        final dark = c.fluent.brightness == Brightness.dark;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () => move(-1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () => move(1),
            const SingleActivator(LogicalKeyboardKey.home): () =>
                move(-widget.index),
            const SingleActivator(LogicalKeyboardKey.end): () =>
                move(labels.length - 1 - widget.index),
          },
          child: Semantics(
            container: true,
            label: widget.name,
            explicitChildNodes: true,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: SizedBox(
                width: needed,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: r.controlAltFillColorSecondary,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: c.contrast
                                ? r.controlStrokeColorDefault
                                : dark
                                ? const Color(0x08ffffff)
                                : const Color(0x08000000),
                          ),
                        ),
                      ),
                    ),
                    AnimatedPositionedDirectional(
                      start: offset(widget.index),
                      width: widths[widget.index],
                      top: 0,
                      bottom: 0,
                      duration: c.duration(WindowsMotion.dialog),
                      curve: WindowsMotion.enter,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: r.controlFillColorDefault,
                          shape: c.contrast
                              ? RoundedRectangleBorder(
                                  side: c.cardBorder,
                                  borderRadius: BorderRadius.circular(4),
                                )
                              : c.fluent.buttonTheme.defaultButtonStyle?.shape
                                        ?.resolve(const {}) ??
                                    f.ButtonThemeData.shapeBorder(c, const {}),
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 16,
                            height: 3,
                            margin: const EdgeInsets.only(bottom: 1.5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(1.5),
                              color: c.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (int i = 0; i < labels.length; i++)
                          SizedBox(
                            width: widths[i],
                            child: _option(c, labels[i], i),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _option(BuildContext c, String label, int i) {
    final active = i == widget.index;
    return f.HoverButton(
      focusNode: nodes[i],
      onPressed: () {
        widget.onChanged(i);
        nodes[i].requestFocus();
      },
      builder: (context, states) => Semantics(
        selected: active,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: f.FocusBorder(
          focused: states.contains(WidgetState.focused),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: ControlFill(
              pressed: states.contains(WidgetState.pressed),
              radius: 3,
              color: active
                  ? null
                  : states.contains(WidgetState.pressed)
                  ? c.colors.subtleFillColorTertiary
                  : states.contains(WidgetState.hovered)
                  ? c.colors.subtleFillColorSecondary
                  : null,
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: c.duration(WindowsMotion.feedback),
                  curve: WindowsMotion.control,
                  style: (active
                      ? c.type.bodyStrong
                      : c.type.body?.copyWith(color: c.secondary))!,
                  child: Text(label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(
    this.icon,
    this.title,
    this.description, {
    super.key,
    this.action,
  });
  final IconData icon;
  final String title, description;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: context.secondary),
          const SizedBox(height: 16),
          Announcement(
            title,
            style: context.type.subtitle,
            align: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.secondary),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

enum WindowsProgressState { active, paused, error }

/// WinUI 3 semantic ProgressBar with smooth determinate interpolation and
/// distinct active, paused (caution), and error (critical) tints.
class WindowsProgressBar extends StatelessWidget {
  const WindowsProgressBar({
    super.key,
    required this.value,
    this.state = WindowsProgressState.active,
  });

  final double? value;
  final WindowsProgressState state;

  @override
  Widget build(BuildContext c) {
    final activeColor = switch (state) {
      WindowsProgressState.active => c.accent,
      WindowsProgressState.paused =>
        c.contrast
            ? c.colors.textFillColorPrimary
            : c.colors.systemFillColorCaution,
      WindowsProgressState.error =>
        c.contrast
            ? c.colors.textFillColorPrimary
            : c.colors.systemFillColorCritical,
    };
    if (value == null) {
      return SizedBox(
        width: double.infinity,
        child: f.ProgressBar(value: null, activeColor: activeColor),
      );
    }
    final target = (value!.clamp(0.0, 1.0) * 100).toDouble();
    return SizedBox(
      width: double.infinity,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: target),
        duration: c.duration(WindowsMotion.feedback),
        curve: WindowsMotion.control,
        builder: (_, v, _) => f.ProgressBar(value: v, activeColor: activeColor),
      ),
    );
  }
}

class Waiting extends StatelessWidget {
  const Waiting(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(dimension: 30, child: f.ProgressRing()),
        const SizedBox(height: 12),
        Announcement(message),
      ],
    ),
  );
}
