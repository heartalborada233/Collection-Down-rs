import 'package:share_plus/share_plus.dart';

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
    if (Platform.isIOS && external) {
      final box = c.findRenderObject()! as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(task.path)],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } else if (Platform.isMacOS || Platform.isLinux) {
      if (!folder &&
          !external &&
          previewTypes.contains(p.extension(task.relative).toLowerCase())) {
        await showLocal(c, task);
        return;
      }
      final result = await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [
        if (folder && Platform.isMacOS) '-R',
        folder && Platform.isLinux ? p.dirname(task.path) : task.path,
      ]);
      if (result.exitCode != 0) throw Exception(result.stderr);
    } else if (folder) {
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

/// Opens the root folder for a task group (or shares its files on iOS).
Future<void> openGroupFolder(
  BuildContext c,
  AppModel model,
  String groupKey,
  List<TaskView> doneTasks,
) async {
  if (doneTasks.isEmpty) return;
  try {
    if (Platform.isIOS) {
      final files = doneTasks
          .where((t) => t.path.isNotEmpty)
          .map((t) => XFile(t.path))
          .toList();
      if (files.isEmpty) throw Exception('未找到可分享的文件');
      final box = c.findRenderObject()! as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: files,
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      return;
    }
    if (Platform.isAndroid) {
      await openDownload(c, model, doneTasks.first, external: true);
      return;
    }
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
    if (Platform.isWindows) {
      await openWindowsDirectory(model, dir);
    } else {
      final result = await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [
        dir,
      ]);
      if (result.exitCode != 0) throw Exception(result.stderr);
    }
  } catch (e) {
    model.tell(readable(e), failed: true);
  }
}
