import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/model.dart';
import '../shared/components.dart';
import '../platforms/windows/downloads.dart';
import 'preview.dart';

import 'task_actions.dart';

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});
  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  int filter = 0;
  @override
  Widget build(BuildContext c) {
    if (windows(c)) return const WindowsDownloads();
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
    final groups = [
      all,
      all
          .where((v) => activeStates.contains(v.state) || v.state == 'paused')
          .toList(),
      all.where((v) => finished.contains(v.state)).toList(),
      all.where((v) => v.state == 'failed').toList(),
    ];
    final list = groups[filter],
        active = groups[1]
            .where((v) => activeStates.contains(v.state))
            .toList();
    final paused = groups[1].length > active.length;
    final speed = active.fold<int>(0, (n, t) => n + t.speed);
    const titles = ['全部', '进行中', '已完成', '失败'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < titles.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: filter == i,
                    showCheckmark: false,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                    onSelected: (_) => setState(() => filter = i),
                    label: Text('${titles[i]} ${groups[i].length}'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                active.isEmpty
                    ? '${all.length} 条记录'
                    : '${active.length} 项  ·  ${bytes(speed)}/s',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette(c).onSurfaceVariant),
              ),
            ),
            if (active.isNotEmpty)
              tool(c, '全部暂停', Icons.pause, () => m.control('pause')),
            if (paused)
              tool(c, '全部继续', Icons.play_arrow, () => m.control('resume')),
            if (groups[3].isNotEmpty)
              tool(c, '重试全部失败项', Icons.refresh, () => m.control('retry')),
            if (all.length > groups[1].length)
              tool(c, '清除历史', Icons.delete_sweep_outlined, () async {
                if (await ask(
                  c,
                  '清除历史记录？',
                  '保留已下载的文件和仍在队列中的任务。',
                  confirm: '清除',
                )) {
                  await m.control('clear');
                }
              }),
          ],
        ),
        const Divider(),
        Expanded(
          child: list.isEmpty
              ? const EmptyView(Icons.inbox_outlined, '暂无记录', '此分类下还没有任务。')
              : ListView.separated(
                  key: PageStorageKey(filter),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (c, i) =>
                      _Task(key: ValueKey(list[i].id), task: list[i], model: m),
                ),
        ),
      ],
    );
  }
}

class _Task extends StatelessWidget {
  const _Task({super.key, required this.task, required this.model});
  final TaskView task;
  final AppModel model;
  @override
  Widget build(BuildContext c) {
    final t = task, s = palette(c);
    final busy = activeStates.contains(t.state),
        done = finished.contains(t.state);
    final failed = t.state == 'failed', paused = t.state == 'paused';
    final status = labels[t.state] ?? t.state;
    final details = [
      if (t.frames > 0)
        '${t.frame} / ${t.frames} 帧'
      else if (t.total > 0)
        busy || paused
            ? '${bytes(t.written)} / ${bytes(t.total)}'
            : bytes(t.total),
      if (busy && t.speed > 0) '${bytes(t.speed)}/s',
      if (busy && t.total > t.written && t.frames == 0)
        '剩余 ${bytes(t.total - t.written)}',
    ];
    final ext = p.extension(t.relative).toLowerCase();
    final color = failed
        ? s.error
        : done
        ? s.primary
        : s.onSurfaceVariant;
    final icon = videoTypes.contains(ext)
        ? Icons.movie_outlined
        : previewTypes.contains(ext)
        ? Icons.image_outlined
        : Icons.insert_drive_file_outlined;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: done
            ? () => openDownload(c, model, task)
            : failed
            ? () => showDialog<void>(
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
          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 0),
          child: Column(
            children: [
              Row(
                children: [
                  if (MediaQuery.sizeOf(c).width >= 480) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: color.withValues(alpha: .09),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(icon, color: color, size: 22),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.basename(t.relative),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          p.dirname(t.relative),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: s.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (busy && t.state != 'exporting')
                    tool(
                      c,
                      '暂停',
                      Icons.pause,
                      () => model.control('pause', t.id),
                    ),
                  if (paused)
                    tool(
                      c,
                      '继续',
                      Icons.play_arrow,
                      () => model.control('resume', t.id),
                    ),
                  if (failed)
                    tool(
                      c,
                      '重试',
                      Icons.refresh,
                      () => model.control('retry', t.id),
                    ),
                  if ((busy || paused) && t.state != 'exporting')
                    tool(c, '取消任务', Icons.close, () async {
                      if (await ask(
                        c,
                        '取消下载？',
                        '将清理未完成的分片，已下载的文件会保留。',
                        confirm: '取消下载',
                      )) {
                        await model.control('cancel', t.id);
                      }
                    }),
                  if (done) ...[
                    tool(
                      c,
                      '打开文件',
                      Icons.open_in_new,
                      () => openDownload(c, model, task, external: true),
                    ),
                  ],
                  if (!busy && !paused)
                    tool(
                      c,
                      '移除记录',
                      Icons.clear,
                      () => model.control('clear', t.id),
                    ),
                ],
              ),
              if (busy || paused) ...[
                const SizedBox(height: 12),
                meter(c, t.total > 0 || paused ? t.fraction : null),
              ],
              const SizedBox(height: 7),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 3,
                  children: [
                    Text(
                      '$status${busy && t.total > 0 ? '  ${(t.fraction * 100).toStringAsFixed(1)}%' : ''}',
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details.join('  ·  '),
                        style: TextStyle(
                          fontSize: 12,
                          color: s.onSurfaceVariant,
                        ),
                      ),
                    if (failed)
                      Text(
                        t.error,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: s.error),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
