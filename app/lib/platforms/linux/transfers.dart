import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../shared/components.dart';
import 'theme.dart';

class BreezeTransferTools extends ConsumerWidget {
  const BreezeTransferTools({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(tasksProvider).value ?? const <TaskView>[];
    final model = ref.read(appProvider);
    Future<void> openDirectory() async {
      try {
        final directory = Directory(model.settings.directory);
        if (!await directory.exists()) throw Exception('下载目录尚不存在');
        final result = await Process.run(
          Platform.isMacOS
              ? 'open'
              : Platform.isWindows
              ? 'explorer.exe'
              : 'xdg-open',
          [directory.absolute.path],
        );
        if (result.exitCode != 0 && !Platform.isWindows) {
          throw Exception('无法打开下载目录');
        }
      } catch (error) {
        if (context.mounted) model.tell(readable(error), failed: true);
      }
    }

    final compact =
        MediaQuery.sizeOf(context).width < 940 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    Widget command(IconData icon, String title, VoidCallback? callback) =>
        compact
        ? BreezeToolButton(icon: icon, tooltip: title, onPressed: callback)
        : TextButton.icon(
            onPressed: callback,
            icon: Icon(icon, size: 17),
            label: Text(title),
          );
    bool active(TaskView t) => activeStates.contains(t.state);
    return Row(
      children: [
        command(
          Icons.pause,
          '全部暂停',
          tasks.any((t) => active(t) && t.state != 'exporting')
              ? () => model.control('pause')
              : null,
        ),
        command(
          Icons.play_arrow_outlined,
          '全部继续',
          tasks.any((t) => t.state == 'paused')
              ? () => model.control('resume')
              : null,
        ),
        command(
          Icons.refresh,
          '重试全部失败项',
          tasks.any((t) => t.state == 'failed')
              ? () => model.control('retry')
              : null,
        ),
        const Spacer(),
        command(
          Icons.folder_open_outlined,
          '打开下载目录',
          model.settings.directory.isEmpty ? null : openDirectory,
        ),
        command(
          Icons.delete_sweep_outlined,
          '清除历史',
          tasks.any((t) => !active(t) && t.state != 'paused')
              ? () async {
                  if (await ask(
                    context,
                    '清除历史记录？',
                    '保留已下载的文件和仍在队列中的任务。',
                    confirm: '清除',
                  )) {
                    await model.control('clear');
                  }
                }
              : null,
        ),
      ],
    );
  }
}
