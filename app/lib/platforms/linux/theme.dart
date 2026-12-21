import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// KDE Breeze Light / Dark color sets following the KDE HIG separation between
/// Window (chrome/sidebar/dialogs), Header (toolbar), and View (content/lists).
@immutable
class BreezePalette {
  const BreezePalette({
    required this.dark,
    required this.window,
    required this.header,
    required this.view,
    required this.alternateView,
    required this.accentButton,
    required this.focusBorder,
    required this.selectionFill,
    required this.hoverFill,
    required this.border,
    required this.text,
    required this.secondaryText,
    required this.positive,
    required this.warning,
    required this.negative,
  });

  static const double controlRadius = 4.0;
  static const double dialogRadius = 5.0;
  static const double progressRadius = 3.0;

  final bool dark;
  final Color window;
  final Color header;
  final Color view;
  final Color alternateView;
  final Color accentButton;
  final Color focusBorder;
  final Color selectionFill;
  final Color hoverFill;
  final Color border;
  final Color text;
  final Color secondaryText;
  final Color positive;
  final Color warning;
  final Color negative;

  static BreezePalette of(BuildContext context) =>
      forBrightness(Theme.of(context).brightness);

  static BreezePalette forBrightness(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const BreezePalette(
        dark: true,
        window: Color(0xFF2A2E32),
        header: Color(0xFF232629),
        view: Color(0xFF1B1E20),
        alternateView: Color(0xFF202326),
        accentButton: Color(0xFF3DAEE9),
        focusBorder: Color(0xFF3DAEE9),
        selectionFill: Color(0x363DAEE9),
        hoverFill: Color(0x203DAEE9),
        border: Color(0xFF4D5359),
        text: Color(0xFFEFF0F1),
        secondaryText: Color(0xFFA1A9B1),
        positive: Color(0xFF27AE60),
        warning: Color(0xFFF67400),
        negative: Color(0xFFDA4453),
      );
    }
    return const BreezePalette(
      dark: false,
      window: Color(0xFFEFF0F1),
      header: Color(0xFFDEE0E2),
      view: Color(0xFFFCFCFC),
      alternateView: Color(0xFFF7F7F7),
      accentButton: Color(0xFF006CA3),
      focusBorder: Color(0xFF3DAEE9),
      selectionFill: Color(0x2B3DAEE9),
      hoverFill: Color(0x183DAEE9),
      border: Color(0xFFBDC3C7),
      text: Color(0xFF232629),
      secondaryText: Color(0xFF616569),
      positive: Color(0xFF27AE60),
      warning: Color(0xFFF67400),
      negative: Color(0xFFDA4453),
    );
  }
}

/// KDE HIG flat ToolButton: transparent at rest, crisp 1px border & tint on hover.
class BreezeToolButton extends StatefulWidget {
  const BreezeToolButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.size = 32,
    this.iconSize = 18,
    this.color,
    this.bordered = false,
    this.backgroundColor,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final double iconSize;
  final Color? color;
  final bool bordered;
  final Color? backgroundColor;

  @override
  State<BreezeToolButton> createState() => _BreezeToolButtonState();
}

class _BreezeToolButtonState extends State<BreezeToolButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final enabled = widget.onPressed != null;
    final showFrame =
        enabled && (_hovered || _pressed || _focused || widget.bordered);
    final bg = !enabled
        ? Colors.transparent
        : _pressed
        ? pal.selectionFill
        : _hovered
        ? pal.hoverFill
        : (widget.backgroundColor ?? Colors.transparent);
    final borderColor = !enabled
        ? Colors.transparent
        : (_hovered || _pressed || _focused)
        ? pal.focusBorder
        : widget.bordered
        ? pal.border
        : Colors.transparent;
    final fg = widget.color ?? (enabled ? pal.text : pal.secondaryText);

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: InkWell(
            onFocusChange: (value) => setState(() => _focused = value),
            onHighlightChanged: (value) => setState(() => _pressed = value),
            canRequestFocus: enabled,
            borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
            onTap: widget.onPressed,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                width: widget.size,
                height: widget.size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(
                    BreezePalette.controlRadius,
                  ),
                  border: showFrame
                      ? Border.all(color: borderColor, width: 1)
                      : null,
                ),
                child: Icon(widget.icon, size: widget.iconSize, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact KDE Breeze count badge for sidebar destinations.
class BreezeBadge extends StatelessWidget {
  const BreezeBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final pal = BreezePalette.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: pal.accentButton,
        borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onPrimary,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Kirigami InlineMessage-style notification banner with 1px semantic border.
class BreezeInlineMessage extends StatelessWidget {
  const BreezeInlineMessage(
    this.text, {
    super.key,
    this.error = false,
    this.close,
    this.retry,
  });

  final String text;
  final bool error;
  final VoidCallback? close;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final tone = error ? pal.negative : pal.focusBorder;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: pal.dark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
          border: Border.all(color: tone, width: 1),
        ),
        child: Row(
          children: [
            Icon(
              error ? Icons.error_outline : Icons.info_outline,
              size: 18,
              color: tone,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: pal.text),
              ),
            ),
            if (retry != null) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: retry,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('重试'),
              ),
            ],
            if (close != null) ...[
              const SizedBox(width: 4),
              BreezeToolButton(
                icon: Icons.close,
                tooltip: '关闭',
                size: 26,
                iconSize: 15,
                onPressed: close,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Framed centered desktop dialog adhering to KDE Breeze dialog styling.
Future<T?> showBreezeDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 460,
  double maxHeight = 560,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: true,
    builder: (d) {
      final pal = BreezePalette.of(d);
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(d),
        },
        child: Focus(
          autofocus: true,
          child: Dialog(
            backgroundColor: pal.window,
            surfaceTintColor: Colors.transparent,
            elevation: 6,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BreezePalette.dialogRadius),
              side: BorderSide(color: pal.border, width: 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: maxHeight,
              ),
              child: builder(d),
            ),
          ),
        ),
      );
    },
  );
}

Future<bool> showBreezeConfirmDialog(
  BuildContext context, {
  required String title,
  required String explanation,
  String confirm = '确定',
  String cancel = '取消',
  bool destructive = false,
}) async {
  final result = await showBreezeDialog<bool>(
    context: context,
    maxWidth: 420,
    builder: (d) {
      final pal = BreezePalette.of(d);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  destructive
                      ? Icons.warning_amber_rounded
                      : Icons.help_outline,
                  size: 22,
                  color: destructive ? pal.negative : pal.accentButton,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: pal.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              explanation,
              style: TextStyle(fontSize: 13, color: pal.secondaryText),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(d, false),
                  child: Text(cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: pal.negative,
                          foregroundColor: Colors.white,
                        )
                      : null,
                  onPressed: () => Navigator.pop(d, true),
                  child: Text(confirm),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

enum BreezeProgressState { active, paused, error }

/// Crisp framed KDE Breeze progress bar (6px tall, 3px radius, 1px border).
class BreezeProgressBar extends StatefulWidget {
  const BreezeProgressBar({
    super.key,
    required this.value,
    this.state = BreezeProgressState.active,
  });

  final double? value;
  final BreezeProgressState state;

  @override
  State<BreezeProgressBar> createState() => _BreezeProgressBarState();
}

class _BreezeProgressBarState extends State<BreezeProgressBar>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  void _sync() {
    if (widget.value == null) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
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
  void didUpdateWidget(BreezeProgressBar oldWidget) {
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
    final pal = BreezePalette.of(context);
    final fill = switch (widget.state) {
      BreezeProgressState.active => pal.focusBorder,
      BreezeProgressState.paused => pal.warning,
      BreezeProgressState.error => pal.negative,
    };
    final reduced = MediaQuery.disableAnimationsOf(context);
    final dur = reduced ? Duration.zero : const Duration(milliseconds: 160);
    final innerRadius = BorderRadius.circular(BreezePalette.progressRadius - 1);

    return Container(
      height: 6,
      decoration: BoxDecoration(
        color: pal.window,
        borderRadius: BorderRadius.circular(BreezePalette.progressRadius),
        border: Border.all(color: pal.border, width: 1),
      ),
      child: ClipRRect(
        borderRadius: innerRadius,
        child: widget.value != null
            ? TweenAnimationBuilder<double>(
                tween: Tween<double>(end: widget.value!.clamp(0.0, 1.0)),
                duration: dur,
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: v,
                    child: AnimatedContainer(
                      duration: dur,
                      color: fill,
                      height: double.infinity,
                      width: double.infinity,
                    ),
                  ),
                ),
              )
            : reduced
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
                    child: ColoredBox(color: fill),
                  );
                },
              ),
      ),
    );
  }
}

/// Crisp Kirigami-style single-page entrance (160ms fade + 10px slide).
class BreezePageEntrance extends StatelessWidget {
  const BreezePageEntrance({
    super.key,
    required this.child,
    required this.detail,
  });

  final Widget child;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: RepaintBoundary(child: child),
      builder: (_, t, content) => Opacity(
        opacity: t,
        alwaysIncludeSemantics: true,
        child: Transform.translate(
          offset: detail
              ? Offset(12.0 * (1.0 - t), 0.0)
              : Offset(0.0, 6.0 * (1.0 - t)),
          child: content,
        ),
      ),
    );
  }
}
