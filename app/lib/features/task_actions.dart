import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../core/model.dart';
import 'preview.dart';

const finished = {'done', 'skipped'};

Future<void> openDownload(
  BuildContext c,
  AppModel model,
  TaskView task, {
  bool folder = false,
  bool external = false,
}) async {
  try {
    if (folder) {
      final result = await Process.run('explorer.exe', [p.dirname(task.path)]);
      if (result.exitCode > 1) throw Exception('无法打开文件夹');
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
