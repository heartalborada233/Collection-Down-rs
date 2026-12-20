import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;
import 'package:path/path.dart' as path;

import '../../core/model.dart';
import '../../features/preview.dart';
import '../../features/task_actions.dart';
import '../../features/download_file_info.dart';
import '../../features/task_groups.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'dialog.dart';
import 'motion.dart';

class TransferColumns {
  TransferColumns(BuildContext c, double width)
    : status = 32 + c.scaled(112),
      size = c.scaled(160),
      wide = width >= 260 + c.scaled(480);
  final double status, size;
  final bool wide;
  static const commands = 160.0;
}

/// WinUI 3 expandable task group card. Shows one shared set of controls per
/// collection/suit batch, while expanded child rows stay clean and scannable.
class TransferGroupCard extends StatefulWidget {
  const TransferGroupCard({
    super.key,
    required this.model,
    required this.group,
    required this.expanded,
    required this.onToggle,
    required this.columns,
  });

  final AppModel model;
  final TaskGroup group;
  final bool expanded;
  final VoidCallback onToggle;
  final TransferColumns columns;

  @override
  State<TransferGroupCard> createState() => _TransferGroupCardState();
}

class _TransferGroupCardState extends State<TransferGroupCard> {
  bool _hovered = false;

  AppModel get model => widget.model;
  TaskGroup get group => widget.group;
  bool get expanded => widget.expanded;
  VoidCallback get onToggle => widget.onToggle;
  TransferColumns get columns => widget.columns;

  Future<void> _showFailures(BuildContext c) async {
    final retry = await showWindowsDialog<bool>(
      context: c,
      builder: (d) => f.ContentDialog(
        constraints: const BoxConstraints(maxWidth: 520),
        title: Heading('下载失败 (${group.failedCount})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(group.key),
              const SizedBox(height: 12),
              SelectableText(group.failedSummary),
            ],
          ),
        ),
        actions: [
          if (group.canRetry)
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
    if (retry == true) await controlGroup(model, 'retry', group.failedTasks);
  }

  Widget _groupActions(BuildContext c) => AnimatedSwitcher(
    duration: c.duration(WindowsMotion.feedback),
    switchInCurve: WindowsMotion.control,
    switchOutCurve: WindowsMotion.exit,
    child: Wrap(
      key: ValueKey((
        group.canPause,
        group.canResume,
        group.canRetry,
        group.canCancel,
        group.canOpenFolder,
        group.canClear,
      )),
      alignment: WrapAlignment.end,
      spacing: 2,
      runSpacing: 2,
      children: [
        if (group.canPause)
          Command(
            '暂停',
            f.WindowsIcons.pause,
            () => controlGroup(model, 'pause', group.pausableTasks),
            iconOnly: true,
          ),
        if (group.canResume)
          Command(
            '继续',
            f.WindowsIcons.play,
            () => controlGroup(model, 'resume', group.pausedTasks),
            iconOnly: true,
          ),
        if (group.canRetry)
          Command(
            '重试',
            f.WindowsIcons.refresh,
            () => controlGroup(model, 'retry', group.failedTasks),
            iconOnly: true,
          ),
        if (group.canCancel)
          Command('取消任务', f.WindowsIcons.cancel, () async {
            final targets = [...group.pausableTasks, ...group.pausedTasks];
            if (await ask(
              c,
              '取消下载？',
              '将清理“${group.key}”中 ${targets.length} 项未完成的分片。已下载的文件会保留。',
              confirm: '取消下载',
            )) {
              await controlGroup(model, 'cancel', targets);
            }
          }, iconOnly: true),
        if (group.canOpenFolder)
          Command(
            '打开所在目录',
            f.WindowsIcons.open_folder_horizontal,
            () => openGroupFolder(c, model, group.key, group.doneTasks),
            iconOnly: true,
          ),
        if (group.canClear)
          Command('移除记录', f.WindowsIcons.delete, () async {
            if (await ask(
              c,
              '移除下载记录？',
              '移除“${group.key}”的 ${group.clearableTasks.length} 条记录。已下载的文件会保留。',
              confirm: '移除',
            )) {
              await controlGroup(model, 'clear', group.clearableTasks);
            }
          }, iconOnly: true),
      ],
    ),
  );

  Widget _statusChip(BuildContext c) {
    final g = group;
    final color = g.isFailed
        ? c.colors.systemFillColorCritical
        : g.isDone
        ? c.colors.systemFillColorSuccess
        : g.isPaused
        ? c.colors.systemFillColorCaution
        : g.isActive
        ? c.accent
        : c.secondary;
    final icon = g.isFailed
        ? f.WindowsIcons.error_badge
        : g.isDone
        ? f.WindowsIcons.completed
        : g.isPaused
        ? f.WindowsIcons.circle_pause
        : g.isActive
        ? f.WindowsIcons.download
        : f.WindowsIcons.blocked;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            g.statusLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: c.type.caption?.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _failureButton(BuildContext c) => f.HyperlinkButton(
    onPressed: () => _showFailures(c),
    style: const f.ButtonStyle(
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      ),
    ),
    child: Text(
      '下载失败',
      style: c.type.caption?.copyWith(
        color: c.colors.systemFillColorCritical,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  Widget _dot(BuildContext c) => Text('·', style: c.caption);

  @override
  Widget build(BuildContext c) {
    final g = group;
    const tabular = [FontFeature.tabularFigures()];
    final fraction = g.fraction;
    final showProgress =
        g.isActive || g.isPaused || (g.isFailed && (fraction ?? 0) > 0);
    final progressState = g.isFailed
        ? WindowsProgressState.error
        : g.isPaused
        ? WindowsProgressState.paused
        : WindowsProgressState.active;

    final metrics = [
      if (fraction != null && (g.isActive || g.isPaused))
        '${(fraction * 100).toStringAsFixed(1)}%',
      if (g.isActive && g.speed > 0) '${bytes(g.speed)}/s',
      if (g.totalBytes > 0)
        g.isActive || g.isPaused
            ? '${bytes(g.writtenBytes)} / ${bytes(g.totalBytes)}'
            : bytes(g.totalBytes),
    ].join('  ·  ');

    final headerInfo = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: AnimatedRotation(
            turns: expanded ? 0.25 : 0.0,
            duration: c.duration(WindowsMotion.feedback),
            curve: WindowsMotion.control,
            child: Icon(
              f.WindowsIcons.chevron_right,
              size: 11,
              color: c.secondary,
            ),
          ),
        ),
        Icon(
          f.WindowsIcons.folder,
          size: 18,
          color: g.isFailed
              ? c.colors.systemFillColorCritical
              : g.isActive
              ? c.accent
              : c.secondary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleText(g.key, c.type.bodyStrong, maxLines: 1),
              const SizedBox(height: 1),
              Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (g.failedCount > 0) _failureButton(c) else _statusChip(c),
                  _dot(c),
                  Text(
                    g.summaryLine,
                    style: c.caption?.copyWith(fontFeatures: tabular),
                  ),
                  if (g.subtitle.isNotEmpty) ...[
                    _dot(c),
                    Text(g.subtitle, style: c.caption),
                  ],
                  if (metrics.isNotEmpty) ...[
                    _dot(c),
                    Text(
                      metrics,
                      style: c.caption?.copyWith(fontFeatures: tabular),
                    ),
                  ],
                ],
              ),
              if (showProgress) ...[
                if (c.duration(WindowsMotion.feedback) == Duration.zero)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: WindowsProgressBar(
                      value: fraction,
                      state: progressState,
                    ),
                  )
                else
                  AnimatedSize(
                    duration: WindowsMotion.feedback,
                    curve: WindowsMotion.reposition,
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: WindowsProgressBar(
                        value: fraction,
                        state: progressState,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );

    final headerToggle = f.Tooltip(
      excludeFromSemantics: true,
      message: expanded ? '收起任务组' : '展开任务组 (${g.count} 项)',
      child: ActionRow(
        onPressed: onToggle,
        transparent: true,
        padding: columns.wide
            ? const EdgeInsets.fromLTRB(12, 8, 8, 8)
            : const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: headerInfo,
      ),
    );

    final header = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ControlFill(
        radius: 0,
        color: _hovered ? c.colors.subtleFillColorSecondary : null,
        child: columns.wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: headerToggle),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _groupActions(c),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  headerToggle,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _groupActions(c),
                    ),
                  ),
                ],
              ),
      ),
    );

    return Surface(
      padding: EdgeInsets.zero,
      radius: 8,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (c.duration(WindowsMotion.feedback) == Duration.zero)
              if (expanded) ...[
                const Rule(),
                for (final (i, t) in g.tasks.indexed) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.only(left: 48),
                      child: Rule(),
                    ),
                  _CompactWindowsTaskRow(
                    key: ValueKey(t.id),
                    model: model,
                    task: t,
                    subpath: g.childDisplayPath(t),
                  ),
                ],
              ] else
                const SizedBox.shrink()
            else
              AnimatedSize(
                duration: WindowsMotion.feedback,
                curve: WindowsMotion.reposition,
                alignment: Alignment.topCenter,
                child: expanded
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Rule(),
                          for (final (i, t) in g.tasks.indexed) ...[
                            if (i > 0)
                              const Padding(
                                padding: EdgeInsets.only(left: 48),
                                child: Rule(),
                              ),
                            _CompactWindowsTaskRow(
                              key: ValueKey(t.id),
                              model: model,
                              task: t,
                              subpath: g.childDisplayPath(t),
                            ),
                          ],
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

/// Clean child row inside an expanded group — no repeated action button clusters.
class _CompactWindowsTaskRow extends StatelessWidget {
  const _CompactWindowsTaskRow({
    super.key,
    required this.model,
    required this.task,
    required this.subpath,
  });

  final AppModel model;
  final TaskView task;
  final String subpath;

  Future<void> _open(BuildContext c) async {
    if (finished.contains(task.state)) return openDownload(c, model, task);
    final failed = task.state == 'failed';
    final retry = await showWindowsDialog<bool>(
      context: c,
      builder: (d) => f.ContentDialog(
        constraints: const BoxConstraints(maxWidth: 490),
        title: Heading(labels[task.state] ?? task.state),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(task.relative),
              if (task.error.isNotEmpty) ...[
                const SizedBox(height: 12),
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

  @override
  Widget build(BuildContext c) {
    final t = task;
    final busy = activeStates.contains(t.state);
    final paused = t.state == 'paused';
    final failed = t.state == 'failed';
    final done = finished.contains(t.state);
    final filename = path.basename(t.relative);
    final ext = path.extension(filename).toLowerCase();

    const tabular = [FontFeature.tabularFigures()];
    final color = failed
        ? c.colors.systemFillColorCritical
        : done
        ? c.colors.systemFillColorSuccess
        : paused
        ? c.colors.systemFillColorCaution
        : busy
        ? c.accent
        : c.secondary;

    return ActionRow(
      onPressed: () => _open(c),
      padding: busy || paused
          ? const EdgeInsets.fromLTRB(40, 4, 12, 3)
          : const EdgeInsets.fromLTRB(40, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                videoTypes.contains(ext)
                    ? f.WindowsIcons.video
                    : previewTypes.contains(ext)
                    ? f.WindowsIcons.picture
                    : f.WindowsIcons.document,
                size: 16,
                color: c.secondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DownloadFileInfo(
                  name: filename,
                  path: subpath,
                  task: t,
                  nameStyle: c.type.body,
                  pathStyle: c.caption,
                  statusStyle: c.caption?.copyWith(
                    color: color,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ],
          ),
          if (busy || paused) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: WindowsProgressBar(
                value: t.total > 0 || t.frames > 0 || paused
                    ? t.fraction
                    : null,
                state: paused
                    ? WindowsProgressState.paused
                    : WindowsProgressState.active,
              ),
            ),
          ],
          if (failed && t.error.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                t.error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: c.caption?.copyWith(
                  color: c.colors.systemFillColorCritical,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
