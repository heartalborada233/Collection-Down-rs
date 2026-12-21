import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../apple/tokens.dart';
import 'native_window.dart';

/// Empty views use a system-sized SwiftUI button on the Mac. The Flutter
/// version also works in the Windows preview and inside Flutter sheets.
class MacActionButton extends StatelessWidget {
  const MacActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.emptyState = false,
    this.symbol,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool emptyState;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    if (emptyState && onPressed != null && NativeMacWindow.present(context)) {
      return _SystemButton(
        key: ValueKey((label, symbol)),
        label: label,
        symbol: symbol,
        onPressed: onPressed!,
      );
    }
    final p = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final color = onPressed == null
        ? p.tertiaryLabel
        : primary
        ? const Color(0xFFFFFFFF)
        : p.label;
    return cu.CupertinoButton(
      color: primary ? p.accent : p.selectionPill,
      disabledColor: p.fillSecondary,
      foregroundColor: color,
      borderRadius: BorderRadius.circular(AppleRadii.capsule),
      minimumSize: Size(66, emptyState ? 34 : 28),
      padding: EdgeInsets.symmetric(
        horizontal: emptyState ? 18 : 13,
        vertical: emptyState ? 8 : 5,
      ),
      onPressed: onPressed,
      child: Text(
        label,
        style: t.body.copyWith(color: color, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _SystemButton extends StatefulWidget {
  const _SystemButton({
    super.key,
    required this.label,
    required this.symbol,
    required this.onPressed,
  });

  final String label;
  final String? symbol;
  final VoidCallback onPressed;

  @override
  State<_SystemButton> createState() => _SystemButtonState();
}

class _SystemButtonState extends State<_SystemButton> {
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Flutter's accessibility tree doesn't expose the hosted SwiftUI label.
    return Semantics(
      button: true,
      label: widget.label,
      onTap: _press,
      excludeSemantics: true,
      child: SizedBox(
        width: 160,
        height: 44,
        child: AppKitView(
          viewType: 'collection/button',
          creationParams: {
            'title': widget.label,
            if (widget.symbol != null) 'symbol': widget.symbol!,
          },
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: (id) {
            _channel = MethodChannel('collection/button/$id')
              ..setMethodCallHandler((call) async {
                if (call.method == 'press') _press();
              });
          },
        ),
      ),
    );
  }

  void _press() {
    if (mounted && ModalRoute.isCurrentOf(context) != false) {
      widget.onPressed();
    }
  }
}
