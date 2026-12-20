import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';

import 'controls.dart';
import 'motion.dart';

/// Keep the same barrier, focus scope and keyboard dismissal for confirmation,
/// resource inspection and error details. The title bar stays outside the route.
Future<T?> showWindowsDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<T>(
    _DialogRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    ),
  );
}

class _DialogRoute<T> extends f.FluentDialogRoute<T> {
  _DialogRoute({
    required super.context,
    required super.builder,
    required super.themes,
  }) : reverseTransitionDuration = context.duration(WindowsMotion.dismiss),
       super(
         barrierDismissible: false,
         barrierColor: context.colors.smokeFillColorDefault,
         transitionDuration: context.duration(WindowsMotion.dialog),
         transitionBuilder: _transition,
       );

  @override
  final Duration reverseTransitionDuration;

  static Widget _transition(
    BuildContext c,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) {
    return WindowsSurfaceTransition(
      animation: animation,
      dialog: true,
      child: child,
    );
  }
}
