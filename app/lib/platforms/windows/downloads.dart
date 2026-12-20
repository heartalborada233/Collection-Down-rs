import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../core/model.dart';
import '../../features/task_actions.dart';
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

  @override
  Widget build(BuildContext c) {
    final stream = ref.watch(tasksProvider);
    final m = ref.read(appProvider);
    final all = stream.value;
    final view = TransferView(all ?? const [], filter, sort);
    return LayoutBuilder(
      builder: (context, box) {
        // The normal table reserves columns for status, numeric values,
        // three row actions, a thumbnail and a readable filename.
        final columns = TransferColumns(c, box.maxWidth - 12);
        return CustomScrollView(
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
                      const Heading('下载管理', level: 1),
                      if (view.counts[1] > 0)
                        Text(
                          '${view.counts[1]} 项进行中   ·   ${bytes(view.speed)}/s',
                          style: TextStyle(color: c.secondary),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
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
                    _TransferTools(
                      m,
                      view,
                      sort: sort,
                      onSort: (s) => setState(() => sort = s),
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
                      )
                    else if (columns.wide)
                      columns.header(c),
                  ],
                ],
              ),
            ),
            if (!stream.hasError && view.rows.isNotEmpty)
              SliverList.separated(
                itemCount: view.rows.length,
                separatorBuilder: (_, _) => const Rule(),
                itemBuilder: (context, i) {
                  final t = view.rows[i];
                  return TransferRow(
                    key: ValueKey(t.id),
                    model: m,
                    task: t,
                    columns: columns,
                  );
                },
              ),
          ],
        );
      },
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
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Command(
                  '全部暂停',
                  f.WindowsIcons.pause,
                  view.canPause ? () => m.control('pause') : null,
                  iconOnly: compact,
                ),
                Command(
                  '全部继续',
                  f.WindowsIcons.play,
                  view.counts[2] > 0 ? () => m.control('resume') : null,
                  iconOnly: compact,
                ),
                Command(
                  '重试全部失败项',
                  f.WindowsIcons.refresh,
                  view.counts[4] > 0 ? () => m.control('retry') : null,
                  iconOnly: compact,
                ),
                Command(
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
                  iconOnly: compact,
                ),
              ],
            ),
            SizedBox(
              width: 60 + c.scaled(80),
              child: WindowsPicker<TransferSort>(
                label: '下载排序',
                value: sort,
                onChanged: onSort,
                choices: {for (final s in TransferSort.values) s: s.title},
              ),
            ),
          ],
        );
      },
    );
  }
}
