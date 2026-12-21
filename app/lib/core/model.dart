import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'bridge/api.dart' as api;
import 'bridge/api.dart'
    show Preferences, CatalogView, SearchHit, ResourceView, AssetView, TaskView;

export 'bridge/api.dart'
    show Preferences, CatalogView, ResourceView, AssetView, TaskView, SearchHit;

const platform = MethodChannel('collection/platform');
const modes = ['关键词', '收藏集 ID', '装扮 ID', 'CSV 查询'];
const types = ['原图', '视频', '动画及其他文件', '水印图', '水印视频'];
const hints = ['搜索收藏集或装扮', '输入收藏集 ID', '输入装扮或组件 ID', '筛选收藏集名称或 ID'];
const activeStates = {'waiting', 'running', 'rendering', 'exporting'};
const labels = {
  'waiting': '等待中',
  'running': '下载中',
  'rendering': '渲染中',
  'exporting': '导出中',
  'done': '已完成',
  'skipped': '已跳过',
  'failed': '下载失败',
  'paused': '已暂停',
  'cancelled': '已取消',
};

final initialProvider = Provider<Preferences>((_) => throw StateError('配置未加载'));
final appProvider = ChangeNotifierProvider<AppModel>(
  (ref) => AppModel(ref.read(initialProvider)),
);
final tasksProvider = StreamProvider<List<TaskView>>(
  (ref) => api.watchDownloads(),
);
final activeProvider = Provider<int>(
  (ref) =>
      ref
          .watch(tasksProvider)
          .value
          ?.where((t) => activeStates.contains(t.state))
          .length ??
      0,
);

String readable(Object exception) {
  final s = exception
      .toString()
      .replaceFirst(RegExp(r'^(Exception|AnyhowException|StateError):\s*'), '')
      .split('\n')
      .first;
  return s.replaceAll(RegExp(r'https?://[^\s]+'), '远程资源');
}

String bytes(int n) {
  if (n < 1024) return '$n B';
  var value = n / 1024;
  for (final unit in ['KB', 'MB', 'GB', 'TB']) {
    if (value < 1024 || unit == 'TB') {
      return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} $unit';
    }
    value /= 1024;
  }
  return '';
}

String publicDir(Preferences settings, {bool? android}) {
  if (!(android ?? Platform.isAndroid)) return settings.directory;
  if (settings.tree.isEmpty) return 'Download/Collection Down';
  return Uri.decodeComponent(settings.tree.split('/').last)
      .replaceFirst('primary:', '内部存储/');
}

class AppModel extends ChangeNotifier {
  AppModel(this.settings);
  Preferences settings;
  final query = TextEditingController();
  final focus = FocusNode();
  int tab = 0, mode = 0, page = 1, total = 0, _ticket = 0;
  String error = '', source = '', submitted = '', message = '';
  bool busy = false, searched = false, detail = false;
  bool messageError = false;
  // A revision identifies a new result set, independent of how many
  // batches have been appended to it.
  int searchRevision = 0;
  double searchOffset = 0;
  bool loadingMore = false, hasNext = false;
  String moreError = '';
  final _seen = <(bool, String)>{};
  SearchHit? target;
  CatalogView? catalog;
  List<SearchHit> hits = [];
  final List<(int, String)> recent = [];
  final _searches =
      <
        int,
        ({
          String input,
          String submitted,
          List<SearchHit> hits,
          int page,
          int total,
          String source,
          bool searched,
          bool hasNext,
          String moreError,
        })
      >{};
  final selected = <int>{}, folded = <int>{};
  int current = 0;
  Timer? _debounce, _notice;
  bool _closed = false;
  List<ResourceView> get rows => catalog?.rows ?? const [];
  bool get csv => mode == 3;
  bool get byId => mode == 1 || mode == 2;
  bool get canLoadMore => _canLoadMore(false);

  // A visible result pane may append pages after the catalog has settled.
  // The shared query ticket still prevents overlapping catalog requests.
  bool _canLoadMore(bool alongsideDetail) =>
      !_closed &&
      tab == 0 &&
      (!detail || alongsideDetail) &&
      !byId &&
      searched &&
      hasNext &&
      !busy &&
      !loadingMore &&
      error.isEmpty &&
      _debounce?.isActive != true;
  List<AssetView> get chosen => selected.expand((i) => rows[i].assets).toList();
  int get selectable => rows.where((r) => r.assets.isNotEmpty).length;
  String get title => tab == 1
      ? '下载管理'
      : tab == 2
      ? '设置'
      : detail
      ? (catalog?.title ?? target?.name ?? '资源详情')
      : '资源搜索';
  List<int> get visible {
    int? hidden;
    final result = <int>[];
    for (int i = 0; i < rows.length; i++) {
      if (hidden != null && rows[i].depth > hidden) continue;
      hidden = folded.contains(i) ? rows[i].depth : null;
      result.add(i);
    }
    return result;
  }

  bool group(int i) => i + 1 < rows.length && rows[i + 1].depth > rows[i].depth;
  Iterable<int> children(int i) sync* {
    for (
      int n = i;
      n < rows.length && (i == n || rows[n].depth > rows[i].depth);
      n++
    ) {
      if (rows[n].assets.isNotEmpty) yield n;
    }
  }

  /// Count the complete subtree, including files on the parent and entries
  /// hidden by a fold. Both the group label and checkbox use this snapshot.
  ({int count, int total, bool? checked}) selection(int i) {
    if (!group(i)) {
      final on = selected.contains(i);
      return (
        count: on ? 1 : 0,
        total: rows[i].assets.isEmpty ? 0 : 1,
        checked: on,
      );
    }
    var count = 0, total = 0;
    for (final child in children(i)) {
      total++;
      if (selected.contains(child)) count++;
    }
    return (
      count: count,
      total: total,
      checked: count == 0
          ? false
          : count == total
          ? true
          : null,
    );
  }

  bool? checked(int i) => selection(i).checked;

  void check(int i, {bool inspect = false}) {
    if (inspect && rows[i].assets.isNotEmpty) current = i;
    if (checked(i) == true) {
      selected.removeAll(children(i));
    } else {
      selected.addAll(children(i));
    }
    notifyListeners();
  }

  void selectAll(bool on) {
    selected.clear();
    if (on) {
      selected.addAll(
        Iterable<int>.generate(rows.length)
            .where((i) => rows[i].assets.isNotEmpty),
      );
    }
    notifyListeners();
  }

  void fold(int i) {
    if (!folded.remove(i)) folded.add(i);
    notifyListeners();
  }

  void foldAll() {
    if (folded.isEmpty) {
      folded.addAll(Iterable<int>.generate(rows.length).where(group));
    } else {
      folded.clear();
    }
    notifyListeners();
  }

  void selectRow(int i) {
    current = i;
    notifyListeners();
  }

  void navigate(int index) {
    tab = index;
    focus.unfocus();
    notifyListeners();
  }

  void back() {
    if (tab != 0) {
      navigate(0);
      return;
    }
    if (detail) {
      detail = false;
      error = '';
      cancel();
    }
  }

  void _interrupt() {
    _ticket++;
    _debounce?.cancel();
    if (busy || loadingMore) api.cancelQuery();
    busy = loadingMore = false;
  }

  void cancel() {
    // Keep an explicit way to continue after Esc, without immediately
    // starting the cancelled request again on the next layout.
    if (loadingMore) moreError = '已暂停加载';
    _interrupt();
    notifyListeners();
  }

  void tell(String text, {bool failed = false}) {
    if (_closed) return;
    message = text;
    messageError = failed;
    notifyListeners();
    _notice?.cancel();
    _notice = Timer(const Duration(seconds: 5), dismiss);
  }

  void dismiss() {
    message = '';
    notifyListeners();
  }

  void clearSearch() {
    changeMode(mode, text: '');
    focus.requestFocus();
  }

  void changeMode(
    int index, {
    String? text,
    bool submit = false,
    bool focusInput = true,
  }) {
    _interrupt();
    _searches[mode] = (
      input: query.text,
      submitted: submitted,
      hits: hits,
      page: page,
      total: total,
      source: source,
      searched: searched,
      hasNext: hasNext,
      moreError: moreError,
    );
    mode = index;
    final saved = text == null ? _searches[index] : null;
    final input = text ?? saved?.input ?? '';
    query.value = TextEditingValue(
      text: input,
      selection: TextSelection(baseOffset: 0, extentOffset: input.length),
    );
    page = saved?.page ?? 1;
    hits = saved?.hits ?? [];
    hasNext = saved?.hasNext ?? false;
    moreError = saved?.moreError ?? '';
    _seen
      ..clear()
      ..addAll(hits.map((hit) => (hit.suit, hit.id)));
    searchRevision++;
    searchOffset = 0;
    total = saved?.total ?? 0;
    submitted = saved?.submitted ?? '';
    error = '';
    source = saved?.source ?? '';
    searched = saved?.searched ?? false;
    detail = false;
    tab = 0;
    notifyListeners();
    if (submit || (csv && (!searched || input.trim() != submitted))) {
      run();
    } else if (focusInput) {
      focus.requestFocus();
    }
  }

  void changed(String text) {
    if (!csv) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () => run());
  }

  void remember(String key) {
    if (key.isEmpty || csv) return;
    recent.remove((mode, key));
    recent.insert(0, (mode, key));
    if (recent.length > 6) recent.removeLast();
  }

  Future<void> run({bool refresh = false}) async {
    _debounce?.cancel();
    final word = query.text.trim();
    if (!csv && word.isEmpty) {
      focus.requestFocus();
      return;
    }
    if (byId) {
      final value = word.length <= 20 && RegExp(r'^[0-9]+$').hasMatch(word)
          ? BigInt.tryParse(word)
          : null;
      if (value == null || value <= BigInt.zero || value.bitLength > 64) {
        error = '请输入有效的数字 ID';
        focus.requestFocus();
        notifyListeners();
        return;
      }
      remember(word);
      return open(
        SearchHit(
          id: word,
          name: '${mode == 2 ? '装扮' : '收藏集'} $word',
          suit: mode == 2,
          cover: '',
        ),
      );
    }
    if (!csv || refresh) focus.unfocus();
    if (busy || loadingMore) _interrupt();
    await _fetch(word, append: false, refresh: refresh);
  }

  Future<void> loadMore({
    bool retry = false,
    bool alongsideDetail = false,
  }) async {
    if (!_canLoadMore(alongsideDetail) || (moreError.isNotEmpty && !retry)) {
      return;
    }
    // The input may already contain a draft for the next search.
    await _fetch(submitted, append: true);
  }

  Future<void> _fetch(
    String word, {
    required bool append,
    bool refresh = false,
  }) async {
    final mine = ++_ticket;
    final at = append ? page + 1 : 1;
    if (append) {
      loadingMore = true;
      moreError = '';
    } else {
      busy = true;
      error = '';
    }
    notifyListeners();
    try {
      final List<SearchHit> batch;
      if (csv) {
        if (!append) {
          await api.loadArchive(refresh: refresh);
          if (_ticket != mine) return;
        }
        final result = await api.searchArchive(keyword: word, page: at);
        if (_ticket != mine) return;
        batch = result.results;
        source = result.source;
        total = result.total;
      } else {
        batch = await api.search(keyword: word, page: at);
        if (_ticket != mine) return;
        if (!append) remember(word);
      }
      if (!append) {
        searchRevision++;
        searchOffset = 0;
        _seen.clear();
        hits = [];
        moreError = '';
        submitted = word;
        searched = true;
      }
      final before = hits.length;
      for (final hit in batch) {
        if (_seen.add((hit.suit, hit.id))) hits.add(hit);
      }
      // Search may return a short page before the end, or repeat the
      // last page. The CSV index has a reliable, deduplicated total.
      final added = hits.length > before;
      hasNext = added && (!csv || hits.length < total);
      if (added || !append) page = at;
    } catch (e) {
      if (_ticket != mine) return;
      if (append) {
        moreError = readable(e);
        if (moreError.isEmpty) moreError = '加载更多结果失败';
      } else {
        error = readable(e);
      }
    } finally {
      if (_ticket == mine) {
        busy = loadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<void> open(SearchHit hit, {bool refresh = false}) async {
    _interrupt();
    focus.unfocus();
    final mine = ++_ticket;
    final keep = refresh ? {for (final i in selected) rows[i].key} : <String>{};
    target = hit;
    busy = true;
    error = '';
    detail = true;
    if (!refresh) {
      catalog = null;
      selected.clear();
      folded.clear();
      current = 0;
    }
    notifyListeners();
    try {
      final result = await api.getCatalog(
        id: hit.id,
        name: hit.name,
        suit: hit.suit,
      );
      if (_ticket != mine) return;
      catalog = result;
      folded.clear();
      selected.clear();
      current = rows.indexWhere((r) => r.assets.isNotEmpty);
      if (current < 0) current = 0;
      for (int i = 0; i < rows.length; i++) {
        if (keep.contains(rows[i].key) && rows[i].assets.isNotEmpty) {
          selected.add(i);
        }
      }
    } catch (e) {
      if (_ticket == mine) error = readable(e);
    } finally {
      if (_ticket == mine) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> reload() => detail && target != null
      ? open(target!, refresh: true)
      : run(refresh: true);
  Future<void> ensureService() async {
    if (!Platform.isAndroid) return;
    try {
      final allowed = await platform.invokeMethod<bool>('start');
      if (allowed == false) tell('允许通知后，可在通知栏查看下载进度');
    } catch (e) {
      await api.control(action: 'pause');
      tell('后台任务未启动，请重新继续 · ${readable(e)}', failed: true);
    }
  }

  Future<void> control(String action, [String? id]) async {
    try {
      final n = await api.control(action: action, id: id);
      if (action == 'background' || action == 'foreground') return;
      if (n == 0) {
        tell('没有可操作的任务');
        return;
      }
      if (action == 'retry' || action == 'resume') await ensureService();
    } catch (e) {
      tell(readable(e), failed: true);
    }
  }

  Future<void> enqueue(int version, List<int> indices) async {
    try {
      // Do not enqueue with stale limits or a previous destination.
      final pending = _settingsWrite;
      if (pending != null) await pending;
      if (_closed) return;
      final count = await api.enqueueDownloads(
        version: version,
        indices: indices,
      );
      if (count > 0) {
        tell('已加入 $count 个下载任务');
        navigate(1);
        await ensureService();
      } else {
        tell('所选资源已在队列中');
      }
    } catch (e) {
      tell(readable(e), failed: true);
    }
  }

  Future<void>? _settingsWrite;

  /// Apply edits immediately. A single writer coalesces changes received
  /// during a slow native save, even when the settings page is closed.
  Future<void> save(Preferences value) {
    if (value == settings) return _settingsWrite ?? Future.value();
    final previous = settings;
    settings = value;
    final write = _settingsWrite ??= Future<void>.microtask(
      () => _persistSettings(previous),
    );
    notifyListeners();
    return write;
  }

  Future<void> _persistSettings(Preferences saved) async {
    try {
      while (settings != saved) {
        final next = settings;
        try {
          await api.saveSettings(settings: next);
          saved = next;
        } catch (_) {
          if (next != settings) continue;
          settings = saved;
          if (!_closed) notifyListeners();
          rethrow;
        }
      }
    } finally {
      _settingsWrite = null;
    }
  }

  @override
  void dispose() {
    _closed = true;
    _interrupt();
    _notice?.cancel();
    query.dispose();
    focus.dispose();
    super.dispose();
  }
}
