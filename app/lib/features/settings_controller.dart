import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/bridge/api.dart' as api;
import '../core/model.dart';

final settingsControllerProvider = ChangeNotifierProvider<SettingsController>(
  (ref) => SettingsController(ref.read(appProvider)),
);

class SettingsController extends ChangeNotifier {
  SettingsController(this.model);
  final AppModel model;
  Preferences get value => model.settings;
  bool _disposed = false;
  String cacheSize = '正在计算…';
  Future<void>? _pending;

  void _update({
    String? directory,
    String? tree,
    String? theme,
    bool? overwrite,
    int? concurrent,
    int? connections,
    int? retries,
  }) {
    final current = value;
    final next = Preferences(
      directory: directory ?? current.directory,
      tree: tree ?? current.tree,
      theme: theme ?? current.theme,
      concurrent: concurrent ?? current.concurrent,
      connections: connections ?? current.connections,
      retries: retries ?? current.retries,
      overwrite: overwrite ?? current.overwrite,
      warning: '',
    );
    if (next == current) return;
    final write = model.save(next);
    notifyListeners();
    // All changes in a batch share one failure notification.
    if (identical(_pending, write)) return;
    _pending = write;
    unawaited(_observe(write));
  }

  Future<void> _observe(Future<void> write) async {
    try {
      await write;
    } catch (error) {
      if (_disposed) return;
      notifyListeners();
      model.tell('设置保存失败，已恢复上次保存的设置。${readable(error)}', failed: true);
    } finally {
      if (identical(_pending, write)) _pending = null;
    }
  }

  void setTheme(String theme) => _update(theme: theme);
  void setOverwrite(bool enabled) => _update(overwrite: enabled);
  void setConcurrent(int count) => _update(concurrent: count.clamp(1, 32));
  void setConnections(int count) => _update(connections: count.clamp(1, 16));
  void setRetries(int count) => _update(retries: count.clamp(0, 10));
  void clearTree() => _update(tree: '');

  Future<void> refreshCacheSize({bool clear = false}) async {
    try {
      final count = await api.cacheSize(clear: clear);
      if (!_disposed) {
        cacheSize = '${bytes(count)} / 512 MB';
        notifyListeners();
      }
    } catch (_) {
      if (!_disposed) {
        cacheSize = '无法读取缓存';
        notifyListeners();
      }
    }
  }

  Future<void> restoreDesktopDirectory() async {
    try {
      final base =
          await getDownloadsDirectory() ??
          await getApplicationSupportDirectory();
      if (!_disposed) _update(directory: p.join(base.path, 'Collection Down'));
    } catch (error) {
      if (!_disposed) model.tell(readable(error), failed: true);
    }
  }

  Future<void> chooseDirectory() async {
    try {
      if (!Platform.isAndroid) {
        final path = await getDirectoryPath();
        if (path != null && !_disposed) {
          _update(directory: path);
        }
        return;
      }
      final selected = await platform.invokeMethod<String>('pick');
      if (selected != null && !_disposed) {
        _update(tree: selected);
      }
    } catch (e) {
      if (!_disposed) model.tell(readable(e), failed: true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
