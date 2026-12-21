import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/model.dart';
import '../platforms/android/download_controls.dart';
import '../platforms/controls.dart';
import '../platforms/ios/views.dart' show IosDownloadsView;
import '../platforms/linux/theme.dart';
import '../platforms/macos/views.dart' show MacDownloadsView;
import '../platforms/windows/downloads.dart';
import '../shared/components.dart';
import 'preview.dart';
import 'task_actions.dart';
import 'download_file_info.dart';
import 'task_groups.dart';
import 'download_retry.dart';

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});
  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  int filter = 0;
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext c) {
    if (windows(c)) return const WindowsDownloads();
    if (appleDesktop(c)) return const MacDownloadsView();
    if (applePhone(c)) return const IosDownloadsView();
    final stream = ref.watch(tasksProvider);
    final m = ref.read(appProvider);
    if (stream.hasError) {
      return Notice(
        readable(stream.error!),
        error: true,
        retry: () => ref.invalidate(tasksProvider),
      );
    }
    final all = stream.value;
    if (all == null) return Center(child: spinner(c));
    if (all.isEmpty) {
      return EmptyView(
        Icons.file_download_outlined,
        '还没有下载任务',
        '在资源详情中勾选需要的文件，即可批量下载。',
        control: action(c, '浏览资源', () => m.navigate(0), primary: true),
      );
    }
    final desktopQueue = breeze(c);
    final groups = [
      all,
      all
          .where(
            (v) =>
                activeStates.contains(v.state) ||
                (!desktopQueue && v.state == 'paused'),
          )
          .toList(),
      all.where((v) => finished.contains(v.state)).toList(),
      all.where((v) => v.state == 'failed').toList(),
      if (desktopQueue) all.where((v) => v.state == 'paused').toList(),
    ];
    final list = groups[filter];
    final taskGroups = groupTasks(list);
    final active = groups[1]
        .where((v) => activeStates.contains(v.state))
        .toList();
    final paused = groups[1].length > active.length;
    final speed = active.fold<int>(0, (n, t) => n + t.speed);
    final titles = ['全部', '进行中', '已完成', '失败', if (desktopQueue) '已暂停'];
    final historyOnly = !adaptive(c) && groups[1].isEmpty && groups[3].isEmpty;
    final clearHistory = tool(c, '清除历史', Icons.delete_sweep_outlined, () async {
      if (await ask(c, '清除历史记录？', '保留已下载的文件和仍在队列中的任务。', confirm: '清除')) {
        await m.control('clear');
      }
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (desktopQueue)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                if (MediaQuery.sizeOf(c).width >= 800)
                  const Text(
                    '下载管理',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ScopePicker(
                      [
                        for (int i = 0; i < titles.length; i++)
                          '${titles[i]} ${groups[i].length}',
                      ],
                      filter,
                      (i) => setState(() => filter = i),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (adaptive(c))
          ScopePicker(titles, filter, (i) => setState(() => filter = i))
        else
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < titles.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            selected: filter == i,
                            showCheckmark: false,
                            selectedColor: palette(c).secondaryContainer,
                            side: filter == i
                                ? BorderSide.none
                                : BorderSide(color: palette(c).outlineVariant),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 3,
                            ),
                            onSelected: (_) => setState(() => filter = i),
                            label: Text('${titles[i]} ${groups[i].length}'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (historyOnly) clearHistory,
            ],
          ),
        if (!historyOnly && !desktopQueue)
          Row(
            children: [
              Expanded(
                child: Text(
                  active.isEmpty
                      ? '${all.length} 条记录'
                      : '${active.length} 项  ·  ${bytes(speed)}/s',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette(c).onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (active.isNotEmpty)
                tool(c, '全部暂停', Icons.pause, () => m.control('pause')),
              if (paused)
                tool(c, '全部继续', Icons.play_arrow, () => m.control('resume')),
              if (groups[3].isNotEmpty)
                tool(c, '重试全部失败项', Icons.refresh, () => m.control('retry')),
              if (all.length > groups[1].length) clearHistory,
            ],
          ),
        const SizedBox(height: 4),
        Expanded(
          child: taskGroups.isEmpty
              ? const EmptyView(Icons.inbox_outlined, '暂无记录', '此分类下还没有任务。')
              : ListView.separated(
                  key: PageStorageKey(filter),
                  itemCount: taskGroups.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: breeze(c) ? 4 : 6),
                  itemBuilder: (c, i) {
                    final g = taskGroups[i];
                    final isOpen = _expanded.contains(g.key);
                    return _TaskGroupCard(
                      key: ValueKey(g.key),
                      group: g,
                      expanded: isOpen,
                      model: m,
                      onToggle: () => setState(() {
                        if (!isOpen) {
                          _expanded.add(g.key);
                        } else {
                          _expanded.remove(g.key);
                        }
                      }),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _TaskGroupCard extends StatelessWidget {
  const _TaskGroupCard({
    super.key,
    required this.group,
    required this.expanded,
    required this.model,
    required this.onToggle,
  });

  final TaskGroup group;
  final bool expanded;
  final AppModel model;
  final VoidCallback onToggle;

  Future<void> _showFailures(BuildContext c) {
    final g = group;
    if (breeze(c)) {
      return showBreezeDialog<void>(
        context: c,
        maxWidth: 440,
        builder: (d) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '下载失败 (${g.failedCount})',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectableText(g.failedSummary),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(d),
                    child: const Text('关闭'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(d);
                      g.retryFailed(model);
                    },
                    child: const Text('重试'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text('下载失败 (${g.failedCount})'),
        content: SingleChildScrollView(child: SelectableText(g.failedSummary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(d);
              g.retryFailed(model);
            },
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final g = group;
    final s = palette(c);
    final isBreeze = breeze(c);
    final pal = isBreeze ? BreezePalette.of(c) : null;
    final reduced = MediaQuery.disableAnimationsOf(c);
    const tabular = [FontFeature.tabularFigures()];

    final color = g.isFailed
        ? (isBreeze ? pal!.negative : s.error)
        : g.isPaused
        ? (isBreeze ? pal!.warning : s.tertiary)
        : g.isDone
        ? s.primary
        : s.onSurfaceVariant;
    final badgeBg = isBreeze
        ? color.withValues(alpha: .10)
        : g.isFailed
        ? s.errorContainer
        : g.isPaused
        ? s.tertiaryContainer
        : g.isDone
        ? s.primaryContainer
        : s.surfaceContainerHighest;
    final badgeFg = isBreeze
        ? color
        : g.isFailed
        ? s.onErrorContainer
        : g.isPaused
        ? s.onTertiaryContainer
        : g.isDone
        ? s.onPrimaryContainer
        : s.onSurfaceVariant;

    // Leave room for the group name and actions on narrow phones.
    final showFolder =
        MediaQuery.sizeOf(c).width >=
        320 * MediaQuery.textScalerOf(c).scale(12) / 12;
    final fraction = g.fraction;
    final showProgress =
        g.isActive || g.isPaused || (g.isFailed && (fraction ?? 0) > 0);

    Widget groupAction(IconData icon, String tip, VoidCallback onTap) =>
        isBreeze
        ? BreezeToolButton(icon: icon, tooltip: tip, onPressed: onTap)
        : IconButton.filledTonal(
            tooltip: tip,

            onPressed: onTap,
            icon: Icon(icon, size: 19),
          );

    final actions = AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: Row(
        key: ValueKey((
          g.canPause,
          g.canResume,
          g.canRetry,
          g.canCancel,
          g.canOpenFolder,
          g.canClear,
        )),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (g.canPause)
            groupAction(
              Icons.pause,
              '暂停',
              () => controlGroup(model, 'pause', g.pausableTasks),
            )
          else if (g.canResume)
            groupAction(
              Icons.play_arrow,
              '继续',
              () => controlGroup(model, 'resume', g.pausedTasks),
            )
          else if (g.canOpenFolder && (isBreeze || Platform.isLinux))
            groupAction(
              Icons.folder_open,
              '打开所在目录',
              () => openGroupFolder(c, model, g.key, g.doneTasks),
            ),
          if (g.canRetry) DownloadGroupRetry(model, g),
          if (g.canCancel) ...[
            const SizedBox(width: 2),
            tool(c, '取消任务', Icons.close, () async {
              final targets = [...g.pausableTasks, ...g.pausedTasks];
              if (await ask(
                c,
                '取消下载？',
                '将清理“${g.key}”中 ${targets.length} 项未完成的分片。已下载的文件会保留。',
                confirm: '取消下载',
              )) {
                await controlGroup(model, 'cancel', targets);
              }
            }),
          ] else if (g.canClear) ...[
            const SizedBox(width: 2),
            tool(c, '移除记录', Icons.delete_outline, () async {
              if (await ask(
                c,
                '移除下载记录？',
                '移除“${g.key}”的 ${g.clearableTasks.length} 条记录。已下载的文件会保留。',
                confirm: '移除',
              )) {
                await controlGroup(model, 'clear', g.clearableTasks);
              }
            }),
          ],
        ],
      ),
    );

    final radius = BorderRadius.circular(
      isBreeze ? BreezePalette.controlRadius : 16,
    );
    return Material(
      color: isBreeze ? pal!.view : s.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: isBreeze
            ? BorderSide(color: pal!.border, width: 1)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Ink(
              color: expanded
                  ? (isBreeze ? pal!.header : s.surfaceContainerHigh)
                  : null,
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      AnimatedRotation(
                        turns: expanded ? 0.25 : 0.0,
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: s.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (showFolder) ...[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              isBreeze ? BreezePalette.controlRadius : 10,
                            ),
                            border: isBreeze
                                ? Border.all(
                                    color: color.withValues(alpha: .35),
                                    width: 1,
                                  )
                                : null,
                            color: badgeBg,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.folder_outlined,
                              color: badgeFg,
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              g.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 1),
                            DownloadGroupSummary(
                              group: g,
                              style: TextStyle(
                                fontSize: 12,
                                color: s.onSurfaceVariant,
                                fontFeatures: tabular,
                              ),
                              status: g.failedCount > 0
                                  ? InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => _showFailures(c),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 0,
                                        ),
                                        child: Text(
                                          '下载失败',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isBreeze
                                                ? pal!.negative
                                                : s.error,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Text(
                                      g.statusLabel,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: color,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      actions,
                    ],
                  ),
                  AnimatedSize(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: showProgress
                        ? Padding(
                            padding: EdgeInsets.only(
                              left: showFolder ? 64 : 24,
                              top: 3,
                            ),
                            child: isBreeze
                                ? BreezeProgressBar(
                                    value: fraction,
                                    state: g.isFailed
                                        ? BreezeProgressState.error
                                        : g.isPaused
                                        ? BreezeProgressState.paused
                                        : BreezeProgressState.active,
                                  )
                                : MaterialProgressBar(
                                    value: fraction,
                                    state: g.isFailed
                                        ? MaterialProgressState.error
                                        : g.isPaused
                                        ? MaterialProgressState.paused
                                        : MaterialProgressState.active,
                                  ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1),
                      for (final (i, t) in g.tasks.indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 28),
                        _ChildTaskRow(
                          key: ValueKey(t.id),
                          task: t,
                          subpath: g.childDisplayPath(t),
                          model: model,
                        ),
                      ],
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Clean child row inside an expanded group — no repeated action buttons.
class _ChildTaskRow extends StatelessWidget {
  const _ChildTaskRow({
    super.key,
    required this.task,
    required this.subpath,
    required this.model,
  });

  final TaskView task;
  final String subpath;
  final AppModel model;

  @override
  Widget build(BuildContext c) {
    final t = task;
    final s = palette(c);
    final isBreeze = breeze(c);
    final pal = isBreeze ? BreezePalette.of(c) : null;
    final busy = activeStates.contains(t.state);
    final done = finished.contains(t.state);
    final failed = t.state == 'failed';
    final paused = t.state == 'paused';

    final ext = p.extension(t.relative).toLowerCase();
    final color = failed
        ? (isBreeze ? pal!.negative : s.error)
        : paused
        ? (isBreeze ? pal!.warning : s.tertiary)
        : done
        ? s.primary
        : s.onSurfaceVariant;
    final icon = videoTypes.contains(ext)
        ? Icons.movie_outlined
        : previewTypes.contains(ext)
        ? Icons.image_outlined
        : Icons.insert_drive_file_outlined;
    const tabular = [FontFeature.tabularFigures()];

    return InkWell(
      onTap: done
          ? () => openDownload(c, model, task)
          : failed
          ? () => isBreeze
                ? showBreezeDialog<void>(
                    context: c,
                    maxWidth: 420,
                    builder: (d) => Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            '下载失败',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SelectableText(t.error),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton(
                                onPressed: () => Navigator.pop(d),
                                child: const Text('关闭'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: () {
                                  Navigator.pop(d);
                                  model.control('retry', t.id);
                                },
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : showDialog<void>(
                    context: c,
                    builder: (d) => AlertDialog(
                      title: const Text('下载失败'),
                      content: SelectableText(t.error),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(d),
                          child: const Text('关闭'),
                        ),
                        FilledButton(
                          onPressed: () {
                            Navigator.pop(d);
                            model.control('retry', t.id);
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
          : null,
      child: Padding(
        padding: busy || paused
            ? const EdgeInsets.fromLTRB(28, 4, 10, 3)
            : const EdgeInsets.fromLTRB(28, 6, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: s.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: DownloadFileInfo(
                    name: p.basename(t.relative),
                    path: subpath,
                    task: t,
                    nameStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                    pathStyle: TextStyle(
                      fontSize: 12,
                      color: s.onSurfaceVariant,
                    ),
                    statusStyle: TextStyle(
                      fontSize: 12,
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
                padding: const EdgeInsets.only(left: 27),
                child: isBreeze
                    ? BreezeProgressBar(
                        value: t.total > 0 || t.frames > 0 || paused
                            ? t.fraction
                            : null,
                        state: paused
                            ? BreezeProgressState.paused
                            : BreezeProgressState.active,
                      )
                    : MaterialProgressBar(
                        value: t.total > 0 || t.frames > 0 || paused
                            ? t.fraction
                            : null,
                        state: paused
                            ? MaterialProgressState.paused
                            : MaterialProgressState.active,
                        height: 3,
                      ),
              ),
            ],
            if (failed && t.error.isNotEmpty) ...[
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.only(left: 27),
                child: Text(
                  t.error,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isBreeze ? pal!.negative : s.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
