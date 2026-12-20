import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Flutter's traditional mode includes both a mouse and a keyboard. Windows
/// keeps focus after a mouse dismissal, but only paints the ring for keys.
class WindowsFocusCues extends StatefulWidget {
  const WindowsFocusCues({super.key, required this.child});
  final Widget child;
  @override
  State<WindowsFocusCues> createState() => _WindowsFocusCuesState();
}

class _WindowsFocusCuesState extends State<WindowsFocusCues> {
  bool keyboard = true;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  bool _key(KeyEvent event) {
    if (event is KeyDownEvent && !keyboard) setState(() => keyboard = true);
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) {
      if (keyboard) setState(() => keyboard = false);
    },
    child: f.FocusTheme(
      data: keyboard
          ? const f.FocusThemeData()
          : const f.FocusThemeData(
              primaryBorder: BorderSide.none,
              secondaryBorder: BorderSide.none,
            ),
      child: widget.child,
    ),
  );
}
