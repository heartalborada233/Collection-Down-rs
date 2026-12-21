import 'package:path/path.dart' as p;

import '../core/bridge/api.dart' as api;
import '../core/model.dart';
import 'task_actions.dart';

List<String> _segments(String relative) => relative
    .split(RegExp(r'[/\\]+'))
    .where((s) => s.isNotEmpty)
    .toList(growable: false);

/// Aggregates individual file [TaskView] records belonging to the same root
/// folder (e.g., `收藏集-106726`, `主题-67861`) into one collapsible download group.
class TaskGroup {
  TaskGroup({required this.key, required this.tasks});

  final String key;
  final List<TaskView> tasks;

  int get count => tasks.length;

  List<TaskView> get activeTasks =>
      tasks.where((t) => activeStates.contains(t.state)).toList(growable: false);

  List<TaskView> get pausableTasks => tasks
      .where((t) => activeStates.contains(t.state) && t.state != 'exporting')
      .toList(growable: false);

  List<TaskView> get pausedTasks =>
      tasks.where((t) => t.state == 'paused').toList(growable: false);

  List<TaskView> get doneTasks =>
      tasks.where((t) => finished.contains(t.state)).toList(growable: false);

  List<TaskView> get failedTasks =>
      tasks.where((t) => t.state == 'failed').toList(growable: false);

  List<TaskView> get clearableTasks => tasks
      .where((t) => !activeStates.contains(t.state) && t.state != 'paused')
      .toList(growable: false);

  int get activeCount => activeTasks.length;
  int get pausedCount => pausedTasks.length;
  int get doneCount => doneTasks.length;
  int get failedCount => failedTasks.length;

  bool get isActive => activeCount > 0;
  bool get isPaused => !isActive && pausedCount > 0;
  bool get isFailed => !isActive && !isPaused && failedCount > 0;
  bool get isDone => count > 0 && doneCount == count;

  bool get canPause => pausableTasks.isNotEmpty;
  bool get canResume => pausedTasks.isNotEmpty;
  bool get canRetry => tasks.any((t) => t.state == 'failed');

  Future<void> retryFailed(AppModel model) =>
      controlGroup(model, 'retry', failedTasks);

  bool get canCancel => pausableTasks.isNotEmpty || pausedTasks.isNotEmpty;
  bool get canOpenFolder => doneTasks.isNotEmpty;
  bool get canClear => clearableTasks.isNotEmpty;

  int get speed => activeTasks.fold<int>(0, (sum, t) => sum + t.speed);

  int get writtenBytes =>
      tasks.where((t) => t.total > 0).fold<int>(0, (sum, t) => sum + t.written);

  int get totalBytes =>
      tasks.where((t) => t.total > 0).fold<int>(0, (sum, t) => sum + t.total);

  bool get hasDeterminateTotal =>
      totalBytes > 0 ||
      tasks.any((t) => t.frames > 0) ||
      tasks.every((t) => finished.contains(t.state) || t.state == 'paused');

  double? get fraction {
    if (tasks.isEmpty) return 0;
    final hasIndeterminateActive = activeTasks.any(
      (t) => t.total <= 0 && t.frames <= 0,
    );
    if (hasIndeterminateActive && totalBytes <= 0 && doneCount == 0) {
      return null;
    }
    double total = 0;
    for (final t in tasks) {
      if (finished.contains(t.state)) {
        total += 1.0;
      } else {
        total += t.fraction.clamp(0.0, 1.0);
      }
    }
    return (total / tasks.length).clamp(0.0, 1.0);
  }

  /// Common second path segment when every file in the group shares it.
  String get subtitle {
    if (tasks.isEmpty) return '';
    String? common;
    for (final t in tasks) {
      final segs = _segments(t.relative);
      if (segs.length < 3) return '';
      if (common == null) {
        common = segs[1];
      } else if (common != segs[1]) {
        return '';
      }
    }
    return common ?? '';
  }

  String get statusLabel {
    if (activeCount > 0) {
      if (activeTasks.every((t) => t.state == 'exporting')) return '导出中';
      if (activeTasks.every((t) => t.state == 'rendering')) return '渲染中';
      if (activeTasks.every((t) => t.state == 'waiting')) return '等待中';
      return '下载中';
    }
    if (pausedCount > 0) return '已暂停';
    if (failedCount > 0) return '下载失败';
    if (doneCount == count) return '已完成';
    return '已取消';
  }

  String get summaryLine {
    final parts = <String>[];
    if (isActive) {
      parts.add('$activeCount / $count 项');
      if (pausedCount > 0) parts.add('暂停 $pausedCount');
      if (failedCount > 0) parts.add('失败 $failedCount');
    } else if (isPaused) {
      parts.add('$pausedCount / $count 项');
      if (doneCount > 0) parts.add('已完成 $doneCount');
    } else if (failedCount > 0) {
      parts.add('$failedCount / $count 项');
      if (doneCount > 0) parts.add('已完成 $doneCount');
    } else {
      parts.add('$count 项');
    }
    return parts.join('  ·  ');
  }

  String get failedSummary {
    final failed = failedTasks;
    if (failed.isEmpty) return '';
    return failed
        .map((t) {
          final name = p.basename(t.relative);
          final err = t.error.trim();
          return err.isEmpty ? name : '$name\n$err';
        })
        .join('\n\n');
  }

  /// Strips the leading root group segment so child rows stay concise.
  String childDisplayPath(TaskView task) {
    final segs = _segments(task.relative);
    if (segs.length <= 2) return '';
    final start = segs.first == key ? 1 : 0;
    final dirSegs = segs.sublist(start, segs.length - 1);
    return dirSegs.join('/');
  }
}

/// Groups tasks by root folder while preserving first-seen order.
List<TaskGroup> groupTasks(List<TaskView> tasks) {
  final buckets = <String, List<TaskView>>{};
  for (final task in tasks) {
    final segs = _segments(task.relative);
    final root = segs.length >= 2 ? segs.first : '其他下载';
    buckets.putIfAbsent(root, () => <TaskView>[]).add(task);
  }
  return [
    for (final entry in buckets.entries)
      TaskGroup(key: entry.key, tasks: entry.value),
  ];
}

/// Executes a queue action across all target tasks within a group.
Future<void> controlGroup(
  AppModel model,
  String action,
  Iterable<TaskView> targets,
) async {
  final ids = targets.map((t) => t.id).toList(growable: false);
  if (ids.isEmpty) {
    model.tell('没有可操作的任务');
    return;
  }
  int affected = 0;
  Object? lastError;
  for (final id in ids) {
    try {
      affected += await api.control(action: action, id: id);
    } catch (e) {
      lastError = e;
    }
  }
  if (lastError != null && affected == 0) {
    model.tell(readable(lastError), failed: true);
    return;
  }
  if (affected == 0) {
    model.tell('没有可操作的任务');
    return;
  }
  if (action == 'retry' || action == 'resume') {
    await model.ensureService();
  }
}
