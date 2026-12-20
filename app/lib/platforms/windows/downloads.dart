import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../core/model.dart';
import '../../features/task_actions.dart';
import '../../features/task_groups.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'scrolling.dart';
import 'transfer_row.dart';

enum TransferSort {
  recent('最新添加'),
  name('文件名'),
  largest('文件大小');

  const TransferSort(this.title);
  final String title;
}

/// Derive counts, filtered rows, bulk command availability and sort order
/// from the very same SQLite queue snapshot. Never reorder the download jobs.
class TransferView {
  TransferView(this.all, this.filter, TransferSort sort) {
    for (final t in all) {
      final active = activeStates.contains(t.state);
      final group = active
          ? 1
          : t.state == 'paused'
          ? 2
          : finished.contains(t.state)
          ? 3
          : t.state == 'failed'
          ? 4
          : 0;
      counts[0]++;
      if (group != 0) counts[group]++;
      if (active) speed += t.speed;
      if (active && t.state != 'exporting') canPause = true;
      if (filter == 0 || group == filter) rows.add(t);
    }
    if (sort != TransferSort.recent) {
      rows.sort((a, b) {
        final cmp = sort == TransferSort.name
            ? path.basename(a.relative).compareTo(path.basename(b.relative))
            : b.total.compareTo(a.total);
        return cmp == 0 ? a.id.compareTo(b.id) : cmp;
      });
    }
  }

  static const titles = ['全部', '进行中', '已暂停', '已完成', '失败'];
  static const empty = [
    '还没有下载任务',
    '没有正在下载的任务',
    '没有暂停的任务',
    '还没有已完成的下载',
    '没有失败的下载',
  ];
  final List<TaskView> all;
  final int filter;
  final rows = <TaskView>[];
  final counts = List<int>.filled(titles.length, 0);
  int speed = 0;
  bool canPause = false;
  bool get canClear => all.length > counts[1] + counts[2];
  bool get filtered => filter != 0;
  List<String> get labels => [
    for (final (i, name) in titles.indexed) '$name  ${counts[i]}',
  ];
}

class WindowsDownloads extends ConsumerStatefulWidget {
  const WindowsDownloads({super.key});
  @override
  ConsumerState<WindowsDownloads> createState() => _WindowsDownloadsState();
}

class _WindowsDownloadsState extends ConsumerState<WindowsDownloads> {
  final scroll = WindowsScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  int filter = 0;
  TransferSort sort = TransferSort.recent;
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext c) {
    final stream = ref.watch(tasksProvider);
    final m = ref.read(appProvider);
    final all = stream.value;
    final view = TransferView(all ?? const [], filter, sort);
    final groups = groupTasks(view.rows);
    final showTools = !stream.hasError && all != null && all.isNotEmpty;
    bool? lastWide;
    Widget? list;
    return Stack(
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final columns = TransferColumns(c, box.maxWidth - 12);
            if (lastWide == columns.wide) return list!;
            lastWide = columns.wide;
            return list = CustomScrollView(
              key: const PageStorageKey('downloads'),
              controller: scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 6,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 14,
                            children: [
                              const Heading('下载管理', level: 1),
                              if (view.counts[1] > 0)
                                Text(
                                  '${view.counts[1]} 项进行中   ·   ${bytes(view.speed)}/s',
                                  style: TextStyle(
                                    color: c.secondary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          Command(
                            '打开下载目录',
                            f.WindowsIcons.open_folder_horizontal,
                            m.settings.directory.isEmpty
                                ? null
                                : () => openWindowsDirectory(
                                    m,
                                    m.settings.directory,
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (stream.hasError)
                        Notice(
                          readable(stream.error!),
                          error: true,
                          retry: () => ref.invalidate(tasksProvider),
                        )
                      else if (all == null)
                        const Waiting('正在读取下载记录…')
                      else if (all.isEmpty)
                        EmptyState(
                          f.WindowsIcons.download,
                          TransferView.empty[0],
                          '在资源详情中勾选需要的文件，然后选择“下载所选”。',
                          action: Command(
                            '浏览资源',
                            f.WindowsIcons.search,
                            () => m.navigate(0),
                            primary: true,
                          ),
                        )
                      else ...[
                        ViewSelector(
                          name: '下载状态',
                          labels: view.labels,
                          index: filter,
                          onChanged: (n) => setState(() => filter = n),
                        ),
                        const SizedBox(height: 12),
                        if (view.filtered) ...[
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            children: [
                              Announcement(
                                '${TransferView.titles[filter]} · ${view.rows.length} 项',
                              ),
                              f.HyperlinkButton(
                                onPressed: () => setState(() => filter = 0),
                                child: const Text('清除筛选'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (view.rows.isEmpty)
                          EmptyState(
                            f.WindowsIcons.filter,
                            TransferView.empty[filter],
                            '清除筛选可查看全部 ${all.length} 条记录。',
                          ),
                      ],
                    ],
                  ),
                ),
                if (!stream.hasError && groups.isNotEmpty)
                  SliverList.separated(
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final g = groups[i];
                      final isOpen = _expanded.contains(g.key);
                      return TransferGroupCard(
                        key: ValueKey(g.key),
                        model: m,
                        group: g,
                        expanded: isOpen,
                        columns: columns,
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
                if (showTools)
                  SliverToBoxAdapter(
                    child: SizedBox(height: 48 + c.scaled(20)),
                  ),
              ],
            );
          },
        ),
        if (showTools)
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: _TransferTools(
              m,
              view,
              sort: sort,
              onSort: (s) => setState(() => sort = s),
            ),
          ),
      ],
    );
  }
}

class _TransferTools extends StatelessWidget {
  const _TransferTools(
    this.m,
    this.view, {
    required this.sort,
    required this.onSort,
  });
  final AppModel m;
  final TransferView view;
  final TransferSort sort;
  final ValueChanged<TransferSort> onSort;

  @override
  Widget build(BuildContext c) {
    return LayoutBuilder(
      builder: (c, box) {
        final compact = box.maxWidth < 316 + c.scaled(390);
        f.CommandBarButton command(
          String label,
          IconData icon,
          VoidCallback? invoke,
        ) => f.CommandBarButton(
          icon: Icon(icon),
          label: Text(label),
          tooltip: label,
          onPressed: invoke,
        );
        return Center(
          child: Container(
            key: const ValueKey('download-tools'),
            padding: const EdgeInsetsDirectional.only(
              start: 2,
              end: 8,
              top: 2,
              bottom: 2,
            ),
            decoration: BoxDecoration(
              color: c.flyoutFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.fromBorderSide(c.flyoutBorder),
              boxShadow: c.contrast
                  ? null
                  : const [
                      BoxShadow(
                        blurRadius: 16,
                        offset: Offset(0, 4),
                        color: Color(0x24000000),
                      ),
                      BoxShadow(
                        blurRadius: 3,
                        offset: Offset(0, 1),
                        color: Color(0x14000000),
                      ),
                    ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                f.CommandBar(
                  overflowBehavior: f.CommandBarOverflowBehavior.noWrap,
                  isCompact: compact,
                  primaryItems: [
                    command(
                      '全部暂停',
                      f.WindowsIcons.pause,
                      view.canPause ? () => m.control('pause') : null,
                    ),
                    command(
                      '全部继续',
                      f.WindowsIcons.play,
                      view.counts[2] > 0 ? () => m.control('resume') : null,
                    ),
                    command(
                      '重试全部失败项',
                      f.WindowsIcons.refresh,
                      view.counts[4] > 0 ? () => m.control('retry') : null,
                    ),
                    command(
                      '清除历史',
                      f.WindowsIcons.delete,
                      view.canClear
                          ? () async {
                              if (await ask(
                                c,
                                '清除历史记录？',
                                '移除已完成、已跳过、失败和已取消的记录。下载的文件及仍在队列中的任务会保留。',
                                confirm: '清除',
                              )) {
                                await m.control('clear');
                              }
                            }
                          : null,
                    ),
                  ],
                ),
                Container(
                  width: 1,
                  height: 20,
                  margin: const EdgeInsetsDirectional.only(start: 2, end: 10),
                  color: c.colors.dividerStrokeColorDefault,
                ),
                Flexible(
                  child: SizedBox(
                    width: 60 + c.scaled(72),
                    child: WindowsPicker<TransferSort>(
                      label: '下载排序',
                      value: sort,
                      onChanged: onSort,
                      choices: {
                        for (final s in TransferSort.values) s: s.title,
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
