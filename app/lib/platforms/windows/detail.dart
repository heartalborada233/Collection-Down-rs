import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/model.dart';
import '../../features/preview.dart';
import '../../shared/components.dart';
import 'controls.dart';
import 'dialog.dart';
import 'motion.dart';
import 'resource_menu.dart';
import 'scrolling.dart';
import 'window_frame.dart';

class WindowsDetail extends StatefulWidget {
  const WindowsDetail(this.m, {super.key, required this.confirm});
  final AppModel m;
  final Future<void> Function() confirm;

  @override
  State<WindowsDetail> createState() => _WindowsDetailState();
}

class _WindowsDetailState extends State<WindowsDetail> {
  AppModel get m => widget.m;
  bool confirming = false;
  bool grid = true;
  final treeScroll = WindowsScrollController();
  final gridScroll = WindowsScrollController();
  final shortcuts = FocusNode(debugLabel: '资源详情', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    // Pointer navigation may leave primary focus on the shell. Move it into
    // the detail page once so Ctrl+A / Ctrl+D work before the first Tab.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !shortcuts.hasFocus &&
          ModalRoute.isCurrentOf(context) == true) {
        shortcuts.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    shortcuts.dispose();
    gridScroll.dispose();
    treeScroll.dispose();
    super.dispose();
  }

  Future<void> confirm() async {
    if (confirming || m.selected.isEmpty || m.busy) return;
    confirming = true;
    try {
      await widget.confirm();
    } finally {
      confirming = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final hasRows = m.rows.isNotEmpty;
    final canDownload = m.selected.isNotEmpty && !m.busy;
    final resources = hasRows ? m.visible : const <int>[];
    final inspector = hasRows
        ? Surface(
            child: Inspector(
              m.rows[m.current],
              m.catalog!.version,
              key: ValueKey(m.rows[m.current].key),
            ),
          )
        : null;
    Widget? tree;
    (bool, bool)? layout;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            m.selectAll(true),
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): () {
          if (canDownload) confirm();
        },
      },
      child: Focus(
        focusNode: shortcuts,
        child: LayoutBuilder(
          builder: (context, viewport) {
            final scrollTitle =
                hasRows && viewport.maxHeight < 140 + c.scaled(244);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!scrollTitle) ...[_Identity(m), const SizedBox(height: 16)],
                if (m.busy && hasRows) meter(c, null),
                Expanded(
                  child: hasRows
                      ? LayoutBuilder(
                          builder: (ctx, box) {
                            // Tree chrome (indent, checkbox, thumbnail and menu), a readable
                            // name, the column gap and space for the file list on the right.
                            final treeMin = 172 + c.scaled(210);
                            final inspectorMin = 76 + c.scaled(212);
                            const gap = 16.0;
                            final split =
                                box.maxWidth >= treeMin + gap + inspectorMin;
                            // Keep the catalog and controllers mounted as each
                            // drag updates the width of the inspector.
                            if (layout != (split, scrollTitle)) {
                              layout = (split, scrollTitle);
                              tree = Surface(
                                padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                                child: _ResourceList(
                                  m,
                                  split: split,
                                  grid: grid,
                                  visible: resources,
                                  onToggle: () => setState(() => grid = !grid),
                                  scroll: grid ? gridScroll : treeScroll,
                                  includeTitle: scrollTitle,
                                ),
                              );
                            }
                            if (!split) return tree!;
                            final width = (box.maxWidth * .36)
                                .clamp(
                                  inspectorMin,
                                  math.max(inspectorMin, 480.0),
                                )
                                .toDouble();
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: tree!),
                                const SizedBox(width: gap),
                                SizedBox(width: width, child: inspector),
                              ],
                            );
                          },
                        )
                      : ListView(
                          children: [
                            if (m.busy) ...[
                              const Waiting('正在读取资源…'),
                              Center(
                                child: Command(
                                  '取消',
                                  f.WindowsIcons.cancel,
                                  m.back,
                                  shortcut: 'Esc',
                                ),
                              ),
                            ] else if (m.catalog == null)
                              Notice(
                                m.error.isEmpty ? '未能打开资源' : m.error,
                                error: true,
                                retry: m.reload,
                              )
                            else
                              EmptyState(
                                f.WindowsIcons.folder,
                                '没有可用的资源',
                                m.catalog!.warnings.isEmpty
                                    ? '此项目暂未提供可下载的文件。'
                                    : m.catalog!.warnings.join(' · '),
                                action: Command(
                                  '重新获取',
                                  f.WindowsIcons.refresh,
                                  m.reload,
                                  shortcut: 'F5',
                                ),
                              ),
                          ],
                        ),
                ),
                if (hasRows) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Announcement(
                        '已选 ${m.selected.length} / ${m.selectable} 项',
                        style: c.type.bodyStrong,
                      ),
                      Command(
                        '下载所选',
                        f.WindowsIcons.download,
                        canDownload ? confirm : null,
                        primary: true,
                        shortcut: 'Ctrl+D',
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity(this.m, {this.compact = false});
  final bool compact;
  final AppModel m;
  @override
  Widget build(BuildContext context) {
    final target = m.target;
    final summary = [
      if (target != null) '${target.suit ? '装扮' : '收藏集'}  #${target.id}',
      if (m.catalog != null) '${m.selectable} 项资源',
    ].join('   ·   ');
    return Row(
      children: [
        if (context.findAncestorWidgetOfExactType<WindowFrame>() == null) ...[
          Command(
            '返回搜索',
            f.WindowsIcons.back,
            m.back,
            iconOnly: true,
            shortcut: 'Alt+←',
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              f.Tooltip(
                excludeFromSemantics: true,
                message: m.title,
                child: compact
                    ? Semantics(
                        headingLevel: 1,
                        child: titleText(
                          m.title,
                          context.type.bodyStrong,
                          maxLines: 1,
                        ),
                      )
                    : Heading(m.title, level: 1, maxLines: 2),
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  summary,
                  maxLines: compact ? 1 : null,
                  overflow: compact ? TextOverflow.ellipsis : null,
                  style: compact
                      ? context.caption
                      : TextStyle(color: context.secondary),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ResourceList extends StatelessWidget {
  const _ResourceList(
    this.m, {
    required this.split,
    required this.scroll,
    required this.grid,
    required this.visible,
    required this.onToggle,
    required this.includeTitle,
  });
  final AppModel m;
  final bool split, includeTitle, grid;
  final List<int> visible;
  final VoidCallback onToggle;
  final WindowsScrollController scroll;
  @override
  Widget build(BuildContext c) {
    final collapse = m.folded.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            // Leave the two bulk operations named even on a narrow split pane.
            final compact = box.maxWidth < 192 + c.scaled(275);
            return f.CommandBar(
              overflowBehavior: f.CommandBarOverflowBehavior.wrap,
              primaryItems: [
                f.CommandBarButton(
                  icon: const Icon(f.WindowsIcons.select_all),
                  label: const Text('全选'),
                  tooltip: '全选 (Ctrl+A)',
                  onPressed: m.selected.length < m.selectable
                      ? () => m.selectAll(true)
                      : null,
                ),
                f.CommandBarButton(
                  icon: const Icon(f.WindowsIcons.clear_selection),
                  label: Text(compact ? '清空' : '清空选择'),
                  tooltip: '清空选择',
                  onPressed: m.selected.isEmpty
                      ? null
                      : () => m.selectAll(false),
                ),
                if (Iterable<int>.generate(m.rows.length).any(m.group))
                  f.CommandBarButton(
                    icon: AnimatedRotation(
                      turns: collapse ? .5 : 0,
                      duration: c.duration(WindowsMotion.feedback),
                      curve: WindowsMotion.control,
                      child: const Icon(f.WindowsIcons.chevron_down),
                    ),
                    label: compact ? null : Text(collapse ? '全部折叠' : '全部展开'),
                    tooltip: collapse ? '全部折叠' : '全部展开',
                    onPressed: m.foldAll,
                  ),
                f.CommandBarButton(
                  icon: Icon(
                    grid
                        ? f.WindowsIcons.bulleted_list
                        : f.WindowsIcons.grid_view,
                  ),
                  label: compact ? null : Text(grid ? '列表视图' : '网格视图'),
                  tooltip: grid ? '列表视图' : '网格视图',
                  onPressed: onToggle,
                ),
                f.CommandBarButton(
                  icon: const Icon(f.WindowsIcons.refresh),
                  label: compact ? null : const Text('刷新'),
                  tooltip: '刷新详情 (F5)',
                  onPressed: m.busy ? null : m.reload,
                ),
              ],
            );
          },
        ),
        const Rule(),
        Expanded(
          child: CustomScrollView(
            primary: false,
            key: PageStorageKey(('resources', m.target?.id, grid)),
            controller: scroll,
            slivers: [
              if (includeTitle)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: _Identity(m, compact: true),
                  ),
                ),
              if (m.error.isNotEmpty)
                SliverToBoxAdapter(
                  child: Notice(m.error, error: true, retry: m.reload),
                ),
              if (m.catalog!.warnings.isNotEmpty)
                SliverToBoxAdapter(
                  child: Notice(
                    m.catalog!.warnings.join(' · '),
                    error: true,
                    retry: m.reload,
                  ),
                ),
              if (grid)
                _ResourceGrid(m, visible, split)
              else
                SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) => _Resource(
                    m,
                    visible[i],
                    split,
                    key: ValueKey(m.rows[visible[i]].key),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pack only consecutive siblings into a grid row. A folder, a change
/// of depth or the end of a branch always starts a new row. One lazy list
/// avoids instantiating an off-screen grid for every category.
class _ResourceGrid extends StatelessWidget {
  const _ResourceGrid(this.m, this.visible, this.split);
  final AppModel m;
  final List<int> visible;
  final bool split;

  @override
  Widget build(BuildContext context) {
    const gap = 10.0;
    final minWidth = 84 + context.scaled(44);
    int? lastColumns;
    Widget? rows;
    return SliverLayoutBuilder(
      builder: (c, box) {
        final columns = math.max(
          1,
          ((box.crossAxisExtent - gap) / (minWidth + gap)).floor(),
        );
        if (lastColumns == columns) return rows!;
        lastColumns = columns;
        final lines = <(int, int)>[];
        for (int start = 0; start < visible.length;) {
          final index = visible[start];
          var end = start + 1;
          if (!m.group(index)) {
            while (end < visible.length &&
                end - start < columns &&
                !m.group(visible[end]) &&
                m.rows[visible[end]].depth == m.rows[index].depth) {
              end++;
            }
          }
          lines.add((start, end));
          start = end;
        }
        return rows = SliverList.builder(
          itemCount: lines.length,
          itemBuilder: (c, line) {
            final (start, end) = lines[line];
            final first = visible[start];
            final depth = m.rows[first].depth;
            if (m.group(first)) {
              return Padding(
                key: ValueKey(('folder', m.rows[first].key)),
                padding: EdgeInsetsDirectional.only(
                  top: line == 0 ? 4 : 10,
                  bottom: 2,
                  start: math.min(depth * 16.0, 48),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: depth == 0
                        ? c.colors.subtleFillColorSecondary
                        : c.colors.cardBackgroundFillColorSecondary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: _Resource(m, first, split, grid: true),
                ),
              );
            }
            return Padding(
              key: ValueKey(('row', m.rows[first].key)),
              padding: EdgeInsetsDirectional.fromSTEB(
                gap + (depth - 1).clamp(0, 3) * 16,
                gap,
                gap,
                0,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < columns; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Expanded(
                      child: start + i < end
                          ? _Resource(
                              m,
                              visible[start + i],
                              split,
                              grid: true,
                              key: ValueKey(m.rows[visible[start + i]].key),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _Resource extends StatelessWidget {
  const _Resource(
    this.m,
    this.index,
    this.split, {
    super.key,
    this.grid = false,
  });
  final AppModel m;
  final int index;
  final bool split, grid;

  @override
  Widget build(BuildContext c) {
    final row = m.rows[index];
    final group = m.group(index), closed = m.folded.contains(index);
    final selection = m.selection(index);
    final checked = selection.checked;
    final active = split && m.current == index;
    final thumb = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    void inspect() {
      m.selectRow(index);
      if (!split) {
        showWindowsDialog<void>(
          context: c,
          barrierDismissible: true,
          builder: (d) => f.ContentDialog(
            constraints: const BoxConstraints(maxWidth: 510),
            content: Inspector(row, m.catalog!.version),
            actions: [
              f.Button(
                onPressed: () => Navigator.pop(d),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      }
    }

    if (grid && !group) {
      void toggle() => m.check(index, inspect: split);
      return ResourceMenu(
        tile: true,
        selected: active,
        checked: checked == true,
        name: row.name,
        toggle: toggle,
        inspect: inspect,
        child: _GridCard(
          row: row,
          thumbnail: thumb,
          checked: checked == true,
          current: active,
          activate: split ? toggle : inspect,
          toggle: toggle,
          preview: !split || row.assets.isEmpty
              ? null
              : () => showPreview(
                  c,
                  m.catalog!.version,
                  thumb ?? row.assets.first,
                  resource: row,
                ),
        ),
      );
    }

    final formats = row.assets
        .map((a) => a.format.split(' · ').first)
        .toSet()
        .join('  ·  ');
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (group || active)
          titleText(row.name, c.type.bodyStrong, maxLines: 2)
        else
          Text(
            row.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: c.type.body,
          ),
        if (!group && formats.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            formats,
            style: c.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
    return ResourceMenu(
      selected: active,
      checked: checked == true,
      name: row.name,
      toggle: () => m.check(index),
      inspect: row.assets.isEmpty ? null : inspect,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: grid ? 0 : math.min(12.0 * row.depth, 36.0),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 3,
              height: 16,
              child: Center(
                child: AnimatedContainer(
                  duration: c.duration(WindowsMotion.feedback),
                  curve: WindowsMotion.control,
                  width: 3,
                  height: active ? 16 : 0,
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              mixed: checked == null,
              child: f.Checkbox(
                semanticLabel: group ? '选择${row.name}下的全部资源' : '选择${row.name}',
                checked: checked,
                onChanged: (_) => m.check(index),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                expanded: group ? !closed : null,
                headingLevel: group ? (row.depth + 2).clamp(2, 6) : null,
                child: ActionRow(
                  selected: group ? null : active,
                  transparent: true,
                  padding: EdgeInsets.fromLTRB(group ? 0 : 8, 8, 8, 8),
                  onPressed: group ? () => m.fold(index) : inspect,
                  child: Row(
                    children: [
                      if (group)
                        AnimatedRotation(
                          duration: c.duration(WindowsMotion.feedback),
                          curve: WindowsMotion.control,
                          turns: closed ? 0 : .25,
                          child: const Icon(
                            f.WindowsIcons.chevron_right,
                            size: 12,
                          ),
                        )
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox.square(
                            dimension: 44,
                            child: Cover(
                              thumb?.thumbnail ?? '',

                              icon: row.assets.any((a) => a.kind == 1)
                                  ? f.WindowsIcons.video
                                  : f.WindowsIcons.picture,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      if (group && row.depth == 0) ...[
                        Icon(
                          closed
                              ? f.WindowsIcons.folder
                              : f.WindowsIcons.folder_open,
                          color: c.accent,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(child: name),
                      if (group) ...[
                        const SizedBox(width: 6),
                        Text(
                          selection.count == 0
                              ? '${selection.total} 项'
                              : '${selection.count} / ${selection.total} 项',
                          style: c.caption?.copyWith(
                            color: selection.count == 0
                                ? c.secondary
                                : c.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ] else if (!split)
                        Icon(
                          f.WindowsIcons.chevron_right,
                          size: 12,
                          color: c.secondary,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (group && row.assets.isNotEmpty)
              Command('查看资源', f.WindowsIcons.view, inspect, iconOnly: true),
          ],
        ),
      ),
    );
  }
}

class _GridCard extends StatelessWidget {
  const _GridCard({
    required this.row,
    required this.thumbnail,
    required this.checked,
    required this.current,
    required this.activate,
    required this.toggle,
    required this.preview,
  });
  final ResourceView row;
  final AssetView? thumbnail;
  final bool checked, current;
  final VoidCallback activate, toggle;
  final VoidCallback? preview;

  @override
  Widget build(BuildContext c) {
    final hasVideo = row.assets.any((a) => a.kind == 1 || a.kind == 4);
    return Stack(
      children: [
        f.Tooltip(
          message: row.name,
          excludeFromSemantics: true,
          child: GestureDetector(
            onDoubleTap: preview,
            child: ActionRow(
              onPressed: activate,
              selected: current,
              outline: true,
              lift: false,
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(7),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Cover(
                            thumbnail?.thumbnail ?? '',
                            icon: hasVideo
                                ? f.WindowsIcons.video
                                : f.WindowsIcons.picture,
                          ),
                          if (hasVideo && thumbnail != null)
                            PositionedDirectional(
                              bottom: 6,
                              start: 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: c.contrast
                                      ? c.colors.solidBackgroundFillColorBase
                                      : const Color(0xb81a1a1a),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  child: Icon(
                                    f.WindowsIcons.video,
                                    size: 12,
                                    color: c.contrast
                                        ? c.accent
                                        : const Color(0xffffffff),
                                    semanticLabel: '包含视频',
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 7),
                    child: SizedBox(
                      height: c.scaled(32).ceilToDouble(),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          row.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: c.type.caption,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        PositionedDirectional(
          top: 7,
          end: 7,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.colors.solidBackgroundFillColorBase,
              borderRadius: BorderRadius.circular(4),
            ),
            child: f.Checkbox(
              semanticLabel: '选择${row.name}',
              checked: checked,
              onChanged: (_) => toggle(),
            ),
          ),
        ),
        if (checked || current)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: checked || c.contrast
                        ? c.accent
                        : c.accent.withValues(alpha: .65),
                    width: checked ? 2 : 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class Inspector extends StatefulWidget {
  const Inspector(this.resource, this.version, {super.key});
  final ResourceView resource;
  final int version;

  @override
  State<Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<Inspector> {
  final scroll = WindowsScrollController();
  ResourceView get resource => widget.resource;
  int get version => widget.version;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final image = resource.assets
        .where((a) => a.thumbnail.isNotEmpty)
        .firstOrNull;
    return LayoutBuilder(
      builder: (c, box) {
        final filesHeight = resource.assets.length * (17 + c.scaled(36));
        final space = box.maxHeight - filesHeight - 32 - c.scaled(24);
        // The tree is the primary scroller. Only show the inspector's thumb
        // during scroll when many formats or larger text need extra space.
        return ScrollConfiguration(
          behavior: const WindowsScrollBehavior(transient: true),
          child: ListView(
            primary: false,
            key: ValueKey(resource.key),
            controller: scroll,
            padding: EdgeInsets.zero,
            children: [
              _InspectorHeader(
                resource,
                image,
                space,
                onPreview: image == null
                    ? null
                    : () => showPreview(c, version, image, resource: resource),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Heading('文件预览', level: 3),
                  Text('${resource.assets.length} 个文件', style: c.caption),
                ],
              ),
              const SizedBox(height: 8),
              for (final asset in resource.assets) ...[
                const Rule(),
                _file(c, asset),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _file(BuildContext c, AssetView asset) {
    return f.Tooltip(
      excludeFromSemantics: true,
      message: asset.relative,
      child: ActionRow(
        key: ValueKey(('preview-file', asset.index)),
        label: '打开预览 · ${asset.relative}',
        onPressed: () => showPreview(c, version, asset, resource: resource),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          children: [
            Icon(
              switch (asset.kind) {
                1 || 4 => f.WindowsIcons.play,
                2 => f.WindowsIcons.document,
                _ => f.WindowsIcons.picture,
              },
              color: c.accent,
              size: 16,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(asset.label),
                  const SizedBox(height: 2),
                  Text(asset.format, style: c.caption),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ExcludeSemantics(
              child: Icon(
                f.WindowsIcons.open_in_new_window,
                size: 14,
                color: c.secondary,
              ),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// Keep portrait art alongside the metadata. Only the actual artwork is a
/// button, even when the inspector is much wider than the image.
class _InspectorHeader extends StatefulWidget {
  const _InspectorHeader(
    this.resource,
    this.image,
    this.space, {
    this.onPreview,
  });
  final ResourceView resource;
  final AssetView? image;
  final double space;
  final VoidCallback? onPreview;

  @override
  State<_InspectorHeader> createState() => _InspectorHeaderState();
}

class _InspectorHeaderState extends State<_InspectorHeader> {
  double? measured;

  @override
  Widget build(BuildContext context) {
    final resource = widget.resource;
    final image = widget.image;
    final known = resource.width > 0 && resource.height > 0;
    final ratio = known ? resource.width / resource.height : measured ?? 1.0;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        f.Tooltip(
          excludeFromSemantics: true,
          message: resource.name,
          child: Heading(resource.name, maxLines: 2),
        ),
        if (known) ...[
          const SizedBox(height: 6),
          Text(
            '${resource.width} × ${resource.height}',
            style: TextStyle(color: context.secondary),
          ),
        ],
      ],
    );
    if (image == null) return details;
    return LayoutBuilder(
      builder: (c, constraints) {
        final width = constraints.maxWidth;
        final side = ratio <= 1 && width >= 104 + c.scaled(136);
        final maxWidth = side
            ? math.min(width * .4, math.max(88.0, width - 16 - c.scaled(184)))
            : width;
        final maxHeight = (widget.space - (side ? 0 : c.scaled(84))).clamp(
          128.0,
          288.0,
        );
        final height = math.min(maxWidth / ratio, maxHeight);
        final art = SizedBox(
          width: math.max(32, height * ratio),
          height: math.max(32, height),
          child: _ArtworkButton(
            asset: image,
            onPressed: widget.onPreview!,
            onRatio: known
                ? null
                : (v) {
                    if (mounted && measured != v) setState(() => measured = v);
                  },
          ),
        );
        return side
            ? Row(
                children: [
                  art,
                  const SizedBox(width: 16),
                  Expanded(child: details),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  details,
                  const SizedBox(height: 12),
                  Center(child: art),
                ],
              );
      },
    );
  }
}

class _ArtworkButton extends StatelessWidget {
  const _ArtworkButton({
    required this.asset,
    required this.onPressed,
    this.onRatio,
  });
  final AssetView asset;
  final VoidCallback onPressed;
  final ValueChanged<double>? onRatio;

  @override
  Widget build(BuildContext context) {
    final label = '预览${asset.label}';
    final radius = BorderRadius.circular(6);
    final cover = ClipRRect(
      borderRadius: radius,
      child: Cover(
        asset.thumbnail,
        fit: BoxFit.contain,
        icon: f.WindowsIcons.picture,
        onAspectRatio: onRatio,
      ),
    );
    return f.Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: f.HoverButton(
        key: const ValueKey('inspector-artwork'),
        onPressed: onPressed,
        builder: (c, states) {
          final focused = states.contains(WidgetState.focused);
          final pressed = states.contains(WidgetState.pressed);
          final reveal =
              focused || pressed || states.contains(WidgetState.hovered);
          return Semantics(
            button: true,
            label: label,
            child: f.FocusBorder(
              focused: focused,
              child: AnimatedScale(
                scale: pressed
                    ? .975
                    : reveal
                    ? 1.015
                    : 1,
                curve: WindowsMotion.control,
                duration: c.duration(
                  pressed ? WindowsMotion.press : WindowsMotion.feedback,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    cover,
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.fromBorderSide(c.cardBorder),
                      ),
                    ),
                    PositionedDirectional(
                      end: 4,
                      bottom: 4,
                      child: AnimatedOpacity(
                        opacity: reveal ? 1 : 0,
                        duration: c.duration(WindowsMotion.feedback),
                        curve: WindowsMotion.control,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: c.contrast
                                ? c.colors.solidBackgroundFillColorBase
                                : const Color(0xb3000000),
                          ),
                          child: Icon(
                            f.WindowsIcons.full_screen,
                            size: 12,
                            color: c.contrast
                                ? c.accent
                                : const Color(0xffffffff),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class Confirmation extends StatelessWidget {
  const Confirmation({
    super.key,
    required this.counts,
    required this.directory,
    required this.overwrite,
    required this.enabled,
    required this.toggle,
    required this.count,
    required this.submit,
  });
  final List<int> counts;
  final String directory;
  final bool overwrite;
  final Set<int> enabled;
  final ValueChanged<int> toggle;
  final int count;
  final VoidCallback? submit;
  @override
  Widget build(BuildContext c) => f.ContentDialog(
    constraints: const BoxConstraints(maxWidth: 520),
    title: const Heading('确认下载'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < types.length; i++)
            if (counts[i] > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    f.Checkbox(
                      checked: enabled.contains(i),
                      semanticLabel: types[i],
                      onChanged: (_) => toggle(i),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => toggle(i),
                        excludeFromSemantics: true,
                        child: Text(types[i]),
                      ),
                    ),
                    Text('${counts[i]}', textAlign: TextAlign.right),
                  ],
                ),
              ),
          const SizedBox(height: 16),
          const Rule(),
          const SizedBox(height: 16),
          const Heading('保存到', level: 3),
          const SizedBox(height: 6),
          Text(directory, style: TextStyle(color: c.secondary)),
          const SizedBox(height: 12),
          if (overwrite)
            const f.InfoBar(
              title: Text('同名文件将被覆盖'),
              severity: f.InfoBarSeverity.warning,
            )
          else
            Text('已存在的文件将跳过。', style: TextStyle(color: c.secondary)),
        ],
      ),
    ),
    actions: [
      f.FilledButton(
        onPressed: submit,
        child: Announcement('下载 $count 个文件', align: TextAlign.center),
      ),
      f.Button(onPressed: () => Navigator.pop(c), child: const Text('取消')),
    ],
  );
}
