import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../core/bridge/api.dart' as api;
import '../core/model.dart' show readable;

final updatesProvider = ChangeNotifierProvider<UpdateController>(
  (_) => UpdateController(),
);

/// App-scoped so leaving the settings page never restarts a check.
class UpdateController extends ChangeNotifier {
  api.UpdateView? view;
  bool checking = false, saving = false, notice = false;
  String error = '';
  bool _disposed = false;
  bool _started = false;
  int _revision = 0;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
    if (!_disposed && view?.automatic == true) {
      await check(manual: false);
    }
  }

  Future<void> refresh() async {
    if (checking || saving) return;
    final revision = ++_revision;
    try {
      final state = await api.getUpdateState();
      if (_disposed || revision != _revision) return;
      if (state.release?.version != view?.release?.version ||
          !state.automatic) {
        notice = false;
      }
      view = state;
    } catch (e) {
      if (revision != _revision) return;
      error = readable(e);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> check({bool manual = true}) async {
    if (checking || saving) return;
    _revision++;
    checking = true;
    error = '';
    notifyListeners();
    try {
      final result = await api.checkUpdates(manual: manual);
      if (_disposed) return;
      view = result;
      notice = result.notify;
    } catch (e) {
      // The message belongs on the settings page, never in a startup dialog.
      error = readable(e);
    } finally {
      checking = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _save(Future<api.UpdateView> Function() change) async {
    if (saving || checking) return;
    _revision++;
    saving = true;
    error = '';
    notifyListeners();
    try {
      view = await change();
      notice = false;
    } catch (e) {
      error = readable(e);
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> preferences({bool? automatic, bool? prereleases}) => _save(
    () => api.setUpdatePreferences(
      automatic: automatic,
      prereleases: prereleases,
    ),
  );

  Future<void> skip(String version) =>
      _save(() => api.skipUpdate(version: version));

  // The shared service already recorded today's reminder for this client.
  void later() {
    notice = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
