import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../core/model.dart';
import 'preview.dart';

const finished = {'done', 'skipped'};

Future<void> openWindowsDirectory(AppModel model, String directory) async {
  try {
    if (directory.isEmpty || !await Directory(directory).exists()) {
      throw Exception('下载目录不存在，请在设置中选择有效的保存位置。');
    }
    final result = await Process.run('explorer.exe', [directory]);
    if (result.exitCode > 1) throw Exception('无法打开文件夹');
  } catch (e) {
    model.tell(readable(e), failed: true);
  }
}

Future<void> openDownload(
  BuildContext c,
  AppModel model,
  TaskView task, {
  bool folder = false,
  bool external = false,
}) async {
  try {
    if (folder) {
      await openWindowsDirectory(model, p.dirname(task.path));
    } else if (!external &&
        previewTypes.contains(p.extension(task.relative).toLowerCase())) {
      await showLocal(c, task);
    } else if (task.uri.isNotEmpty) {
      await platform.invokeMethod<void>('open', {'uri': task.uri});
    } else {
      if (!await File(task.path).exists()) throw Exception('文件已移动或删除');
      final result = await OpenFilex.open(task.path);
      if (result.type != ResultType.done) throw Exception(result.message);
    }
  } catch (e) {
    model.tell(readable(e), failed: true);
  }
}

/// Opens the root folder for a task group.
Future<void> openGroupFolder(
  BuildContext c,
  AppModel model,
  String groupKey,
  List<TaskView> doneTasks,
) async {
  if (doneTasks.isEmpty) return;
  try {
    final sample = doneTasks
        .where((t) => t.path.isNotEmpty)
        .map((t) => t.path)
        .firstOrNull;
    if (sample == null || sample.isEmpty) throw Exception('文件位置不可用');
    var dir = p.dirname(sample);
    var cursor = dir;
    while (true) {
      if (p.basename(cursor) == groupKey) {
        dir = cursor;
        break;
      }
      final parent = p.dirname(cursor);
      if (parent == cursor) break;
      cursor = parent;
    }
    await openWindowsDirectory(model, dir);
  } catch (e) {
    model.tell(readable(e), failed: true);
  }
}
