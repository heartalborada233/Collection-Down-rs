import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/bridge/api.dart' show PreviewView;

/// Keep the system player in the same Flutter route as the file inspector.
class IosVideo extends StatefulWidget {
  const IosVideo(this.source, {required this.onFailed, super.key});

  final PreviewView source;
  final VoidCallback onFailed;

  @override
  State<IosVideo> createState() => _IosVideoState();
}

class _IosVideoState extends State<IosVideo> {
  static const _type = 'collection/ios-video';
  MethodChannel? _channel;
  Timer? _firstFrame;
  bool _failed = false;
  bool _ready = false;

  void _fallback() {
    if (!mounted || _failed) return;
    _failed = true;
    _firstFrame?.cancel();
    widget.onFailed();
  }

  Future<void> _created(int id) async {
    if (!mounted) return;
    final channel = _channel = MethodChannel('$_type/$id');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'failed') _fallback();
      if (call.method == 'ready' && mounted && !_failed && !_ready) {
        _firstFrame?.cancel();
        setState(() => _ready = true);
      }
    });
    _firstFrame = Timer(const Duration(seconds: 12), _fallback);
    try {
      await channel.invokeMethod<void>('play', {
        'location': widget.source.location,
        'agent': widget.source.agent,
      });
    } on PlatformException {
      _fallback();
    }
  }

  @override
  void dispose() {
    _firstFrame?.cancel();
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.only(top: 62),
      child: Stack(
        fit: StackFit.expand,
        children: [
          UiKitView(viewType: _type, onPlatformViewCreated: _created),
          if (!_ready)
            const IgnorePointer(
              child: Center(
                child: cu.CupertinoActivityIndicator(
                  radius: 14,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
