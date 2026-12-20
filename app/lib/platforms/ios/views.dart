import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'shell.dart' show IosChromeMetrics;

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

class IosSearchView extends StatelessWidget {
  const IosSearchView(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final metrics = IosChromeMetrics.of(context);
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, metrics.topInset + 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchControls(m),
          const SizedBox(height: 10),
          if (m.busy) ...[
            const AppleProgressBar(value: null),
            const SizedBox(height: 8),
          ],
          if (m.error.isNotEmpty) ...[
            AppleNotice(
              m.error,
              error: true,
              desktop: false,
              retry: () => m.run(refresh: true),
            ),
            const SizedBox(height: 8),
          ],
          if (m.searched) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(
                m.csv
                    ? '已显示 ${m.hits.length} / ${m.total} 项  ·  ${m.source}'
                    : '“${m.submitted}”  ·  已加载 ${m.hits.length} 项',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.footnote.copyWith(color: pal.secondaryLabel),
              ),
            ),
            Expanded(
              child: m.hits.isEmpty
                  ? Padding(
                      padding: EdgeInsets.only(bottom: metrics.bottomInset),
                      child: const AppleEmptyView(
                        icon: AppleIcons.searchOff,
                        title: '没有找到相关资源',
                        caption: '换个关键词，或尝试 CSV 查询',
                        desktop: false,
                      ),
                    )
                  : _buildResults(context, metrics.bottomInset, pal, t),
            ),
          ] else if (m.busy)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: metrics.bottomInset),
                child: const Center(
                  child: cu.CupertinoActivityIndicator(radius: 13),
                ),
              ),
            )
          else
            Expanded(
              child: _IosSearchSuggestions(
                m: m,
                bottomInset: metrics.bottomInset,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResults(
    BuildContext context,
    double bottomInset,
    ApplePalette pal,
    AppleTypography t,
  ) {
    if (m.csv) {
      return SearchFeed(
        m,
        bottomPadding: bottomInset,
        slivers: [
          SliverToBoxAdapter(
            child: cu.CupertinoListSection.insetGrouped(
              margin: EdgeInsets.zero,
              children: [
                for (final h in m.hits)
                  cu.CupertinoListTile(
                    title: Text(
                      h.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.subheadline.copyWith(fontSize: 16),
                    ),
                    additionalInfo: Text('#${h.id}', style: t.footnote),
                    trailing: const cu.CupertinoListTileChevron(),
                    onTap: () => m.open(h),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return SearchFeed(
      m,
      bottomPadding: bottomInset,
      slivers: [
        SearchWaterfall(
          m,
          tile: (c, h, correction) => _IosResultCard(
            hit: h,
            correction: correction,
            onTap: () => m.open(h),
          ),
        ),
      ],
    );
  }
}

class _IosSearchSuggestions extends StatelessWidget {
  const _IosSearchSuggestions({required this.m, required this.bottomInset});
  final AppModel m;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final options = m.recent.isNotEmpty
        ? m.recent
        : const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')];
    final title = m.recent.isEmpty ? '搜索示例' : '最近搜索';
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);

    return ListView(
      padding: EdgeInsets.only(top: 4, bottom: bottomInset),
      children: [
        cu.CupertinoListSection.insetGrouped(
          margin: EdgeInsets.zero,
          header: Text(
            title,
            style: t.footnote.copyWith(fontWeight: FontWeight.w500),
          ),
          children: [
            for (final item in options)
              cu.CupertinoListTile(
                leading: Icon(
                  m.recent.isEmpty ? AppleIcons.search : AppleIcons.clock,
                  size: 19,
                  color: pal.secondaryLabel,
                ),
                title: Text(item.$2, style: t.body.copyWith(fontSize: 16)),
                additionalInfo: Text(modes[item.$1], style: t.footnote),
                trailing: const cu.CupertinoListTileChevron(),
                onTap: () => m.changeMode(item.$1, text: item.$2, submit: true),
              ),
          ],
        ),
      ],
    );
  }
}

class _IosResultCard extends StatefulWidget {
  const _IosResultCard({
    required this.hit,
    required this.correction,
    required this.onTap,
  });

  final SearchHit hit;
  final double correction;
  final VoidCallback onTap;

  @override
  State<_IosResultCard> createState() => _IosResultCardState();
}

class _IosResultCardState extends State<_IosResultCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final radius = BorderRadius.circular(AppleRadii.iosCard);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 110),
        scale: _pressed ? 0.975 : 1.0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: radius,
            border: Border.all(
              color: pal.separator,
              width: pal.highContrast ? 1.0 : 0.4,
            ),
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
                    style: t.headline.copyWith(fontSize: 15),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Text(
                    '${widget.hit.suit ? '装扮' : '收藏集'}  ·  #${widget.hit.id}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.caption,
                  ),
                ),
              ],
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

Future<void> confirmIosDownload(BuildContext context, AppModel m) async {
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
      builder: (d) => StatefulBuilder(
        builder: (d, change) {
          final pal = ApplePalette.of(d, desktop: false);
          final t = AppleTypography.of(d, desktop: false);
          final chosen = files
              .where((v) => enabled.contains(v.kind))
              .map((v) => v.index)
              .toList();
          final submit = chosen.isEmpty ? null : () => Navigator.pop(d, chosen);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 14, left: 4),
                  child: Text('确认下载', style: t.title),
                ),
                cu.CupertinoListSection.insetGrouped(
                  margin: EdgeInsets.zero,
                  children: [
                    for (int i = 0; i < types.length; i++)
                      if (counts[i] > 0)
                        cu.CupertinoListTile(
                          leading: cu.CupertinoCheckbox(
                            value: enabled.contains(i),
                            onChanged: (_) => change(() {
                              if (!enabled.remove(i)) enabled.add(i);
                            }),
                          ),
                          title: Text(
                            types[i],
                            style: t.body.copyWith(fontSize: 16),
                          ),
                          additionalInfo: Text(
                            '${counts[i]}',
                            style: t.footnote,
                          ),
                          onTap: () => change(() {
                            if (!enabled.remove(i)) enabled.add(i);
                          }),
                        ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '保存到  ${plan.directory}',
                        style: t.footnote.copyWith(color: pal.secondaryLabel),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '已有文件将${m.settings.overwrite ? '覆盖' : '跳过'}',
                        style: t.footnote.copyWith(color: pal.secondaryLabel),
                      ),
                    ],
                  ),
                ),
                cu.CupertinoButton.filled(
                  borderRadius: BorderRadius.circular(AppleRadii.capsule),
                  onPressed: submit,
                  child: Text('下载 ${chosen.length} 个文件'),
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

class IosDetailView extends StatelessWidget {
  const IosDetailView(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final metrics = IosChromeMetrics.of(context);
    if (m.catalog == null) {
      if (m.busy) {
        return Padding(
          padding: EdgeInsets.only(
            top: metrics.topInset,
            bottom: metrics.bottomInset,
          ),
          child: AppleEmptyView(
            icon: AppleIcons.cloudDownload,
            title: '正在读取资源',
            caption: '正在加载卡池、奖励和装扮组件',
            desktop: false,
            control: Column(
              children: [
                const cu.CupertinoActivityIndicator(radius: 13),
                const SizedBox(height: 16),
                cu.CupertinoButton(onPressed: m.back, child: const Text('取消')),
              ],
            ),
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.only(
          top: metrics.topInset,
          bottom: metrics.bottomInset,
        ),
        child: AppleEmptyView(
          icon: AppleIcons.cloudOff,
          title: '未能打开资源',
          caption: m.error.isEmpty ? '查询已取消' : m.error,
          desktop: false,
          control: cu.CupertinoButton.filled(
            borderRadius: BorderRadius.circular(AppleRadii.capsule),
            onPressed: m.reload,
            child: const Text('重试'),
          ),
        ),
      );
    }

    final warnings = m.catalog!.warnings;
    if (m.rows.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(
          top: metrics.topInset,
          bottom: metrics.bottomInset,
        ),
        child: AppleEmptyView(
          icon: AppleIcons.archive,
          title: '没有可用的资源',
          caption: warnings.isEmpty ? '此项目暂未提供可下载的文件。' : warnings.join(' · '),
          desktop: false,
          control: cu.CupertinoButton(
            onPressed: m.reload,
            child: const Text('重新获取'),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= 620;
        final pal = ApplePalette.of(context, desktop: false);
        final t = AppleTypography.of(context, desktop: false);
        final all = m.selected.length == m.selectable;
        final fold = m.folded.isEmpty;
        final visible = m.visible;
        final barBottom = metrics.panes == 1
            ? metrics.bottomInset - 14
            : metrics.bottomInset;

        final list = CustomScrollView(
          key: PageStorageKey(m.target?.id),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, metrics.topInset + 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        LiquidGlassCapsuleButton(
                          label: all ? '清空' : '全选',
                          height: 30,
                          standalone: true,
                          desktop: false,
                          onPressed: () => m.selectAll(!all),
                        ),
                        const Spacer(),
                        LiquidGlassCapsuleButton(
                          label: fold ? '全部折叠' : '全部展开',
                          height: 30,
                          standalone: true,
                          desktop: false,
                          onPressed: m.foldAll,
                        ),
                      ],
                    ),
                    if (m.busy) ...[
                      const SizedBox(height: 8),
                      const AppleProgressBar(value: null),
                    ],
                    if (m.error.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      AppleNotice(
                        m.error,
                        error: true,
                        desktop: false,
                        retry: m.reload,
                      ),
                    ],
                    if (warnings.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      AppleNotice(
                        warnings.join(' · '),
                        error: true,
                        desktop: false,
                        retry: m.reload,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            cu.CupertinoSliverRefreshControl(onRefresh: m.reload),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, barBottom + 64),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (c, idx) =>
                    _IosResourceRow(m: m, index: visible[idx], split: split),
              ),
            ),
          ],
        );

        return Stack(
          children: [
            Positioned.fill(
              child: split
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 6, child: list),
                        ColoredBox(
                          color: pal.separator,
                          child: const SizedBox(width: 0.5),
                        ),
                        Expanded(
                          flex: 5,
                          child: _IosInspector(
                            m: m,
                            index: m.current,
                            topPadding: metrics.topInset + 8,
                            bottomPadding: barBottom + 64,
                          ),
                        ),
                      ],
                    )
                  : list,
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: barBottom,
              child: Align(
                alignment: Alignment.center,
                child: LiquidGlassCapsule(
                  desktop: false,
                  padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          '已选 ${m.selected.length} / ${m.selectable} 项',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.footnote.copyWith(
                            color: pal.label,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      LiquidGlassCapsuleButton(
                        label: '下载所选',
                        icon: AppleIcons.download,
                        height: 32,
                        horizontalPadding: 14,
                        fontSize: 13.5,
                        tinted: true,
                        desktop: false,
                        onPressed: m.selected.isEmpty || m.busy
                            ? null
                            : () => confirmIosDownload(context, m),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _IosResourceRow extends StatelessWidget {
  const _IosResourceRow({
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
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final thumb = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;

    void inspect() {
      m.selectRow(index);
      if (!split) {
        showAppleSheet<void>(
          context,
          builder: (d) => SizedBox(
            height: MediaQuery.sizeOf(d).height * 0.78,
            child: _IosInspector(
              m: m,
              index: index,
              topPadding: 10,
              bottomPadding: 24,
            ),
          ),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AppleHoverRow(
        desktop: false,
        selected: split && m.current == index,
        borderRadius: BorderRadius.circular(14),
        onTap: group ? () => m.fold(index) : inspect,
        padding: EdgeInsets.fromLTRB(
          math.min(6.0 + row.depth * 12.0, 48),
          7,
          10,
          7,
        ),
        child: Row(
          children: [
            if (group) ...[
              Icon(
                m.folded.contains(index)
                    ? AppleIcons.chevronRight
                    : AppleIcons.chevronDown,
                size: 15,
                color: pal.secondaryLabel,
              ),
              const SizedBox(width: 2),
            ],
            cu.CupertinoCheckbox(
              tristate: true,
              value: m.checked(index),
              onChanged: (_) => m.check(index),
            ),
            const SizedBox(width: 6),
            if (!group) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppleRadii.iosThumb),
                child: SizedBox.square(
                  dimension: 46,
                  child: Cover(
                    thumb?.thumbnail ?? '',
                    icon: row.assets.any((a) => a.kind == 1)
                        ? AppleIcons.video
                        : AppleIcons.image,
                  ),
                ),
              ),
              const SizedBox(width: 11),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.subheadline.copyWith(
                      fontSize: 15.5,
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
                      style: t.caption,
                    ),
                ],
              ),
            ),
            if (group) Text('${m.children(index).length} 项', style: t.caption),
            if (group && row.assets.isNotEmpty)
              LiquidGlassIconButton(
                icon: AppleIcons.info,
                tooltip: '查看资源',
                size: 30,
                iconSize: 18,
                color: pal.accent,
                desktop: false,
                onPressed: inspect,
              ),
            if (!group && !split)
              Icon(AppleIcons.chevronRight, size: 15, color: pal.tertiaryLabel),
          ],
        ),
      ),
    );
  }
}

class _IosInspector extends StatelessWidget {
  const _IosInspector({
    required this.m,
    required this.index,
    required this.topPadding,
    required this.bottomPadding,
  });

  final AppModel m;
  final int index;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final row = m.rows[index];
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final image = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    final version = m.catalog!.version;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
      children: [
        Text(row.name, style: t.title),
        if (row.width > 0) ...[
          const SizedBox(height: 3),
          Text('${row.width} × ${row.height}', style: t.footnote),
        ],
        if (image != null) ...[
          const SizedBox(height: 14),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(
                  MediaQuery.sizeOf(context).height * 0.34,
                  300,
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
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppleRadii.iosCard),
                      child: Cover(image.thumbnail, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (row.assets.isNotEmpty)
          cu.CupertinoListSection.insetGrouped(
            margin: EdgeInsets.zero,
            children: [
              for (final a in row.assets)
                cu.CupertinoListTile(
                  leading: Icon(
                    a.kind == 1 || a.kind == 4
                        ? AppleIcons.playCircle
                        : a.kind == 2
                        ? AppleIcons.animation
                        : AppleIcons.image,
                    color: pal.accent,
                  ),
                  title: Text(a.label, style: t.body.copyWith(fontSize: 16)),
                  subtitle: Text(
                    '${a.format}\n${a.relative}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.caption,
                  ),
                  trailing: Icon(
                    AppleIcons.expand,
                    size: 16,
                    color: pal.tertiaryLabel,
                  ),
                  onTap: () => showPreview(context, version, a),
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

class IosDownloadsView extends ConsumerStatefulWidget {
  const IosDownloadsView({super.key});

  @override
  ConsumerState<IosDownloadsView> createState() => _IosDownloadsViewState();
}

class _IosDownloadsViewState extends ConsumerState<IosDownloadsView> {
  int _filter = 0;
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final metrics = IosChromeMetrics.of(context);
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final stream = ref.watch(tasksProvider);
    final m = ref.read(appProvider);

    if (stream.hasError) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, metrics.topInset + 8, 16, 16),
        child: AppleNotice(
          readable(stream.error!),
          error: true,
          desktop: false,
          retry: () => ref.invalidate(tasksProvider),
        ),
      );
    }

    final all = stream.value;
    if (all == null) {
      return const Center(child: cu.CupertinoActivityIndicator(radius: 13));
    }
    if (all.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(
          top: metrics.topInset,
          bottom: metrics.bottomInset,
        ),
        child: AppleEmptyView(
          icon: AppleIcons.downloads,
          title: '还没有下载任务',
          caption: '在资源详情中勾选需要的文件，即可批量下载。',
          desktop: false,
          control: cu.CupertinoButton.filled(
            borderRadius: BorderRadius.circular(AppleRadii.capsule),
            onPressed: () => m.navigate(0),
            child: const Text('浏览资源'),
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
    const titles = ['全部', '进行中', '已完成', '失败'];

    final hasBatchActions =
        active.isNotEmpty ||
        paused ||
        groups[3].isNotEmpty ||
        all.length > groups[1].length;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, metrics.topInset + 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScopePicker(titles, _filter, (i) => setState(() => _filter = i)),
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
                  style: t.footnote.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (hasBatchActions)
                LiquidGlassCapsule(
                  desktop: false,
                  shadow: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (active.isNotEmpty)
                        LiquidGlassIconButton(
                          icon: AppleIcons.pause,
                          tooltip: '全部暂停',
                          size: 30,
                          iconSize: 15,
                          desktop: false,
                          onPressed: () => m.control('pause'),
                        ),
                      if (paused)
                        LiquidGlassIconButton(
                          icon: AppleIcons.play,
                          tooltip: '全部继续',
                          size: 30,
                          iconSize: 15,
                          desktop: false,
                          onPressed: () => m.control('resume'),
                        ),
                      if (groups[3].isNotEmpty)
                        LiquidGlassIconButton(
                          icon: AppleIcons.retry,
                          tooltip: '重试全部失败项',
                          size: 30,
                          iconSize: 15,
                          desktop: false,
                          onPressed: () => m.control('retry'),
                        ),
                      if (all.length > groups[1].length)
                        LiquidGlassIconButton(
                          icon: AppleIcons.delete,
                          tooltip: '清除历史',
                          size: 30,
                          iconSize: 15,
                          color: pal.destructive,
                          desktop: false,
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
          const SizedBox(height: 8),
          Expanded(
            child: taskGroups.isEmpty
                ? Padding(
                    padding: EdgeInsets.only(bottom: metrics.bottomInset),
                    child: const AppleEmptyView(
                      icon: AppleIcons.empty,
                      title: '暂无记录',
                      caption: '此分类下还没有任务。',
                      desktop: false,
                    ),
                  )
                : ListView.separated(
                    key: PageStorageKey(_filter),
                    padding: EdgeInsets.only(bottom: metrics.bottomInset),
                    itemCount: taskGroups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final g = taskGroups[i];
                      final isOpen = _expanded.contains(g.key);
                      return _IosTaskGroupCard(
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

class _IosTaskGroupCard extends StatelessWidget {
  const _IosTaskGroupCard({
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
    final pal = ApplePalette.of(context, desktop: false);
    final ty = AppleTypography.of(context, desktop: false);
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
    // Leave room for the group name and actions on narrow phones.
    final showFolder =
        MediaQuery.sizeOf(context).width >=
        320 * MediaQuery.textScalerOf(context).scale(12) / 12;
    final fraction = g.fraction;
    final showBar =
        g.isActive || g.isPaused || (g.isFailed && (fraction ?? 0) > 0);

    return AppleGroupedCard(
      desktop: false,
      radius: 16,
      dividerIndent: 0,
      children: [
        AppleHoverRow(
          desktop: false,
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
                      size: 14,
                      color: pal.secondaryLabel,
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (showFolder) ...[
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(AppleIcons.folder, size: 16, color: tone),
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
                          style: ty.headline.copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 1),
                        DownloadGroupSummary(
                          group: g,
                          style: ty.caption.copyWith(fontFeatures: tabular),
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
                  const SizedBox(width: 6),
                  if (g.canPause ||
                      g.canResume ||
                      g.canRetry ||
                      g.canOpenFolder ||
                      g.isActive)
                    AppleDownloadControl(
                      state: controlState,
                      fraction: fraction,
                      size: 36,
                      desktop: false,
                      doneIcon: Platform.isIOS
                          ? AppleIcons.share
                          : AppleIcons.folderOpen,
                      tooltip: g.canPause
                          ? '暂停'
                          : g.canResume
                          ? '继续'
                          : g.canRetry
                          ? '重试'
                          : g.canOpenFolder
                          ? (Platform.isIOS ? '分享或存储到文件' : '打开所在目录')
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
                    child: (g.canCancel || g.canClear)
                        ? Padding(
                            key: ValueKey((g.canCancel, g.canClear)),
                            padding: const EdgeInsets.only(left: 2),
                            child: LiquidGlassIconButton(
                              icon: g.canCancel
                                  ? AppleIcons.close
                                  : AppleIcons.delete,
                              tooltip: g.canCancel ? '取消任务' : '移除记录',
                              size: 30,
                              iconSize: 14,
                              color: g.canCancel
                                  ? pal.secondaryLabel
                                  : pal.tertiaryLabel,
                              desktop: false,
                              onPressed: () async {
                                if (g.canCancel) {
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
                                    await controlGroup(
                                      model,
                                      'cancel',
                                      targets,
                                    );
                                  }
                                } else if (await showAppleConfirmDialog(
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
                          )
                        : const SizedBox.shrink(key: ValueKey('no-sec')),
                  ),
                ],
              ),
              AnimatedSize(
                duration: AppleMotion.duration(context, AppleMotion.standard),
                curve: AppleMotion.curve,
                alignment: Alignment.topCenter,
                child: showBar
                    ? Padding(
                        padding: EdgeInsets.only(
                          left: showFolder ? 58 : 18,
                          top: 3,
                        ),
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
                        padding: const EdgeInsets.only(left: 28),
                        child: ColoredBox(
                          color: pal.separator,
                          child: const SizedBox(
                            height: 0.6,
                            width: double.infinity,
                          ),
                        ),
                      ),
                      _IosChildTaskRow(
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

class _IosChildTaskRow extends StatelessWidget {
  const _IosChildTaskRow({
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
    final pal = ApplePalette.of(context, desktop: false);
    final ty = AppleTypography.of(context, desktop: false);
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
      desktop: false,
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
          ? const EdgeInsets.fromLTRB(28, 4, 12, 3)
          : const EdgeInsets.fromLTRB(28, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: pal.secondaryLabel),
              const SizedBox(width: 9),
              Expanded(
                child: DownloadFileInfo(
                  name: p.basename(t.relative),
                  path: subpath,
                  task: t,
                  nameStyle: ty.subheadline.copyWith(fontSize: 14.5),
                  pathStyle: ty.caption.copyWith(color: pal.secondaryLabel),
                  statusStyle: ty.caption.copyWith(
                    color: tone,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              if (done || failed) ...[
                const SizedBox(width: 6),
                Icon(
                  AppleIcons.chevronRight,
                  size: 13,
                  color: pal.tertiaryLabel,
                ),
              ],
            ],
          ),
          if (busy || paused) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 25),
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
              padding: const EdgeInsets.only(left: 25),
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
// Settings (Inset Grouped)
// ---------------------------------------------------------------------------

class IosSettingsView extends ConsumerWidget {
  const IosSettingsView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = IosChromeMetrics.of(context);
    final controller = ref.watch(settingsControllerProvider);
    final settings = controller.value;
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    const themeKeys = ['system', 'light', 'dark'];

    Widget stepper(
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> onChanged,
    ) => Container(
      decoration: BoxDecoration(
        color: pal.fillSecondary,
        borderRadius: BorderRadius.circular(AppleRadii.capsule),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiquidGlassIconButton(
            icon: AppleIcons.minus,
            tooltip: '减少$label',
            size: 28,
            iconSize: 13,
            desktop: false,
            onPressed: value <= min ? null : () => onChanged(value - 1),
          ),
          SizedBox(
            width: 30,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: t.headline.copyWith(fontSize: 15),
            ),
          ),
          LiquidGlassIconButton(
            icon: AppleIcons.plus,
            tooltip: '增加$label',
            size: 28,
            iconSize: 13,
            desktop: false,
            onPressed: value >= max ? null : () => onChanged(value + 1),
          ),
        ],
      ),
    );

    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        0,
        metrics.topInset + 4,
        0,
        metrics.bottomInset,
      ),
      children: [
        cu.CupertinoListSection.insetGrouped(
          header: Text('外观', style: t.footnote),
          children: [
            cu.CupertinoListTile(
              title: Text('应用主题', style: t.body),
              trailing: SizedBox(
                width: 156,
                child: ScopePicker(
                  const ['系统', '浅色', '深色'],
                  themeKeys.indexOf(settings.theme).clamp(0, 2),
                  (i) => controller.setTheme(themeKeys[i]),
                ),
              ),
            ),
          ],
        ),
        cu.CupertinoListSection.insetGrouped(
          header: Text('下载', style: t.footnote),
          footer: Text(
            settings.overwrite ? '下载成功后将替换同名目标文件。' : '将保留并跳过已有同名文件。',
            style: t.caption,
          ),
          children: [
            cu.CupertinoListTile(
              title: Text('保存位置', style: t.body),
              subtitle: Text(
                Platform.isIOS ? '应用文稿目录' : publicDir(settings),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.caption,
              ),
              trailing: Platform.isIOS
                  ? null
                  : cu.CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      onPressed: controller.chooseDirectory,
                      child: const Text('选择', style: TextStyle(fontSize: 15)),
                    ),
            ),
            cu.CupertinoListTile(
              title: Text('覆盖已有文件', style: t.body),
              trailing: cu.CupertinoSwitch(
                value: settings.overwrite,
                onChanged: controller.setOverwrite,
              ),
            ),
            cu.CupertinoListTile(
              title: Text('并发文件数', style: t.body),
              trailing: stepper(
                '并发文件数',
                settings.concurrent,
                1,
                32,
                controller.setConcurrent,
              ),
            ),
            cu.CupertinoListTile(
              title: Text('单文件连接数', style: t.body),
              trailing: stepper(
                '连接数',
                settings.connections,
                1,
                16,
                controller.setConnections,
              ),
            ),
            cu.CupertinoListTile(
              title: Text('失败重试次数', style: t.body),
              trailing: stepper(
                '重试次数',
                settings.retries,
                0,
                10,
                controller.setRetries,
              ),
            ),
          ],
        ),
        cu.CupertinoListSection.insetGrouped(
          header: Text('存储', style: t.footnote),
          children: [
            cu.CupertinoListTile(
              title: Text('预览缓存', style: t.body),
              subtitle: Text(controller.cacheSize, style: t.caption),
              trailing: cu.CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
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
                child: Text(
                  '清理',
                  style: TextStyle(fontSize: 15, color: pal.destructive),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Collection Down  ·  0.1.0',
          textAlign: TextAlign.center,
          style: t.footnote.copyWith(color: pal.tertiaryLabel),
        ),
      ],
    );

    if (metrics.panes > 1) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: content,
        ),
      );
    }
    return content;
  }
}

// ---------------------------------------------------------------------------
// Preview
// ---------------------------------------------------------------------------

class IosPreviewWindow extends StatelessWidget {
  const IosPreviewWindow({
    super.key,
    required this.name,
    required this.playing,
    required this.toggle,
    required this.child,
  });

  final String name;
  final bool playing;
  final VoidCallback? toggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final topSafe = MediaQuery.paddingOf(context).top;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: cu.CupertinoPageScaffold(
          backgroundColor: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              Positioned(
                top: topSafe + 10,
                left: 16,
                right: 16,
                child: Row(
                  children: [
                    LiquidGlassIconButton(
                      icon: AppleIcons.close,
                      tooltip: '关闭预览',
                      size: 38,
                      iconSize: 18,
                      variant: GlassVariant.clear,
                      standalone: true,
                      desktop: false,
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: LiquidGlassCapsule(
                          variant: GlassVariant.clear,
                          desktop: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamilyFallback: appleFontFallback,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFF5F5F7),
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (toggle != null) ...[
                      const SizedBox(width: 10),
                      LiquidGlassIconButton(
                        icon: playing ? AppleIcons.pause : AppleIcons.play,
                        tooltip: playing ? '暂停' : '播放',
                        size: 38,
                        iconSize: 17,
                        variant: GlassVariant.clear,
                        standalone: true,
                        desktop: false,
                        onPressed: toggle,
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
