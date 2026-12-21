import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/model.dart';
import '../../shared/share.dart';

/// The native sidebar and toolbar are outside the Flutter navigator. Keep
/// navigation and query state in AppModel, including changes from QR codes.
class NativeMacWindow extends ConsumerStatefulWidget {
  const NativeMacWindow({super.key, required this.child});

  static const channel = MethodChannel('collection/macos');

  static bool present(BuildContext context) =>
      context.findAncestorWidgetOfExactType<NativeMacWindow>() != null;

  final Widget child;

  @override
  ConsumerState<NativeMacWindow> createState() => _NativeMacWindowState();
}

class _NativeMacWindowState extends ConsumerState<NativeMacWindow> {
  Map<String, Object>? _last;

  @override
  void initState() {
    super.initState();
    NativeMacWindow.channel.setMethodCallHandler(_command);
  }

  @override
  void dispose() {
    NativeMacWindow.channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _command(MethodCall call) async {
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    final model = ref.read(appProvider);
    switch (call.method) {
      case 'mode':
        final mode = call.arguments as int;
        if (mode == model.mode) {
          model.navigate(0);
          if (model.detail) model.back();
        } else {
          model.changeMode(mode, focusInput: false);
        }
      case 'tab':
        model.navigate(call.arguments as int);
      case 'focusSearch':
        model.navigate(0);
        if (model.detail) model.back();
      case 'edit':
      case 'submit':
        // Removing a focused NSSearchField can finish an edit after the
        // detail request has begun. Don't let it cancel the new request.
        if (model.tab != 0 || model.detail) return;
        final text = call.arguments as String;
        if (call.method == 'edit' && text == model.query.text) return;
        model.query.text = text;
        if (text.isEmpty && !model.csv) {
          model.changeMode(model.mode, text: '', focusInput: false);
        } else if (call.method == 'submit') {
          await model.run();
        } else {
          model.changed(text);
        }
      case 'reload':
        if (model.busy) {
          model.cancel();
        } else {
          await model.reload();
        }
      case 'back':
        model.back();
      case 'qr':
        await ref.read(shareProvider).choose();
      case 'folder':
        final directory = model.settings.directory;
        try {
          if (!await Directory(directory).exists()) {
            throw Exception('下载文件夹尚未创建');
          }
          final result = await Process.run('/usr/bin/open', [directory]);
          if (result.exitCode != 0) throw Exception('无法打开下载文件夹');
        } catch (error) {
          model.tell(readable(error), failed: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(appProvider);
    final state = <String, Object>{
      'tab': m.tab,
      'mode': m.mode,
      'title': m.tab == 0 && !m.detail && m.mode != 0 ? modes[m.mode] : m.title,
      'detail': m.detail,
      'query': m.query.text,
      'placeholder': hints[m.mode],
      'active': ref.watch(activeProvider),
      'busy': m.busy,
      'theme': m.settings.theme,
      'enabled': ModalRoute.isCurrentOf(context) != false,
    };
    if (!mapEquals(_last, state)) {
      _last = state;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_last, state)) {
          unawaited(NativeMacWindow.channel.invokeMethod<void>('sync', state));
        }
      });
    }
    return widget.child;
  }
}
