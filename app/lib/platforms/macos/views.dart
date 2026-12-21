import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:path/path.dart' as p;

import '../../core/bridge/api.dart' as api;
import '../../core/model.dart';
import '../../features/preview.dart' show previewTypes, showPreview, videoTypes;
import '../../features/task_actions.dart';
import '../../features/download_file_info.dart';
import '../../features/task_groups.dart';
import '../../shared/components.dart' show Cover;
import '../../shared/search_feed.dart';
import '../apple/dialogs.dart';
import '../apple/glass.dart';
import '../apple/icons.dart';
import '../apple/motion.dart';
import '../../features/settings_controller.dart';
import '../apple/tokens.dart';
import '../controls.dart';
import 'action_button.dart';
import 'native_window.dart';

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

class MacSearchView extends StatelessWidget {
  const MacSearchView(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        18,
        AppleSpacing.macContentInset,
        18,
        14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!NativeMacWindow.present(context)) ...[
            SearchControls(m),
            const SizedBox(height: 12),
          ],
          if (m.busy) ...[
            const AppleProgressBar(value: null),
            const SizedBox(height: 8),
          ],
          if (m.error.isNotEmpty) ...[
            AppleNotice(
              m.error,
              error: true,
              desktop: true,
              retry: () => m.run(refresh: true),
            ),
            const SizedBox(height: 8),
          ],
          if (m.searched) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 2),
              child: Text(
                m.csv
                    ? '已显示 ${m.hits.length} / ${m.total} 项  ·  ${m.source}'
                    : '“${m.submitted}”  ·  已加载 ${m.hits.length} 项',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.subheadline.copyWith(color: pal.secondaryLabel),
              ),
            ),
            Expanded(
              child: m.hits.isEmpty
                  ? const AppleEmptyView(
                      icon: AppleIcons.searchOff,
                      title: '没有找到相关资源',
                      caption: '换个关键词，或尝试 CSV 查询',
                      desktop: true,
                    )
                  : _buildResults(pal, t),
            ),
          ] else if (m.busy)
            const Expanded(
              child: Center(child: cu.CupertinoActivityIndicator(radius: 12)),
            )
          else
            Expanded(child: _MacSearchSuggestions(m)),
        ],
      ),
    );
  }

  Widget _buildResults(ApplePalette pal, AppleTypography t) {
    if (m.csv) {
      return SearchFeed(
        m,
        slivers: [
          SliverList.builder(
            itemCount: m.hits.length,
            itemBuilder: (_, index) {
              final hit = m.hits[index];
              final radius = BorderRadius.circular(5);
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: index.isOdd ? pal.fillTertiary : null,
                  borderRadius: radius,
                ),
                child: AppleHoverRow(
                  desktop: true,
                  borderRadius: radius,
                  onTap: () => m.open(hit),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        AppleIcons.stack,
                        size: 15,
                        color: pal.secondaryLabel,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hit.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '#${hit.id}',
                        style: t.subheadline.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      );
    }

    return SearchFeed(
      m,
      slivers: [
        SearchWaterfall(
          m,
          tile: (c, h, correction) => _MacResultCard(
            hit: h,
            correction: correction,
            onTap: () => m.open(h),
          ),
        ),
      ],
    );
  }
}

class _MacSearchSuggestions extends StatelessWidget {
  const _MacSearchSuggestions(this.m);
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final options = m.recent.isNotEmpty
        ? m.recent
        : const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')];
    final title = m.recent.isEmpty ? '搜索示例' : '最近搜索';
    final (symbol, heading) = switch (m.mode) {
      1 => (AppleIcons.stack, '按 ID 打开收藏集'),
      2 => (AppleIcons.palette, '按 ID 打开装扮'),
      3 => (AppleIcons.file, '查询 CSV 索引'),
      _ => (AppleIcons.search, '查找收藏集与装扮'),
    };

    return Align(
      alignment: Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(symbol, size: 44, color: pal.tertiaryLabel),
              const SizedBox(height: 12),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: t.largeTitle.copyWith(fontSize: 19),
              ),
              const SizedBox(height: 5),
              Text(
                NativeMacWindow.present(context)
                    ? '按 ⌘F 输入${modes[m.mode]}，或拖入分享二维码。'
                    : '按名称、ID 或 CSV 索引查找，支持拖入或 ⌘V 粘贴分享二维码',
                textAlign: TextAlign.center,
                style: t.subheadline,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 24, 12, 7),
                child: Text(
                  title,
                  style: t.caption.copyWith(
                    color: pal.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AppleGroupedCard(
                desktop: true,
                radius: 9,
                dividerIndent: 40,
                children: [
                  for (final item in options)
                    AppleHoverRow(
                      desktop: true,
                      onTap: () =>
                          m.changeMode(item.$1, text: item.$2, submit: true),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            m.recent.isNotEmpty
                                ? AppleIcons.clock
                                : [
                                    AppleIcons.search,
                                    AppleIcons.stack,
                                    AppleIcons.palette,
                                  ][item.$1],
                            size: 15,
                            color: pal.secondaryLabel,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              item.$2,
                              overflow: TextOverflow.ellipsis,
                              style: t.body,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(modes[item.$1], style: t.subheadline),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacResultCard extends StatefulWidget {
  const _MacResultCard({
    required this.hit,
    required this.correction,
    required this.onTap,
  });

  final SearchHit hit;
  final double correction;
  final VoidCallback onTap;

  @override
  State<_MacResultCard> createState() => _MacResultCardState();
}

class _MacResultCardState extends State<_MacResultCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final radius = BorderRadius.circular(AppleRadii.macCard);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: _pressed ? 0.8 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              color: pal.surface,
              borderRadius: radius,
              border: Border.all(
                color: _hovered
                    ? pal.accent.withValues(alpha: 0.45)
                    : pal.separator,
                width: _hovered ? 1.0 : 0.6,
              ),
              boxShadow: _hovered && !pal.dark
                  ? const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Cover.result(
                    widget.hit,
                    correction: widget.correction,
                    icon: AppleIcons.stack,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 3),
                    child: Text(
                      widget.hit.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.headline,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 11),
                    child: Text(
                      '${widget.hit.suit ? '装扮' : '收藏集'}  ·  #${widget.hit.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.footnote,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail
// ---------------------------------------------------------------------------

Future<void> confirmMacDownload(BuildContext context, AppModel m) async {
  final files = m.chosen;
  final version = m.catalog?.version;
  if (version == null || files.isEmpty) return;
  try {
    final plan = await api.prepareDownload(
      version: version,
      indices: files.map((v) => v.index).toList(),
    );
    if (!context.mounted || m.catalog?.version != version || m.busy) return;
    final counts = plan.counts;
    final enabled = {0, 1, 2};
    if (!files.any((a) => enabled.contains(a.kind))) {
      enabled.addAll(files.map((a) => a.kind));
    }
    final result = await showAppleSheet<List<int>>(
      context,
      macMaxWidth: 440,
      macMaxHeight: 540,
      builder: (d) => StatefulBuilder(
        builder: (d, change) {
          final pal = ApplePalette.of(d, desktop: true);
          final t = AppleTypography.of(d, desktop: true);
          final chosen = files
              .where((v) => enabled.contains(v.kind))
              .map((v) => v.index)
              .toList();
          final submit = chosen.isEmpty ? null : () => Navigator.pop(d, chosen);
          return Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('确认下载', style: t.title.copyWith(fontSize: 16)),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppleGroupedCard(
                          desktop: true,
                          radius: 12,
                          dividerIndent: 42,
                          children: [
                            for (int i = 0; i < types.length; i++)
                              if (counts[i] > 0)
                                AppleHoverRow(
                                  desktop: true,
                                  onTap: () => change(() {
                                    if (!enabled.remove(i)) enabled.add(i);
                                  }),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    children: [
                                      mac.MacosCheckbox(
                                        value: enabled.contains(i),
                                        onChanged: (_) => change(() {
                                          if (!enabled.remove(i)) {
                                            enabled.add(i);
                                          }
                                        }),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(types[i], style: t.body),
                                      ),
                                      Text(
                                        '${counts[i]}',
                                        style: t.subheadline,
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '保存到  ${plan.directory}',
                          style: t.footnote.copyWith(color: pal.secondaryLabel),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '已有文件将${m.settings.overwrite ? '覆盖' : '跳过'}',
                          style: t.footnote.copyWith(color: pal.secondaryLabel),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    MacActionButton(
                      label: '取消',
                      onPressed: () => Navigator.pop(d),
                    ),
                    const SizedBox(width: 10),
                    MacActionButton(
                      primary: true,
                      label: '下载 ${chosen.length} 个文件',
                      onPressed: submit,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result != null) await m.enqueue(version, result);
  } catch (e) {
    m.tell(readable(e), failed: true);
  }
}

class MacDetailView extends StatelessWidget {
  const MacDetailView(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    if (m.catalog == null) {
      if (m.busy) {
        return Padding(
          padding: const EdgeInsets.only(top: AppleSpacing.macContentInset),
          child: AppleEmptyView(
            icon: AppleIcons.cloudDownload,
            title: '正在读取资源',
            caption: '正在加载卡池、奖励和装扮组件',
            desktop: true,
            control: Column(
              children: [
                const cu.CupertinoActivityIndicator(radius: 12),
                const SizedBox(height: 14),
                MacActionButton(
                  emptyState: true,
                  label: '取消',
                  onPressed: m.back,
                ),
              ],
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: AppleSpacing.macContentInset),
        child: AppleEmptyView(
          icon: AppleIcons.cloudOff,
          title: '未能打开资源',
          caption: m.error.isEmpty ? '查询已取消' : m.error,
          desktop: true,
          control: MacActionButton(
            emptyState: true,
            symbol: 'arrow.clockwise',
            label: '重试',
            onPressed: m.reload,
          ),
        ),
      );
    }

    final warnings = m.catalog!.warnings;
    if (m.rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: AppleSpacing.macContentInset),
        child: AppleEmptyView(
          icon: AppleIcons.archive,
          title: '没有可用的资源',
          caption: warnings.isEmpty ? '此项目暂未提供可下载的文件。' : warnings.join(' · '),
          desktop: true,
          control: MacActionButton(
            emptyState: true,
            symbol: 'arrow.clockwise',
            label: '重新获取',
            onPressed: m.reload,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= 620;
        final pal = ApplePalette.of(context, desktop: true);
        final t = AppleTypography.of(context, desktop: true);
        final all = m.selected.length == m.selectable;
        final fold = m.folded.isEmpty;
        final visible = m.visible;

        final tree = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 6),
                mac.MacosCheckbox(
                  value: m.selected.isEmpty
                      ? false
                      : all
                      ? true
                      : null,
                  semanticLabel: '全选',
                  onChanged: (_) => m.selectAll(!all),
                ),
                const SizedBox(width: 7),
                GestureDetector(
                  onTap: () => m.selectAll(!all),
                  child: Text('全选', style: t.body),
                ),
                const Spacer(),
                MacActionButton(
                  label: fold ? '全部折叠' : '全部展开',
                  onPressed: m.foldAll,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (m.busy) ...[
              const AppleProgressBar(value: null),
              const SizedBox(height: 8),
            ],
            if (m.error.isNotEmpty) ...[
              AppleNotice(m.error, error: true, desktop: true, retry: m.reload),
              const SizedBox(height: 8),
            ],
            if (warnings.isNotEmpty) ...[
              AppleNotice(
                warnings.join(' · '),
                error: true,
                desktop: true,
                retry: m.reload,
              ),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: ListView.builder(
                key: PageStorageKey(m.target?.id),
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: visible.length,
                itemBuilder: (c, idx) =>
                    _MacResourceRow(m: m, index: visible[idx], split: split),
              ),
            ),
          ],
        );

        return Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        12,
                        AppleSpacing.macContentInset,
                        12,
                        0,
                      ),
                      child: tree,
                    ),
                  ),
                  if (split) ...[
                    ColoredBox(
                      color: pal.separator,
                      child: const SizedBox(width: 1),
                    ),
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          16,
                          AppleSpacing.macContentInset,
                          16,
                          0,
                        ),
                        child: _MacInspector(m: m, index: m.current),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: pal.canvas,
                border: Border(
                  top: BorderSide(color: pal.separator, width: 0.5),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已选 ${m.selected.length} / ${m.selectable} 项',
                        style: t.subheadline,
                      ),
                    ),
                    MacActionButton(
                      primary: true,
                      label: '下载所选',
                      onPressed: m.selected.isEmpty || m.busy
                          ? null
                          : () => confirmMacDownload(context, m),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MacResourceRow extends StatelessWidget {
  const _MacResourceRow({
    required this.m,
    required this.index,
    required this.split,
  });

  final AppModel m;
  final int index;
  final bool split;

  @override
  Widget build(BuildContext context) {
    final row = m.rows[index];
    final group = m.group(index);
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final thumb = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;

    void inspect() {
      m.selectRow(index);
      if (!split) {
        showAppleSheet<void>(
          context,
          macMaxWidth: 460,
          macMaxHeight: 580,
          builder: (d) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.title.copyWith(fontSize: 14),
                      ),
                    ),
                    LiquidGlassIconButton(
                      icon: AppleIcons.close,
                      tooltip: '关闭',
                      size: 26,
                      iconSize: 13,
                      desktop: true,
                      onPressed: () => Navigator.pop(d),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _MacInspector(m: m, index: index, hideTitle: true),
                ),
              ),
            ],
          ),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: AppleHoverRow(
        desktop: true,
        selected: split && m.current == index,
        borderRadius: BorderRadius.circular(AppleRadii.macRow),
        onTap: group ? () => m.fold(index) : inspect,
        padding: EdgeInsets.fromLTRB(
          math.min(6.0 + row.depth * 14.0, 56),
          6,
          10,
          6,
        ),
        child: Row(
          children: [
            if (group) ...[
              Icon(
                m.folded.contains(index)
                    ? AppleIcons.chevronRight
                    : AppleIcons.chevronDown,
                size: 13,
                color: pal.secondaryLabel,
              ),
              const SizedBox(width: 4),
            ],
            mac.MacosCheckbox(
              value: m.checked(index),
              onChanged: (_) => m.check(index),
            ),
            const SizedBox(width: 8),
            if (!group) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppleRadii.macThumb),
                child: SizedBox.square(
                  dimension: 34,
                  child: Cover(
                    thumb?.thumbnail ?? '',
                    icon: row.assets.any((a) => a.kind == 1)
                        ? AppleIcons.video
                        : AppleIcons.image,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      fontWeight: group ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (!group)
                    Text(
                      row.assets
                          .map((a) => a.format.split(' · ').first)
                          .toSet()
                          .join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.footnote,
                    ),
                ],
              ),
            ),
            if (group) Text('${m.children(index).length} 项', style: t.footnote),
            if (group && row.assets.isNotEmpty) ...[
              const SizedBox(width: 4),
              LiquidGlassIconButton(
                icon: AppleIcons.info,
                tooltip: '查看资源',
                size: 26,
                iconSize: 14,
                color: pal.secondaryLabel,
                desktop: true,
                onPressed: inspect,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MacInspector extends StatelessWidget {
  const _MacInspector({
    required this.m,
    required this.index,
    this.hideTitle = false,
  });

  final AppModel m;
  final int index;
  final bool hideTitle;

  @override
  Widget build(BuildContext context) {
    final row = m.rows[index];
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final image = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    final version = m.catalog!.version;

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        if (!hideTitle) ...[
          Text(row.name, style: t.title.copyWith(fontSize: 17)),
          const SizedBox(height: 2),
        ],
        if (row.width > 0)
          Text('${row.width} × ${row.height}', style: t.subheadline),
        if (image != null) ...[
          const SizedBox(height: 14),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(
                  MediaQuery.sizeOf(context).height * 0.32,
                  290,
                ),
              ),
              child: AspectRatio(
                aspectRatio: row.width > 0 && row.height > 0
                    ? row.width / row.height
                    : 1,
                child: Semantics(
                  button: true,
                  label: '预览${image.label}',
                  child: GestureDetector(
                    onTap: () => showPreview(context, version, image),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppleRadii.macCard),
                        border: Border.all(color: pal.separator, width: 0.6),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppleRadii.macCard),
                        child: Cover(image.thumbnail, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (row.assets.isNotEmpty)
          AppleGroupedCard(
            desktop: true,
            radius: AppleRadii.macCard,
            dividerIndent: 44,
            children: [
              for (final a in row.assets)
                AppleHoverRow(
                  desktop: true,
                  onTap: () => showPreview(context, version, a),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          a.kind == 1 || a.kind == 4
                              ? AppleIcons.playCircle
                              : a.kind == 2
                              ? AppleIcons.animation
                              : AppleIcons.image,
                          size: 17,
                          color: pal.accent,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.label, style: t.headline),
                            const SizedBox(height: 2),
                            Text(a.format, style: t.footnote),
                            const SizedBox(height: 3),
                            Text(
                              a.relative,
                              style: t.caption.copyWith(
                                color: pal.tertiaryLabel,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Icon(
                          AppleIcons.expand,
                          size: 13,
                          color: pal.tertiaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Downloads
// ---------------------------------------------------------------------------

class MacDownloadsView extends ConsumerStatefulWidget {
  const MacDownloadsView({super.key});

  @override
  ConsumerState<MacDownloadsView> createState() => _MacDownloadsViewState();
}

class _MacDownloadsViewState extends ConsumerState<MacDownloadsView> {
  static const _filters = ['全部', '进行中', '已完成', '失败'];
  late final _tabs = mac.MacosTabController(length: _filters.length)
    ..addListener(() => setState(() {}));
  int get _filter => _tabs.index;
  final Set<String> _expanded = {};

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    final stream = ref.watch(tasksProvider);
    final m = ref.read(appProvider);

    if (stream.hasError) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          18,
          AppleSpacing.macContentInset,
          18,
          18,
        ),
        child: AppleNotice(
          readable(stream.error!),
          error: true,
          desktop: true,
          retry: () => ref.invalidate(tasksProvider),
        ),
      );
    }

    final all = stream.value;
    if (all == null) {
      return const Center(child: cu.CupertinoActivityIndicator(radius: 12));
    }
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: AppleSpacing.macContentInset),
        child: AppleEmptyView(
          icon: AppleIcons.downloads,
          title: '还没有下载任务',
          caption: '在资源详情中勾选需要的文件，即可批量下载。',
          desktop: true,
          control: MacActionButton(
            emptyState: true,
            symbol: 'magnifyingglass',
            label: '浏览资源',
            onPressed: () => m.navigate(0),
          ),
        ),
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
    final list = groups[_filter];
    final taskGroups = groupTasks(list);
    final active = groups[1]
        .where((v) => activeStates.contains(v.state))
        .toList();
    final paused = groups[1].length > active.length;
    final speed = active.fold<int>(0, (n, item) => n + item.speed);
    final hasBatchActions =
        active.isNotEmpty ||
        paused ||
        groups[3].isNotEmpty ||
        all.length > groups[1].length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        18,
        AppleSpacing.macContentInset,
        18,
        14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              DefaultTextStyle(
                style: t.body,
                child: mac.MacosSegmentedControl(
                  controller: _tabs,
                  tabs: [
                    for (final label in _filters) mac.MacosTab(label: label),
                  ],
                ),
              ),
              if (hasBatchActions)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (active.isNotEmpty)
                        LiquidGlassIconButton(
                          icon: AppleIcons.pause,
                          tooltip: '全部暂停',
                          size: 28,
                          iconSize: 14,
                          desktop: true,
                          onPressed: () => m.control('pause'),
                        ),
                      if (paused)
                        LiquidGlassIconButton(
                          icon: AppleIcons.play,
                          tooltip: '全部继续',
                          size: 28,
                          iconSize: 14,
                          desktop: true,
                          onPressed: () => m.control('resume'),
                        ),
                      if (groups[3].isNotEmpty)
                        LiquidGlassIconButton(
                          icon: AppleIcons.retry,
                          tooltip: '重试全部失败项',
                          size: 28,
                          iconSize: 14,
                          desktop: true,
                          onPressed: () => m.control('retry'),
                        ),
                      if (all.length > groups[1].length)
                        LiquidGlassIconButton(
                          icon: AppleIcons.delete,
                          tooltip: '清除历史',
                          size: 28,
                          iconSize: 14,
                          color: pal.destructive,
                          desktop: true,
                          onPressed: () async {
                            if (await showAppleConfirmDialog(
                              context,
                              title: '清除历史记录？',
                              message: '保留已下载的文件和仍在队列中的任务。',
                              confirm: '清除',
                              destructive: true,
                            )) {
                              await m.control('clear');
                            }
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
            child: Text(
              active.isEmpty
                  ? '${all.length} 条记录'
                  : '${active.length} 项进行中  ·  ${bytes(speed)}/s',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.subheadline.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: taskGroups.isEmpty
                ? const AppleEmptyView(
                    icon: AppleIcons.empty,
                    title: '暂无记录',
                    caption: '此分类下还没有任务。',
                    desktop: true,
                  )
                : ListView.separated(
                    key: PageStorageKey(_filter),
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: taskGroups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final g = taskGroups[i];
                      final isOpen = _expanded.contains(g.key);
                      return _MacTaskGroupCard(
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
      ),
    );
  }
}

class _MacTaskGroupCard extends StatelessWidget {
  const _MacTaskGroupCard({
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

  @override
  Widget build(BuildContext context) {
    final g = group;
    final pal = ApplePalette.of(context, desktop: true);
    final ty = AppleTypography.of(context, desktop: true);
    const tabular = [FontFeature.tabularFigures()];
    final tone = g.isFailed
        ? pal.destructive
        : g.isPaused
        ? pal.warning
        : g.isDone
        ? pal.accent
        : g.isActive
        ? pal.accent
        : pal.secondaryLabel;
    final controlState = g.canPause
        ? AppleDownloadState.active
        : g.canResume
        ? AppleDownloadState.paused
        : g.canRetry
        ? AppleDownloadState.failed
        : g.isActive
        ? AppleDownloadState.exporting
        : AppleDownloadState.done;
    final progressState = g.isFailed
        ? AppleProgressState.error
        : g.isPaused
        ? AppleProgressState.paused
        : AppleProgressState.active;
    final fraction = g.fraction;
    final showBar =
        g.isActive || g.isPaused || (g.isFailed && (fraction ?? 0) > 0);

    return AppleGroupedCard(
      desktop: true,
      radius: AppleRadii.macCard,
      dividerIndent: 0,
      children: [
        AppleHoverRow(
          desktop: true,
          onTap: onToggle,
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AnimatedRotation(
                    turns: expanded ? 0.25 : 0.0,
                    duration: AppleMotion.duration(context, AppleMotion.quick),
                    curve: AppleMotion.curve,
                    child: Icon(
                      AppleIcons.chevronRight,
                      size: 13,
                      color: pal.secondaryLabel,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(AppleIcons.folder, size: 15, color: tone),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          g.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ty.headline,
                        ),
                        const SizedBox(height: 1),
                        DownloadGroupSummary(
                          group: g,
                          style: ty.footnote.copyWith(fontFeatures: tabular),
                          status: g.failedCount > 0
                              ? GestureDetector(
                                  onTap: () => showAppleInfoDialog(
                                    context,
                                    title: '下载失败 (${g.failedCount})',
                                    body: g.failedSummary,
                                    actionLabel: '重试',
                                    onAction: () => controlGroup(
                                      model,
                                      'retry',
                                      g.failedTasks,
                                    ),
                                  ),
                                  child: Text(
                                    '下载失败',
                                    style: ty.caption.copyWith(
                                      color: pal.destructive,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              : Text(
                                  g.statusLabel,
                                  style: ty.caption.copyWith(color: tone),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (g.canPause ||
                      g.canResume ||
                      g.canRetry ||
                      g.canOpenFolder ||
                      g.isActive)
                    AppleDownloadControl(
                      state: controlState,
                      fraction: fraction,
                      size: 32,
                      desktop: true,
                      doneIcon: AppleIcons.folderOpen,
                      tooltip: g.canPause
                          ? '暂停'
                          : g.canResume
                          ? '继续'
                          : g.canRetry
                          ? '重试'
                          : g.canOpenFolder
                          ? '打开所在目录'
                          : '正在处理',
                      onPressed: g.canPause
                          ? () => controlGroup(model, 'pause', g.pausableTasks)
                          : g.canResume
                          ? () => controlGroup(model, 'resume', g.pausedTasks)
                          : g.canRetry
                          ? () => controlGroup(model, 'retry', g.failedTasks)
                          : g.canOpenFolder
                          ? () => openGroupFolder(
                              context,
                              model,
                              g.key,
                              g.doneTasks,
                            )
                          : null,
                    ),
                  AnimatedSwitcher(
                    duration: AppleMotion.duration(context, AppleMotion.quick),
                    child: Row(
                      key: ValueKey((g.canCancel, g.canClear, g.canOpenFolder)),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (g.canCancel) ...[
                          const SizedBox(width: 2),
                          LiquidGlassIconButton(
                            icon: AppleIcons.close,
                            tooltip: '取消任务',
                            size: 28,
                            iconSize: 13,
                            desktop: true,
                            onPressed: () async {
                              final targets = [
                                ...g.pausableTasks,
                                ...g.pausedTasks,
                              ];
                              if (await showAppleConfirmDialog(
                                context,
                                title: '取消下载？',
                                message:
                                    '将清理“${g.key}”中 ${targets.length} 项未完成的分片。已下载的文件会保留。',
                                confirm: '取消下载',
                                destructive: true,
                              )) {
                                await controlGroup(model, 'cancel', targets);
                              }
                            },
                          ),
                        ],
                        if (g.canClear) ...[
                          const SizedBox(width: 2),
                          LiquidGlassIconButton(
                            icon: AppleIcons.delete,
                            tooltip: '移除记录',
                            size: 28,
                            iconSize: 13,
                            color: pal.tertiaryLabel,
                            desktop: true,
                            onPressed: () async {
                              if (await showAppleConfirmDialog(
                                context,
                                title: '移除下载记录？',
                                message:
                                    '移除“${g.key}”的 ${g.clearableTasks.length} 条记录。已下载的文件会保留。',
                                confirm: '移除',
                                destructive: true,
                              )) {
                                await controlGroup(
                                  model,
                                  'clear',
                                  g.clearableTasks,
                                );
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: AppleMotion.duration(context, AppleMotion.standard),
                curve: AppleMotion.curve,
                alignment: Alignment.topCenter,
                child: showBar
                    ? Padding(
                        padding: const EdgeInsets.only(left: 56, top: 6),
                        child: AppleProgressBar(
                          value: fraction,
                          state: progressState,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: AppleMotion.duration(context, AppleMotion.standard),
          curve: AppleMotion.curve,
          alignment: Alignment.topCenter,
          child: expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final t in g.tasks) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 40),
                        child: ColoredBox(
                          color: pal.separator,
                          child: const SizedBox(
                            height: 0.6,
                            width: double.infinity,
                          ),
                        ),
                      ),
                      _MacChildTaskRow(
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
    );
  }
}

class _MacChildTaskRow extends StatelessWidget {
  const _MacChildTaskRow({
    super.key,
    required this.task,
    required this.subpath,
    required this.model,
  });

  final TaskView task;
  final String subpath;
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final pal = ApplePalette.of(context, desktop: true);
    final ty = AppleTypography.of(context, desktop: true);
    final busy = activeStates.contains(t.state);
    final done = finished.contains(t.state);
    final failed = t.state == 'failed';
    final paused = t.state == 'paused';

    final ext = p.extension(t.relative).toLowerCase();
    final tone = failed
        ? pal.destructive
        : paused
        ? pal.warning
        : done
        ? pal.accent
        : pal.secondaryLabel;
    final icon = videoTypes.contains(ext)
        ? AppleIcons.video
        : previewTypes.contains(ext)
        ? AppleIcons.image
        : AppleIcons.file;
    const tabular = [FontFeature.tabularFigures()];

    return AppleHoverRow(
      desktop: true,
      onTap: done
          ? () => openDownload(context, model, task)
          : failed
          ? () => showAppleInfoDialog(
              context,
              title: '下载失败',
              body: t.error,
              actionLabel: '重试',
              onAction: () => model.control('retry', t.id),
            )
          : null,
      padding: busy || paused
          ? const EdgeInsets.fromLTRB(40, 3, 12, 2)
          : const EdgeInsets.fromLTRB(40, 5, 12, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: pal.secondaryLabel),
              const SizedBox(width: 9),
              Expanded(
                child: DownloadFileInfo(
                  name: p.basename(t.relative),
                  path: subpath,
                  task: t,
                  nameStyle: ty.body,
                  pathStyle: ty.caption.copyWith(color: pal.tertiaryLabel),
                  statusStyle: ty.caption.copyWith(
                    color: tone,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ],
          ),
          if (busy || paused) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: AppleProgressBar(
                value: t.total > 0 || t.frames > 0 || paused
                    ? t.fraction
                    : null,
                state: paused
                    ? AppleProgressState.paused
                    : AppleProgressState.active,
                height: 3,
              ),
            ),
          ],
          if (failed && t.error.isNotEmpty) ...[
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Text(
                t.error,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ty.caption.copyWith(color: pal.destructive),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Settings (macOS System Settings Grouped Form)
// ---------------------------------------------------------------------------

class MacSettingsView extends ConsumerWidget {
  const MacSettingsView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(settingsControllerProvider);
    final settings = controller.value;
    final pal = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    const themes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};

    Widget section(String header, List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 7),
            child: Text(
              header,
              style: t.caption.copyWith(
                fontSize: 12,
                color: pal.secondaryLabel,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          AppleGroupedCard(
            desktop: true,
            radius: AppleRadii.macCard,
            dividerIndent: 16,
            children: rows,
          ),
        ],
      ),
    );

    Widget row(String title, Widget control, {String? note}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.body),
                if (note != null) ...[
                  const SizedBox(height: 2),
                  Text(note, style: t.footnote),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          control,
        ],
      ),
    );

    Widget stepper(
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> onChanged,
    ) => Container(
      decoration: BoxDecoration(
        color: pal.fillSecondary,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: pal.separator, width: 0.5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiquidGlassIconButton(
            icon: AppleIcons.minus,
            tooltip: '减少$label',
            size: 24,
            iconSize: 12,
            desktop: true,
            onPressed: value <= min ? null : () => onChanged(value - 1),
          ),
          SizedBox(
            width: 30,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: t.headline,
            ),
          ),
          LiquidGlassIconButton(
            icon: AppleIcons.plus,
            tooltip: '增加$label',
            size: 24,
            iconSize: 12,
            desktop: true,
            onPressed: value >= max ? null : () => onChanged(value + 1),
          ),
        ],
      ),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            18,
            AppleSpacing.macContentInset,
            18,
            28,
          ),
          children: [
            section('外观', [
              row(
                '应用主题',
                mac.MacosPopupButton<String>(
                  value: settings.theme,
                  style: t.body,
                  items: [
                    for (final theme in themes.entries)
                      mac.MacosPopupMenuItem(
                        value: theme.key,
                        child: Text(theme.value),
                      ),
                  ],
                  onChanged: (theme) {
                    if (theme != null) controller.setTheme(theme);
                  },
                ),
              ),
            ]),
            section('下载', [
              row(
                '保存位置',
                Wrap(
                  spacing: 8,
                  children: [
                    MacActionButton(
                      label: '选择目录',
                      onPressed: controller.chooseDirectory,
                    ),
                    if (settings.tree.isNotEmpty)
                      MacActionButton(
                        label: '恢复默认',
                        onPressed: controller.clearTree,
                      ),
                  ],
                ),
                note: publicDir(settings),
              ),
              row(
                '覆盖已有文件',
                mac.MacosSwitch(
                  value: settings.overwrite,
                  onChanged: controller.setOverwrite,
                ),
                note: settings.overwrite ? '下载成功后替换目标文件' : '保留并跳过同名文件',
              ),
              row(
                '并发文件数',
                stepper(
                  '并发文件数',
                  settings.concurrent,
                  1,
                  32,
                  controller.setConcurrent,
                ),
              ),
              row(
                '单文件连接数',
                stepper(
                  '连接数',
                  settings.connections,
                  1,
                  16,
                  controller.setConnections,
                ),
              ),
              row(
                '失败重试次数',
                stepper('重试次数', settings.retries, 0, 10, controller.setRetries),
              ),
            ]),
            section('存储', [
              row(
                '预览缓存',
                MacActionButton(
                  label: '清理缓存',
                  onPressed: () async {
                    if (await showAppleConfirmDialog(
                      context,
                      title: '清理预览缓存？',
                      message: '只移除预览缓存，下载文件和断点会保留。',
                      confirm: '清理',
                      destructive: true,
                    )) {
                      PaintingBinding.instance.imageCache.clear();
                      await controller.refreshCacheSize(clear: true);
                    }
                  },
                ),
                note: controller.cacheSize,
              ),
            ]),
            Text(
              'Collection Down  ·  0.1.0',
              textAlign: TextAlign.center,
              style: t.footnote.copyWith(color: pal.tertiaryLabel),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview
// ---------------------------------------------------------------------------

class MacPreviewWindow extends StatelessWidget {
  const MacPreviewWindow({
    super.key,
    required this.name,
    required this.transform,
    required this.playing,
    required this.zoomable,
    required this.toggle,
    required this.child,
  });

  final String name;
  final TransformationController transform;
  final bool playing;
  final bool zoomable;
  final VoidCallback? toggle;
  final Widget child;

  void _zoom(double factor) {
    final current = transform.value.entry(0, 0).abs();
    final target = (current * factor).clamp(0.5, 10.0) / current;
    transform.value = transform.value.clone()
      ..scaleByDouble(target, target, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
        if (zoomable)
          const SingleActivator(LogicalKeyboardKey.equal, meta: true): () =>
              _zoom(1.25),
        if (zoomable)
          const SingleActivator(LogicalKeyboardKey.minus, meta: true): () =>
              _zoom(0.8),
        if (zoomable)
          const SingleActivator(LogicalKeyboardKey.digit0, meta: true): () =>
              transform.value = Matrix4.identity(),
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: const Color(0xFF0A0A0C),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              Positioned(
                top: 14,
                left: 16,
                right: 16,
                child: Row(
                  children: [
                    LiquidGlassIconButton(
                      icon: AppleIcons.close,
                      tooltip: '关闭预览',
                      size: 34,
                      iconSize: 15,
                      variant: GlassVariant.clear,
                      standalone: true,
                      desktop: true,
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: LiquidGlassCapsule(
                          variant: GlassVariant.clear,
                          desktop: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamilyFallback: appleFontFallback,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFF5F5F7),
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (toggle != null || zoomable) ...[
                      const SizedBox(width: 10),
                      LiquidGlassCapsule(
                        variant: GlassVariant.clear,
                        desktop: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (toggle != null)
                              LiquidGlassIconButton(
                                icon: playing
                                    ? AppleIcons.pause
                                    : AppleIcons.play,
                                tooltip: playing ? '暂停' : '播放',
                                size: 28,
                                iconSize: 14,
                                variant: GlassVariant.clear,
                                desktop: true,
                                onPressed: toggle,
                              ),
                            if (zoomable) ...[
                              LiquidGlassIconButton(
                                icon: AppleIcons.zoomOut,
                                tooltip: '缩小',
                                size: 28,
                                iconSize: 14,
                                variant: GlassVariant.clear,
                                desktop: true,
                                onPressed: () => _zoom(0.8),
                              ),
                              GestureDetector(
                                onTap: () =>
                                    transform.value = Matrix4.identity(),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    '100%',
                                    style: TextStyle(
                                      fontFamilyFallback: appleFontFallback,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFFF5F5F7),
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ),
                              LiquidGlassIconButton(
                                icon: AppleIcons.zoomIn,
                                tooltip: '放大',
                                size: 28,
                                iconSize: 14,
                                variant: GlassVariant.clear,
                                desktop: true,
                                onPressed: () => _zoom(1.25),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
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
