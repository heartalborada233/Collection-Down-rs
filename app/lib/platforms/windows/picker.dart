part of 'controls.dart';

/// A short Fluent selector for theme, sort order and compact view choices.
/// Anchor the overlay on the original selection for the whole transition.
class WindowsPicker<T> extends StatefulWidget {
  const WindowsPicker({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
  });
  final String label;
  final T value;
  final Map<T, String> choices;
  final ValueChanged<T>? onChanged;

  @override
  State<WindowsPicker<T>> createState() => _WindowsPickerState<T>();
}

class _WindowsPickerState<T> extends State<WindowsPicker<T>>
    with SingleTickerProviderStateMixin {
  final overlay = OverlayPortalController();
  final trigger = FocusNode();
  final popup = FocusNode(skipTraversal: true);
  final scroll = WindowsScrollController(keepScrollOffset: false);
  late final motion = AnimationController(vsync: this);
  late final revealProgress = CurvedAnimation(
    parent: motion,
    curve: WindowsMotion.enter,
    reverseCurve: WindowsMotion.exit.flipped,
  );
  int active = 0, anchor = 0;
  bool closing = false;
  int get selected => widget.choices.keys.toList().indexOf(widget.value);
  double get rowHeight => 12 + context.scaled(20);

  @override
  void dispose() {
    revealProgress.dispose();
    motion.dispose();
    trigger.dispose();
    popup.dispose();
    scroll.dispose();
    super.dispose();
  }

  void reveal() {
    if (overlay.isShowing || widget.onChanged == null) return;
    anchor = active = math.max(0, selected);
    final disabled = MediaQuery.disableAnimationsOf(context);
    motion.duration = disabled
        ? Duration.zero
        : const Duration(milliseconds: 180);
    motion.reverseDuration = disabled
        ? Duration.zero
        : const Duration(milliseconds: 110);
    overlay.show();
    motion.forward(from: 0);
    _scrollActive();
    setState(() {});
  }

  void _scrollActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !overlay.isShowing || closing) return;
      popup.requestFocus();
      if (!scroll.hasClients) return;
      final top = active * rowHeight;
      final bottom = top + rowHeight;
      final p = scroll.position;
      if (top < p.pixels) {
        scroll.jumpTo(top);
      } else if (bottom > p.pixels + p.viewportDimension) {
        scroll.jumpTo(bottom - p.viewportDimension);
      }
    });
  }

  Future<void> dismiss({int? choice, bool? next}) async {
    if (closing || !overlay.isShowing) return;
    closing = true;
    if (choice != null && choice != selected) {
      widget.onChanged?.call(widget.choices.keys.elementAt(choice));
    }
    await motion.reverse();
    if (!mounted) return;
    closing = false;
    overlay.hide();
    trigger.requestFocus();
    // Traversal starts from the focused node in the scope. Let the overlay
    // leave the tree and the trigger regain focus before moving past it.
    if (next != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || overlay.isShowing || !trigger.hasFocus) return;
        if (next) {
          trigger.nextFocus();
        } else {
          trigger.previousFocus();
        }
      });
    }
    setState(() {});
  }

  KeyEventResult _handle(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final count = widget.choices.length;
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    final toggle =
        key == LogicalKeyboardKey.f4 ||
        ((up || down) && HardwareKeyboard.instance.isAltPressed);
    if (!overlay.isShowing) {
      if (toggle || up || down) {
        reveal();
      } else {
        return KeyEventResult.ignored;
      }
    } else if (key == LogicalKeyboardKey.escape || toggle) {
      dismiss();
    } else if (key == LogicalKeyboardKey.tab) {
      dismiss(next: !HardwareKeyboard.instance.isShiftPressed);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.numpadEnter) {
      dismiss(choice: active);
    } else {
      final int next;
      if (up || down) {
        next = (active + (up ? -1 : 1)).clamp(0, count - 1);
      } else if (key == LogicalKeyboardKey.home ||
          key == LogicalKeyboardKey.end) {
        next = key == LogicalKeyboardKey.home ? 0 : count - 1;
      } else {
        return KeyEventResult.ignored;
      }
      setState(() => active = next);
      _scrollActive();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext c) {
    final enabled = widget.onChanged != null;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handle,
      child: Semantics(
        label: widget.label,
        expanded: overlay.isShowing,
        enabled: enabled,
        button: true,
        child: OverlayPortal.overlayChildLayoutBuilder(
          controller: overlay,
          overlayChildBuilder: _popup,
          child: SizedBox(
            height: rowHeight,
            child: f.Button(
              focusNode: trigger,
              onPressed: enabled ? reveal : null,
              style: const f.ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 11),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.choices[widget.value] ?? '',
                      maxLines: 1,
                      textAlign: TextAlign.start,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    f.WindowsIcons.chevron_down,
                    size: 10,
                    color: enabled
                        ? c.secondary
                        : c.colors.textFillColorDisabled,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _popup(BuildContext c, OverlayChildLayoutInfo info) {
    final rect = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final r = c.colors;
    final count = widget.choices.length;
    final row = rowHeight;
    final width = math.min(rect.width + 8, info.overlaySize.width);
    final height = math.min(
      count * row + 8,
      math.max(0.0, info.overlaySize.height - 8),
    );
    final left = (rect.left - 4).clamp(0.0, info.overlaySize.width - width);
    final pivot = 4.0 + (anchor + .5) * row;
    final top = (rect.center.dy - pivot).clamp(
      4.0,
      math.max(4.0, info.overlaySize.height - height - 4),
    );
    final dark = c.fluent.brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: '关闭${widget.label}菜单',
            button: true,
            child: GestureDetector(
              onTap: dismiss,
              behavior: HitTestBehavior.opaque,
            ),
          ),
        ),
        Positioned(
          left: left,
          top: top.toDouble(),
          width: width,
          height: height,
          child: Focus(
            focusNode: popup,
            onKeyEvent: _handle,
            child: AnimatedBuilder(
              animation: motion,
              builder: (_, _) {
                final progress = revealProgress.value;
                return ClipRect(
                  clipper: _PickerReveal(
                    progress,
                    math.min(pivot, math.max(0.0, height - row / 2)),
                    row,
                  ),
                  child: Opacity(
                    opacity: progress,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.contrast
                            ? r.solidBackgroundFillColorBase
                            : dark
                            ? const Color(0xff2c2c2c)
                            : const Color(0xfffcfcfc),
                        border: Border.all(color: r.surfaceStrokeColorFlyout),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: c.contrast
                            ? null
                            : const [
                                BoxShadow(
                                  color: Color(0x38000000),
                                  blurRadius: 28,
                                  offset: Offset(0, 10),
                                ),
                                BoxShadow(
                                  color: Color(0x26000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Semantics(
                          container: true,
                          explicitChildNodes: true,
                          label: widget.label,
                          child: ListView.builder(
                            primary: false,
                            controller: scroll,
                            padding: EdgeInsets.zero,
                            itemExtent: row,
                            itemCount: count,
                            itemBuilder: (c, index) => Transform.translate(
                              offset: Offset(
                                0,
                                (anchor - index).sign *
                                    row *
                                    .14 *
                                    (1 - progress),
                              ),
                              child: _option(c, index),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(BuildContext c, int i) {
    final chosen = i == selected;
    final label = widget.choices.values.elementAt(i);
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      focused: active == i,
      focusable: true,
      liveRegion: active == i,
      child: f.HoverButton(
        focusEnabled: false,
        onPressed: () => dismiss(choice: i),
        builder: (c, states) {
          final pressed = states.contains(WidgetState.pressed);
          final highlighted = chosen || states.contains(WidgetState.hovered);
          final fill = pressed
              ? c.colors.subtleFillColorTertiary
              : highlighted
              ? c.colors.subtleFillColorSecondary
              : null;
          return f.FocusBorder(
            renderOutside: false,
            focused: active == i,
            child: ControlFill(
              color: fill,
              pressed: pressed,
              child: Row(
                children: [
                  SizedBox(
                    width: 3,
                    child: chosen
                        ? Center(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: pressed ? 0.625 : 1.0),
                              duration: c.duration(WindowsMotion.feedback),
                              curve: WindowsMotion.enter,
                              builder: (_, sy, child) =>
                                  Transform.scale(scaleY: sy, child: child),
                              child: Container(
                                width: 3,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: c.accent,
                                  borderRadius: BorderRadius.circular(1.5),
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.start,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PickerReveal extends CustomClipper<Rect> {
  const _PickerReveal(this.t, this.origin, this.row);
  final double t, origin, row;

  @override
  Rect getClip(Size size) {
    final top = origin - row / 2;
    final bottom = origin + row / 2;
    // Allow room outside the popup for its shadow.
    return Rect.fromLTRB(
      -48,
      top * (1 - t) - 48 * t,
      size.width + 48,
      bottom + (size.height + 48 - bottom) * t,
    );
  }

  @override
  bool shouldReclip(_PickerReveal old) =>
      t != old.t || origin != old.origin || row != old.row;
}
