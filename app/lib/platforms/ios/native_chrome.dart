import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../apple/glass.dart';
import '../apple/motion.dart';
import '../apple/tokens.dart';

/// The Flutter fallback also powers the Windows iOS preview and widget tests.
class IosGlassGroup extends StatelessWidget {
  const IosGlassGroup({
    super.key,
    required this.radius,
    required this.padding,
    required this.child,
  });

  final double radius;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) {
      return LiquidGlassSurface(
        radius: radius,
        desktop: false,
        padding: padding,
        child: child,
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: IosChromeView(
                options: {'kind': 'surface', 'radius': radius},
              ),
            ),
          ),
        ),
        Padding(padding: padding, child: child),
      ],
    );
  }
}

/// The model owns selection. Send updates in place instead of rebuilding a
/// tab bar (and losing UIKit's focus and selection motion) on every change.
class IosChromeView extends StatefulWidget {
  const IosChromeView({super.key, required this.options, this.onActivate});

  final Map<String, Object> options;
  final ValueChanged<int?>? onActivate;

  @override
  State<IosChromeView> createState() => _IosChromeViewState();
}

class _IosChromeViewState extends State<IosChromeView> {
  static const _type = 'collection/ios-chrome';
  static final _directTouch = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };

  MethodChannel? _channel;
  Map<String, Object>? _sent;

  void _created(int id) {
    if (!mounted) return;
    _channel = MethodChannel('$_type/$id')
      ..setMethodCallHandler((call) async {
        if (mounted && call.method == 'activate') {
          widget.onActivate?.call(call.arguments as int?);
        }
      });
    _update();
  }

  void _update() {
    final options = {...widget.options, 'dark': ApplePalette.of(context).dark};
    if (_channel != null && !mapEquals(_sent, options)) {
      _sent = options;
      unawaited(_channel!.invokeMethod<void>('update', options));
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _update();
    return UiKitView(
      viewType: _type,
      // Floating navigation has no scrollable parent competing for touches.
      // Segments and switches are in lists and must still allow scrolling.
      gestureRecognizers: switch (widget.options['kind']) {
        'tabs' || 'button' => _directTouch,
        _ => const <Factory<OneSequenceGestureRecognizer>>{},
      },
      creationParams: {
        ...widget.options,
        'dark': ApplePalette.of(context).dark,
      },
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: _created,
    );
  }
}

class IosNavigationButton extends StatelessWidget {
  const IosNavigationButton({
    super.key,
    required this.symbol,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String symbol;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) {
      return LiquidGlassIconButton(
        icon: icon,
        tooltip: label,
        size: 44,
        iconSize: 21,
        standalone: true,
        desktop: false,
        onPressed: onPressed,
      );
    }
    return SizedBox.square(
      dimension: 44,
      child: IosChromeView(
        key: ValueKey(symbol),
        options: {'kind': 'button', 'symbol': symbol, 'label': label},
        onActivate: (_) => onPressed(),
      ),
    );
  }
}

/// A single, continuously moving selection for the iPad sidebar and the
/// desktop preview. A stadium keeps the ends concentric at every row height.
class IosSelectionTrack extends StatelessWidget {
  const IosSelectionTrack({
    super.key,
    required this.index,
    required this.color,
    required this.children,
    this.axis = Axis.horizontal,
  });

  final int index;
  final Color color;
  final Axis axis;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final vertical = axis == Axis.vertical;
    final position = children.length < 2
        ? 0.0
        : index * 2 / (children.length - 1) - 1;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedAlign(
          alignment: vertical
              ? AlignmentDirectional(0, position)
              : AlignmentDirectional(position, 0),
          duration: AppleMotion.duration(context, AppleMotion.standard),
          curve: AppleMotion.curve,
          child: FractionallySizedBox(
            widthFactor: vertical ? 1 : 1 / children.length,
            heightFactor: vertical ? 1 / children.length : 1,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: vertical ? 2 : 0),
              child: DecoratedBox(
                key: const ValueKey('ios-selection-pill'),
                decoration: ShapeDecoration(
                  color: color,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          ),
        ),
        Flex(
          direction: axis,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final item in children) Expanded(child: item)],
        ),
      ],
    );
  }
}

/// Use the system's sliding selector on-device. Its glass thumb follows a
/// finger while dragging and settles onto the selection when released.
class IosSegments extends StatelessWidget {
  const IosSegments(this.labels, this.index, this.select, {super.key});
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) {
    if (Platform.isIOS) {
      return SizedBox(
        height: 44,
        child: IosChromeView(
          options: {'kind': 'segments', 'selection': index, 'labels': labels},
          onActivate: (i) {
            if (i != null && i >= 0 && i < labels.length) select(i);
          },
        ),
      );
    }

    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: p.fillSecondary,
        shape: const StadiumBorder(),
      ),
      child: IosSelectionTrack(
        index: index,
        color: p.dark ? const Color(0xFF636366) : p.surface,
        children: [
          for (int i = 0; i < labels.length; i++)
            Semantics(
              button: true,
              selected: i == index,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => select(i),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        style: t.subheadline.copyWith(
                          fontSize: 14,
                          fontWeight: i == index
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
