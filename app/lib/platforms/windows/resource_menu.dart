import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import 'controls.dart';
import 'motion.dart';

/// The list is virtualized. Each visible target owns its flyout and closes
/// with the row when the user filters or folds a group.
class ResourceMenu extends StatefulWidget {
  const ResourceMenu({
    super.key,
    required this.child,
    required this.checked,
    required this.selected,
    required this.name,
    required this.toggle,
    this.inspect,
    this.tile = false,
  });
  final Widget child;
  final bool checked, selected, tile;
  final String name;
  final VoidCallback toggle;
  final VoidCallback? inspect;

  @override
  State<ResourceMenu> createState() => _ResourceMenuState();
}

class _ResourceMenuState extends State<ResourceMenu> {
  final flyout = FlyoutController();
  bool hovered = false;

  @override
  void dispose() {
    flyout.dispose();
    super.dispose();
  }

  void showFromButton() {
    final row = context.findRenderObject()! as RenderBox;
    show(row.localToGlobal(Offset(row.size.width - 28, row.size.height / 2)));
  }

  Future<void> show(Offset point) async {
    if (flyout.isOpen) return;
    final previous = FocusManager.instance.primaryFocus;
    final nav = Navigator.of(context).context.findRenderObject()! as RenderBox;
    final selected = await flyout.showFlyout<int>(
      position: nav.globalToLocal(point),
      additionalOffset: 0,
      builder: (c) {
        MenuFlyoutItem option(String label, IconData icon, int id) =>
            MenuFlyoutItem(
              leading: Icon(icon),
              text: Text(label),
              closeAfterClick: false,
              onPressed: () => Navigator.of(c).pop(id),
            );
        return MenuFlyout(
          color: c.flyoutFill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: c.flyoutBorder,
          ),
          shadowColor: const Color(0x40000000),
          items: [
            option(
              widget.checked ? '取消选择' : '选择',
              widget.checked
                  ? WindowsIcons.clear_selection
                  : WindowsIcons.check_mark,
              0,
            ),
            if (widget.inspect != null) option('查看资源', WindowsIcons.view, 1),
            MenuFlyoutSeparator(),
            option('复制名称', WindowsIcons.copy, 2),
          ],
        );
      },
    );
    if (!mounted) return;
    if (previous?.context != null) previous?.requestFocus();
    switch (selected) {
      case 0:
        widget.toggle();
      case 1:
        widget.inspect?.call();
      case 2:
        await Clipboard.setData(ClipboardData(text: widget.name));
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f10, shift: true):
          showFromButton,
      const SingleActivator(LogicalKeyboardKey.contextMenu): showFromButton,
    },
    child: FlyoutTarget(
      controller: flyout,
      child: GestureDetector(
        onSecondaryTapUp: (event) => show(event.globalPosition),
        child: widget.tile
            ? widget.child
            : MouseRegion(
                onEnter: (_) => setState(() => hovered = true),
                onExit: (_) => setState(() => hovered = false),
                child: ControlFill(
                  key: const ValueKey('resource-highlight'),
                  color: widget.selected && hovered
                      ? context.colors.subtleFillColorTertiary
                      : widget.selected || hovered
                      ? context.colors.subtleFillColorSecondary
                      : null,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Row(
                      children: [
                        Expanded(child: widget.child),
                        Command(
                          '更多操作',
                          WindowsIcons.more,
                          showFromButton,
                          iconOnly: true,
                          shortcut: 'Shift+F10',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    ),
  );
}
