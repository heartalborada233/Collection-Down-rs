import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;
import 'package:path/path.dart' as path;

import '../../core/model.dart';
import '../../features/preview.dart';
import '../../features/task_actions.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'dialog.dart';

class TransferColumns {
  TransferColumns(BuildContext c, double width)
    : status = 32 + c.scaled(112),
      size = c.scaled(160),
      wide = width >= 260 + c.scaled(480);
  final double status, size;
  final bool wide;
  static const commands = 140.0;

  Widget values(Widget file, Widget state, Widget progress) => Row(
    children: [
      Expanded(child: file),
      const SizedBox(width: 16),
      SizedBox(width: status, child: state),
      const SizedBox(width: 16),
      SizedBox(width: size, child: progress),
    ],
  );

  Widget header(BuildContext c) => DefaultTextStyle.merge(
    style: c.caption,
    child: Column(
      children: [
        const Rule(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: values(
                  const Text('文件'),
                  const Text('状态'),
                  const Text('进度与大小', textAlign: TextAlign.right),
                ),
              ),
              const SizedBox(
                width: commands,
                child: Text('操作', textAlign: TextAlign.right),
              ),
            ],
          ),
        ),
        const Rule(),
      ],
    ),
  );
}

class TransferRow extends StatelessWidget {
  const TransferRow({
    super.key,
    required this.model,
    required this.task,
    required this.columns,
  });
  final AppModel model;
  final TaskView task;
  final TransferColumns columns;

  bool get busy => activeStates.contains(task.state);
  bool get paused => task.state == 'paused';
  bool get failed => task.state == 'failed';
  bool get done => finished.contains(task.state);
  bool get hasTotal => task.total > 0 || task.frames > 0;
  String get filename => path.basename(task.relative);
  String get state => labels[task.state] ?? task.state;

  Future<void> _open(BuildContext c) async {
    if (done) return openDownload(c, model, task);
    final retry = await showWindowsDialog<bool>(
      context: c,
      builder: (d) => f.ContentDialog(
        constraints: const BoxConstraints(maxWidth: 490),
        title: Heading(state),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(task.relative),
              if (task.error.isNotEmpty) ...[
                const SizedBox(height: 16),
                SelectableText(task.error),
              ],
            ],
          ),
        ),
        actions: [
          if (failed)
            f.FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('重试'),
            ),
          f.Button(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (retry == true) await model.control('retry', task.id);
  }

  Widget _actions(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (busy && task.state != 'exporting')
        Command(
          '暂停',
          f.WindowsIcons.pause,
          () => model.control('pause', task.id),
          iconOnly: true,
        ),
      if (paused)
        Command(
          '继续',
          f.WindowsIcons.play,
          () => model.control('resume', task.id),
          iconOnly: true,
        ),
      if (failed)
        Command(
          '重试',
          f.WindowsIcons.refresh,
          () => model.control('retry', task.id),
          iconOnly: true,
        ),
      if ((busy || paused) && task.state != 'exporting')
        Command('取消任务', f.WindowsIcons.cancel, () async {
          if (await ask(
            c,
            '取消下载？',
            '将清理“$filename”的未完成分片。已下载的文件会保留。',
            confirm: '取消下载',
          )) {
            await model.control('cancel', task.id);
          }
        }, iconOnly: true),
      if (done) ...[
        Command(
          '打开文件',
          f.WindowsIcons.open_file,
          () => openDownload(c, model, task, external: true),
          iconOnly: true,
        ),
        Command(
          '打开所在目录',
          f.WindowsIcons.open_folder_horizontal,
          () => openDownload(c, model, task, folder: true),
          iconOnly: true,
        ),
      ],
      if (!busy && !paused)
        Command('移除记录', f.WindowsIcons.delete, () async {
          if (await ask(
            c,
            '移除下载记录？',
            '移除“$filename”的记录。已下载的文件会保留。',
            confirm: '移除',
          )) {
            await model.control('clear', task.id);
          }
        }, iconOnly: true),
    ],
  );

  Widget _name(BuildContext c) {
    final ext = path.extension(filename).toLowerCase();
    return Row(
      children: [
        Icon(
          videoTypes.contains(ext)
              ? f.WindowsIcons.video
              : previewTypes.contains(ext)
              ? f.WindowsIcons.picture
              : f.WindowsIcons.document,
          color: c.secondary,
          size: 20,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleText(filename, c.type.bodyStrong, maxLines: 2),
              const SizedBox(height: 4),
              Text(
                path.dirname(task.relative),
                style: c.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _status(BuildContext c) {
    final icon = switch (task.state) {
      'done' => f.WindowsIcons.completed,
      'skipped' => f.WindowsIcons.forward,
      'paused' => f.WindowsIcons.circle_pause,
      'waiting' => f.WindowsIcons.history,
      'failed' => f.WindowsIcons.error_badge,
      'cancelled' => f.WindowsIcons.blocked,
      'rendering' => f.WindowsIcons.video,
      'exporting' => f.WindowsIcons.save,
      _ => f.WindowsIcons.download,
    };
    final color = failed
        ? c.colors.systemFillColorCritical
        : done
        ? c.colors.systemFillColorSuccess
        : busy
        ? c.accent
        : c.secondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 8),
        Semantics(liveRegion: done || failed, child: Text(state)),
      ],
    );
  }

  Widget _amount(BuildContext c) {
    final t = task;
    final transferring = busy || paused;
    final units = t.frames > 0
        ? '${t.frame} / ${t.frames} 帧'
        : t.total <= 0
        ? (t.written > 0 ? bytes(t.written) : '—')
        : transferring
        ? '${bytes(t.written)} / ${bytes(t.total)}'
        : bytes(t.total);
    final current = [
      if (hasTotal) '${(t.fraction * 100).toStringAsFixed(1)}%',
      if (busy && t.speed > 0) '${bytes(t.speed)}/s',
    ].join('  ·  ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (transferring && current.isNotEmpty)
          Text(current, textAlign: TextAlign.right),
        Text(
          units,
          style: transferring ? c.caption : c.type.body,
          textAlign: TextAlign.right,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext c) {
    final progress = busy || paused;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (columns.wide)
          columns.values(
            _name(c),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _status(c),
                if (progress) ...[
                  const SizedBox(height: 8),
                  meter(c, hasTotal || paused ? task.fraction : null),
                ],
              ],
            ),
            _amount(c),
          )
        else ...[
          _name(c),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [_status(c), _amount(c)],
          ),
          if (progress) ...[
            const SizedBox(height: 8),
            meter(c, hasTotal || paused ? task.fraction : null),
          ],
        ],
        if (failed && task.error.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            task.error,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: c.type.caption?.copyWith(
              color: c.colors.systemFillColorCritical,
            ),
          ),
        ],
      ],
    );
    final row = f.Tooltip(
      excludeFromSemantics: true,
      message: done ? '打开 $filename' : '查看任务详情',
      child: ActionRow(onPressed: () => _open(c), child: info),
    );
    if (columns.wide) {
      return Row(
        children: [
          Expanded(child: row),
          SizedBox(width: TransferColumns.commands, child: _actions(c)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Align(alignment: Alignment.centerRight, child: _actions(c)),
      ],
    );
  }
}
