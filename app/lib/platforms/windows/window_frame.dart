import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../shared/brand.dart';
import 'controls.dart';
import 'motion.dart';

/// Keep the caption outside the route stack so dialogs don't cover window
/// commands. The native hit-test mirrors the 48 / 88 / 46 logical dimensions.
class WindowFrame extends StatefulWidget {
  const WindowFrame({
    super.key,
    required this.flags,
    required this.child,
    required this.menu,
    required this.back,
  });
  final ValueNotifier<int> flags;
  final Widget child;
  final VoidCallback menu, back;
  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> {
  // Tooltips for caption controls need an overlay above the app's Navigator.
  late final entry = OverlayEntry(
    builder: (context) => ValueListenableBuilder<int>(
      valueListenable: widget.flags,
      child: widget.child,
      builder: (c, flags, child) => ColoredBox(
        color: c.fluent.micaBackgroundColor,
        child: Column(
          children: [
            if (flags & 4 == 0)
              _Caption(flags: flags, menu: widget.menu, back: widget.back),
            // A route uses BlockSemantics. Keep its boundary separate so the
            // caption stays reachable by Windows assistive technology.
            Expanded(child: Semantics(container: true, child: child!)),
          ],
        ),
      ),
    ),
  );

  @override
  void didUpdateWidget(WindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext c) => Overlay(initialEntries: [entry]);
}

class _Caption extends ConsumerWidget {
  const _Caption({required this.flags, required this.menu, required this.back});
  final int flags;
  final VoidCallback menu, back;

  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final active = flags & 1 != 0;
    final maximized = flags & 2 != 0;
    final canBack = ref.watch(
      appProvider.select((m) => m.detail || m.tab != 0),
    );
    final foreground = active || c.contrast
        ? c.colors.textFillColorPrimary
        : c.colors.textFillColorDisabled;
    Widget captionButton(String action, String label, int code) {
      final closing = action == 'close';
      final hoverMax = action == 'maximize' && flags & 8 != 0;
      return f.Tooltip(
        message: closing ? '关闭 (Alt+F4)' : label,
        excludeFromSemantics: true,
        child: f.HoverButton(
          onPressed: () => platform.invokeMethod<void>('caption', action),
          builder: (context, states) {
            final hover = hoverMax || states.contains(WidgetState.hovered);
            final pressed = states.contains(WidgetState.pressed);
            final engaged = hover || pressed;
            final danger = closing && engaged;
            final Color? fill = c.contrast && engaged
                ? c.fluent.accentColor
                : danger
                ? const Color(0xffc42b1c).withValues(alpha: pressed ? .86 : 1)
                : pressed
                ? c.colors.subtleFillColorTertiary
                : hover
                ? c.colors.subtleFillColorSecondary
                : null;
            final ink = c.contrast && engaged
                ? c.colors.textOnAccentFillColorPrimary
                : danger
                ? const Color(0xffffffff)
                : engaged
                ? c.colors.textFillColorPrimary
                : foreground;
            return Semantics(
              label: label,
              button: true,
              child: f.FocusBorder(
                focused: states.contains(WidgetState.focused),
                renderOutside: false,
                child: ControlFill(
                  radius: 0,
                  pressed: pressed,
                  color: fill,
                  child: SizedBox(
                    width: 46,
                    height: 48,
                    child: Center(
                      child: ExcludeSemantics(
                        child: Text(
                          String.fromCharCode(code),
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontFamily: 'Segoe Fluent Icons',
                            fontFamilyFallback: const ['Segoe MDL2 Assets'],
                            fontSize: 10,
                            height: 1,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    // DWM can paint its original glyphs underneath an extended glass frame.
    // Fade to the opaque base beneath the three custom caption buttons.
    final base = c.colors.solidBackgroundFillColorBase;
    return SizedBox(
      height: 48,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 146,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [base.withValues(alpha: 0), base, base],
                  stops: const [0, .05, 1],
                ),
              ),
            ),
          ),
          Row(
            children: [
              SizedBox(
                width: 48,
                child: Center(
                  child: _CaptionCommand(
                    back: true,
                    invoke: canBack ? back : null,
                    inactive: !active && !c.contrast,
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: _CaptionCommand(
                    back: false,
                    invoke: menu,
                    inactive: !active && !c.contrast,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const CustomPaint(size: Size.square(20), painter: WindowsMark()),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Collection Down',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.type.caption?.copyWith(color: foreground),
                ),
              ),
              const SizedBox(width: 12),
              captionButton('minimize', '最小化', 0xe921),
              captionButton(
                'maximize',
                maximized ? '还原' : '最大化',
                maximized ? 0xe923 : 0xe922,
              ),
              captionButton('close', '关闭', 0xe8bb),
            ],
          ),
        ],
      ),
    );
  }
}

/// Animate just the glyph. The Fluent button keeps its focus, target size and
/// keyboard activation while the arrow or menu bars rebound on release.
class _CaptionCommand extends StatefulWidget {
  const _CaptionCommand({
    required this.back,
    required this.invoke,
    required this.inactive,
  });
  final bool back, inactive;
  final VoidCallback? invoke;

  @override
  State<_CaptionCommand> createState() => _CaptionCommandState();
}

class _CaptionCommandState extends State<_CaptionCommand>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 330),
  );

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final back = widget.back;
    final invoke = widget.invoke;
    final animate = invoke != null && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: !animate ? null : (_) => pulse.value = 1,
      onPointerUp: !animate ? null : (_) => pulse.reverse(),
      onPointerCancel: !animate ? null : (_) => pulse.reverse(),
      child: Command(
        back ? '返回搜索' : '导航菜单',
        back ? f.WindowsIcons.back : f.WindowsIcons.global_nav_button,
        invoke == null
            ? null
            : () {
                if (animate && pulse.isDismissed) pulse.reverse(from: 1);
                invoke();
              },
        iconOnly: true,
        iconSize: back ? 12 : 14,
        inactive: widget.inactive,
        shortcut: back ? 'Alt+←' : 'Alt+M',
        iconBuilder: !animate
            ? null
            : (icon) => AnimatedBuilder(
                animation: pulse,
                child: icon,
                builder: (_, child) {
                  final t = WindowsMotion.easeInOut.transform(pulse.value);
                  return Transform.translate(
                    offset: Offset(back ? 1.4 * t : 0, 0),
                    child: Transform.scale(
                      scaleX: 1 - (back ? .32 : .48) * t,
                      child: child,
                    ),
                  );
                },
              ),
      ),
    );
  }
}
