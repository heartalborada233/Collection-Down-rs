import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../core/model.dart';
import '../../features/task_actions.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'share.dart';
import '../../shared/search_feed.dart';

class WindowsSearch extends StatelessWidget {
  const WindowsSearch(this.m, {super.key});
  final AppModel m;
  @override
  Widget build(BuildContext context) {
    final results = m.searched && !m.byId;
    return SearchFeed(
      m,
      withQuery: true,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Heading('资源搜索', level: 1),
              const SizedBox(height: 20),
              _Query(m),
              if (m.busy && results) ...[
                const SizedBox(height: 8),
                meter(context, null),
              ],
              if (m.error.isNotEmpty && !m.byId) ...[
                const SizedBox(height: 12),
                Notice(m.error, error: true, retry: () => m.run(refresh: true)),
              ],
              const SizedBox(height: 24),
              if (results)
                _ResultBar(m)
              else if (m.busy)
                const Waiting('正在查询资源…')
              else
                _Suggestions(m),
            ],
          ),
        ),
        if (results && m.hits.isEmpty && !m.busy)
          SliverToBoxAdapter(
            child: EmptyState(
              f.WindowsIcons.search,
              m.csv && m.submitted.isEmpty ? '索引中暂无收藏集' : '没有匹配的资源',
              m.csv ? '可以刷新索引或清除筛选条件。' : '换一个关键词，或切换到 ID 查询。',
            ),
          ),
        if (results && m.hits.isNotEmpty)
          m.csv
              ? _ArchiveList(m)
              : SearchWaterfall(
                  m,
                  tile: (c, hit, correction) =>
                      _CoverTile(hit, correction, () => m.open(hit)),
                ),
      ],
    );
  }
}

class _Query extends ConsumerWidget {
  const _Query(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final reader = ref.watch(shareProvider);
    final label = m.busy
        ? '取消'
        : m.csv
        ? '刷新索引'
        : m.byId
        ? '打开'
        : '搜索';
    final icon = m.busy
        ? f.WindowsIcons.cancel
        : m.csv
        ? f.WindowsIcons.refresh
        : m.byId
        ? f.WindowsIcons.open_in_new_window
        : f.WindowsIcons.search;
    final field = Semantics(
      label: hints[m.mode],
      child: f.Tooltip(
        excludeFromSemantics: true,
        message: '${hints[m.mode]} (Ctrl+L)',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: f.TextBox(
            controller: m.query,
            cursorWidth: 1.5,
            cursorColor: c.colors.textFillColorPrimary,
            showCursor: true,
            decoration: inputDecoration(c),
            focusNode: m.focus,
            placeholder: hints[m.mode],
            keyboardType: m.byId ? TextInputType.number : TextInputType.text,
            textInputAction: TextInputAction.search,
            // Successful submissions move focus in the model. Keeping focus here
            // lets users correct an invalid ID and reverse-tab back to the mode.
            onEditingComplete: () {},
            onChanged: m.changed,
            onSubmitted: (_) => m.run(),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            suffixMode: f.OverlayVisibilityMode.editing,
            suffix: Command(
              '清空输入',
              f.WindowsIcons.cancel,
              () {
                m.query.clear();
                m.changed('');
                m.focus.requestFocus();
              },
              iconOnly: true,
              iconSize: 10,
            ),
          ),
        ),
      ),
    );
    final button = Command(
      label,
      icon,
      m.busy ? m.cancel : () => m.run(refresh: m.csv),
      primary: !m.busy,
      shortcut: m.busy
          ? 'Esc'
          : m.csv
          ? 'F5'
          : 'Enter',
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 96, minHeight: 32),
          child: button,
        ),
        Command(
          reader.reading ? '识别中…' : '二维码',
          f.WindowsIcons.generic_scan,
          reader.reading || m.busy ? null : reader.choose,
        ),
      ],
    );
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ViewSelector(
              name: '查询方式',
              labels: modes,
              index: m.mode,
              onChanged: (i) {
                if (i != m.mode) m.changeMode(i, focusInput: false);
              },
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, box) {
                // Leave room for at least a short placeholder and the clear command.
                if (box.maxWidth < 196 + c.scaled(m.csv ? 256 : 232)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [field, const SizedBox(height: 12), actions],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: field),
                    const SizedBox(width: 12),
                    actions,
                  ],
                );
              },
            ),
            if (m.byId && m.error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    f.WindowsIcons.error_badge,
                    size: 16,
                    color: c.colors.systemFillColorCritical,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Announcement(
                      m.error,
                      style: TextStyle(color: c.colors.systemFillColorCritical),
                    ),
                  ),
                ],
              ),
            ] else if (m.csv) ...[
              const SizedBox(height: 8),
              Text('输入名称或 ID 自动筛选已加载的收藏集。', style: c.caption),
            ] else if (!m.searched && !m.busy) ...[
              const SizedBox(height: 8),
              Text('可拖入分享二维码图片，或按 Ctrl+V 粘贴截图。', style: c.caption),
            ],
          ],
        ),
      ),
    );
  }
}

class _Suggestions extends ConsumerWidget {
  const _Suggestions(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final recent = m.recent.isNotEmpty;
    final entries = recent
        ? m.recent
        : const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')];
    final downloads =
        ref
            .watch(tasksProvider)
            .value
            ?.where((t) => finished.contains(t.state))
            .take(3)
            .toList() ??
        [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(recent ? '最近搜索' : '搜索示例'),
        const SizedBox(height: 12),
        Surface(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              for (final (i, entry) in entries.indexed) ...[
                if (i != 0) const Rule(),
                _Link(
                  icon: [
                    f.WindowsIcons.search,
                    f.WindowsIcons.photo_collection,
                    f.WindowsIcons.personalize,
                  ][entry.$1],
                  label: entry.$1 == 0
                      ? entry.$2
                      : '${entry.$1 == 1 ? '收藏集' : '装扮'} ${entry.$2}',
                  description: [
                    '按关键词搜索收藏集和装扮',
                    '按收藏集 ID 查看资源',
                    '按装扮 ID 查看组件',
                  ][entry.$1],
                  invoke: () =>
                      m.changeMode(entry.$1, text: entry.$2, submit: true),
                ),
              ],
            ],
          ),
        ),
        if (downloads.isNotEmpty) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(child: Heading('最近下载')),
              f.HyperlinkButton(
                onPressed: () => m.navigate(1),
                child: const Text('查看全部'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Surface(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                for (final (i, task) in downloads.indexed) ...[
                  if (i != 0) const Rule(),
                  _Link(
                    icon: f.WindowsIcons.open_file,
                    label: path.basename(task.relative),
                    description: path.dirname(task.relative),
                    invoke: () => openDownload(c, m, task),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({
    required this.icon,
    required this.label,
    required this.description,
    required this.invoke,
  });
  final IconData icon;
  final String label, description;
  final VoidCallback invoke;
  @override
  Widget build(BuildContext c) => ActionRow(
    onPressed: invoke,
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: c.contrast ? null : c.accent.withValues(alpha: .10),
          ),
          child: Icon(icon, color: c.accent, size: 20),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleText(label, c.type.bodyStrong, maxLines: 2),
              const SizedBox(height: 2),
              Text(
                description,
                style: c.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Icon(f.WindowsIcons.chevron_right, size: 12, color: c.secondary),
      ],
    ),
  );
}

class _ResultBar extends StatelessWidget {
  const _ResultBar(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Heading(m.csv ? '收藏集索引' : '搜索结果'),
        Announcement(
          m.csv
              ? '已显示 ${m.hits.length} / ${m.total} 项  ·  ${m.source}'
              : '已加载 ${m.hits.length} 项',
          style: TextStyle(color: c.secondary),
        ),
        if (m.submitted.isNotEmpty)
          f.HyperlinkButton(
            onPressed: m.clearSearch,
            child: Text(m.csv ? '清除筛选' : '清除搜索'),
          ),
      ],
    ),
  );
}

class _ArchiveList extends StatelessWidget {
  const _ArchiveList(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext c) => SliverList.separated(
    itemCount: m.hits.length,
    separatorBuilder: (_, _) => const Rule(),
    itemBuilder: (context, index) {
      final hit = m.hits[index];
      return ActionRow(
        onPressed: () => m.open(hit),
        child: LayoutBuilder(
          builder: (c, box) {
            final name = Text(
              hit.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            );
            final id = Text('#${hit.id}', style: TextStyle(color: c.secondary));
            if (box.maxWidth < c.scaled(440)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, id],
              );
            }
            return Row(
              children: [
                Icon(
                  f.WindowsIcons.photo_collection,
                  size: 16,
                  color: c.secondary,
                ),
                const SizedBox(width: 12),
                Expanded(child: name),
                const SizedBox(width: 12),
                id,
              ],
            );
          },
        ),
      );
    },
  );
}

class _CoverTile extends StatelessWidget {
  const _CoverTile(this.hit, this.correction, this.open);
  final double correction;
  final SearchHit hit;
  final VoidCallback open;

  @override
  Widget build(BuildContext c) {
    final kind = hit.suit ? '装扮' : '收藏集';
    return f.Tooltip(
      excludeFromSemantics: true,
      message: '${hit.name} · $kind #${hit.id}',
      child: ActionRow(
        onPressed: open,
        padding: EdgeInsets.zero,
        outline: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(7),
              ),
              child: Cover.result(
                hit,
                correction: correction,
                icon: hit.suit
                    ? f.WindowsIcons.personalize
                    : f.WindowsIcons.photo_collection,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: titleText(hit.name, c.type.bodyStrong, maxLines: 2),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                '$kind   #${hit.id}',
                style: c.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
