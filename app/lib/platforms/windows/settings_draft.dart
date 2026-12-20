import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../core/model.dart';

final draftProvider = ChangeNotifierProvider<SettingsDraft>(
  (ref) => SettingsDraft(ref.read(appProvider)),
);

enum TransferLimit {
  concurrent('并发文件数', 1, 32),
  connections('单文件连接数', 1, 16),
  retries('失败重试次数', 0, 10);

  const TransferLimit(this.label, this.min, this.max);
  final String label;
  final int min, max;
  bool accepts(int? n) => n != null && n >= min && n <= max;
  int from(Preferences p) => switch (this) {
    concurrent => p.concurrent,
    connections => p.connections,
    retries => p.retries,
  };
}

/// Persist valid edits, while incomplete numbers stay in the editor. Only
/// one write may run at a time. A newer edit must always win over a slow one.
class SettingsDraft extends ChangeNotifier {
  SettingsDraft(this.model) : saved = model.settings {
    _load();
  }

  final AppModel model;
  Preferences saved;
  late String directory, theme;
  late bool overwrite;
  final _inputs = <TransferLimit, String>{};
  final _errors = <TransferLimit>{};
  Timer? _delay;
  Future<void>? _write;
  bool _disposed = false;
  String failure = '';
  int revision = 0;

  int? number(TransferLimit limit) => int.tryParse(_inputs[limit]!);
  bool hasError(TransferLimit limit) => _errors.contains(limit);
  int get errorCount => _errors.length;
  bool get saving => _write != null;
  bool get dirty =>
      saving ||
      theme != saved.theme ||
      directory != saved.directory ||
      overwrite != saved.overwrite ||
      TransferLimit.values.any((l) => number(l) != l.from(saved));

  void _load() {
    revision++;
    directory = saved.directory;
    theme = saved.theme;
    overwrite = saved.overwrite;
    for (final l in TransferLimit.values) {
      _inputs[l] = l.from(saved).toString();
    }
    _errors.clear();
    failure = '';
  }

  void reset() {
    if (saving) return;
    _delay?.cancel();
    _load();
    notifyListeners();
  }

  void update({String? directory, String? theme, bool? overwrite}) {
    this.directory = directory ?? this.directory;
    this.theme = theme ?? this.theme;
    this.overwrite = overwrite ?? this.overwrite;
    unawaited(flush());
  }

  void edit(TransferLimit limit, String text, {bool commit = false}) {
    _inputs[limit] = text;
    _errors.remove(limit);
    _delay?.cancel();
    if (commit) {
      unawaited(flush());
    } else {
      _delay = Timer(const Duration(milliseconds: 400), flush);
      notifyListeners();
    }
  }

  int _validOrSaved(TransferLimit limit) {
    final value = number(limit);
    return limit.accepts(value) ? value! : limit.from(saved);
  }

  Future<void> flush() {
    _delay?.cancel();
    _errors
      ..clear()
      ..addAll(TransferLimit.values.where((l) => !l.accepts(number(l))));
    failure = '';
    final work = _write ??= Future<void>.microtask(_persist).whenComplete(() {
      _write = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
    return work;
  }

  Future<void> _persist() async {
    while (!_disposed) {
      final value = Preferences(
        directory: directory,
        tree: saved.tree,
        theme: theme,
        concurrent: _validOrSaved(TransferLimit.concurrent),
        connections: _validOrSaved(TransferLimit.connections),
        retries: _validOrSaved(TransferLimit.retries),
        overwrite: overwrite,
        warning: '',
      );
      if (value.directory == saved.directory &&
          value.theme == saved.theme &&
          value.overwrite == saved.overwrite &&
          TransferLimit.values.every((l) => l.from(value) == l.from(saved))) {
        return;
      }
      try {
        await model.save(value, announce: false);
        saved = value;
      } catch (e) {
        failure = readable(e);
        return;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _delay?.cancel();
    super.dispose();
  }
}
