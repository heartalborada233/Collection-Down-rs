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
import '../../features/settings_controller.dart';
import '../../features/task_actions.dart';
import '../../features/download_file_info.dart';
import '../../features/task_groups.dart';
import '../../shared/components.dart' show Cover;
import '../../shared/search_feed.dart';
import '../apple/dialogs.dart';
import '../apple/glass.dart';
import '../apple/icons.dart';
import '../apple/motion.dart';
import '../apple/tokens.dart';
import '../controls.dart';
import 'native_chrome.dart';
import 'shell.dart' show IosChromeMetrics;

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

/// Primary actions use the same weight as the search button. Keep the
/// minimum hit area, but let Dynamic Type expand the label vertically.
class _IosPrimaryAction extends StatelessWidget {
  const _IosPrimaryAction(this.label, {required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => cu.CupertinoButton.filled(
    borderRadius: BorderRadius.circular(AppleRadii.capsule),
    minimumSize: const Size(44, 48),
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
    onPressed: onPressed,
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontFamilyFallback: appleFontFallback,
        fontWeight: FontWeight.w600,
        fontSize: 16,
        height: 1.25,
      ),
    ),
  );
}

class IosSearchView extends StatelessWidget {
  const IosSearchView(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final metrics = IosChromeMetrics.of(context);
    final t = AppleTypography.of(context, desktop: false);
    final hasResults = m.searched && m.hits.isNotEmpty;
    // One scroll position lets the field, filters and any validation error
    // move out of the way, even above a landscape number keyboard.
    return LayoutBuilder(
      builder: (c, box) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SearchFeed(
            m,
            bottomPadding: metrics.bottomInset,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: metrics.topInset + 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SearchControls(
                        m,
                        showKeyboardDismiss:
                            box.maxHeight < 230 &&
                            metrics.topInset == MediaQuery.paddingOf(c).top,
                      ),
                      if (m.busy) ...[
                        const SizedBox(height: 10),
                        const AppleProgressBar(value: null),
                      ],
                      if (m.error.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        AppleNotice(
                          m.error,
                          error: true,
                          desktop: false,
                          retry: m.byId ? null : () => m.run(refresh: true),
                        ),
                      ],
                      if (m.searched)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
                          child: Text(
                            m.csv
                                ? '已显示 ${m.hits.length} / ${m.total} 项  ·  ${m.source}'
                                : '“${m.submitted}”  ·  已加载 ${m.hits.length} 项',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.footnote,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (hasResults && m.csv)
                SliverList.builder(
                  itemCount: m.hits.length,
                  itemBuilder: (context, i) {
                    final hit = m.hits[i];
                    final pal = ApplePalette.of(context, desktop: false);
                    final last = i == m.hits.length - 1;
                    final longId =
                        hit.id.length > 9 ||
                        MediaQuery.textScalerOf(context).scale(13) > 17;
                    final id = Text(
                      '#${hit.id}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: t.footnote,
                    );
                    const radius = Radius.circular(AppleRadii.iosCard);
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: pal.surface,
                        borderRadius: BorderRadius.vertical(
                          top: i == 0 ? radius : Radius.zero,
                          bottom: last ? radius : Radius.zero,
                        ),
                      ),
                      child: Column(
                        children: [
                          cu.CupertinoListTile(
                            title: Text(
                              hit.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.body,
                            ),
                            subtitle: longId ? id : null,
                            additionalInfo: longId ? null : id,
                            trailing: const cu.CupertinoListTileChevron(),
                            onTap: () => m.open(hit),
                          ),
                          if (!last)
                            Padding(
                              padding: const EdgeInsets.only(left: 16),
                              child: ColoredBox(
                                color: pal.separator,
                                child: const SizedBox(
                                  height: 0.5,
                                  width: double.infinity,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                )
              else if (hasResults)
                SearchWaterfall(
                  m,
                  tile: (c, h, correction) => _IosResultCard(
                    hit: h,
                    correction: correction,
                    onTap: () => m.open(h),
                  ),
                )
              else if (m.searched && m.error.isEmpty && !m.busy)
                const SliverToBoxAdapter(
                  child: AppleEmptyView(
                    icon: AppleIcons.searchOff,
                    title: '没有找到相关资源',
                    caption: '换个关键词，或尝试 CSV 查询',
                    desktop: false,
                  ),
                )
              else if (!m.busy)
                SliverToBoxAdapter(child: _IosSearchSuggestions(m)),
            ],
          ),
        );
      },
    );
  }
}

class _IosSearchSuggestions extends StatelessWidget {
  const _IosSearchSuggestions(this.m);
  final AppModel m;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 500;
    final examples = m.recent.isEmpty;
    final options = examples
        ? const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')]
        : m.recent;
    final pal = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);

    Widget suggestion(int mode, String text) {
      final (icon, color) = switch (mode) {
        1 => (AppleIcons.stack, const Color(0xFF5856D6)),
        2 => (AppleIcons.palette, const Color(0xFFFF2D55)),
        _ => (examples ? AppleIcons.search : AppleIcons.clock, pal.accent),
      };
      final large = MediaQuery.textScalerOf(context).scale(16) > 21;
      return Semantics(
        button: true,
        child: cu.CupertinoListTile(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compact ? 6 : 12,
          ),
          leadingSize: 34,
          leading: DecoratedBox(
            decoration: BoxDecoration(
              color: color.withValues(alpha: pal.dark ? 0.23 : 0.11),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SizedBox.expand(
              child: Icon(
                icon,
                size: 22,
                color: pal.dark ? Color.lerp(color, pal.label, .35) : color,
              ),
            ),
          ),
          title: Text(
            text,
            style: t.body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: large ? Text(modes[mode], style: t.footnote) : null,
          additionalInfo: large
              ? null
              : Text(
                  modes[mode],
                  style: t.subheadline.copyWith(color: pal.secondaryLabel),
                ),
          trailing: const cu.CupertinoListTileChevron(),
          onTap: () => m.changeMode(mode, text: text, submit: true),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            4,
            compact ? 12 : 28,
            4,
            compact ? 6 : 12,
          ),
          child: Text(examples ? '搜索示例' : '最近搜索', style: t.title),
        ),
        AppleGroupedCard(
          desktop: false,
          radius: 20,
          dividerIndent: 64,
          children: [
            for (final (mode, text) in options) suggestion(mode, text),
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

/// A phone-sized circular selection mark, not a scaled desktop checkbox.
/// The inspector/fold action belongs to the row, so only this 44pt target
/// toggles a resource. For file types the same target spans the whole row.
class _IosSelection extends StatelessWidget {
  const _IosSelection({
    required this.identifier,
    required this.value,
    required this.label,
    required this.onChanged,
    this.content,
  });

  final String identifier;
  final bool? value;
  final String label;
  final VoidCallback onChanged;
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final active = value != false;
    final duration = AppleMotion.duration(context, AppleMotion.quick);
    final mark = SizedBox.square(
      dimension: 44,
      child: Center(
        child: AnimatedContainer(
          key: const ValueKey('ios-selection-mark'),
          duration: duration,
          curve: AppleMotion.curve,
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? p.accentFill : const Color(0x00000000),
            border: Border.all(
              width: p.highContrast ? 2.2 : 1.6,
              color: active
                  ? p.accentFill
                  : p.highContrast
                  ? p.label
                  : const Color(0xFF8E8E93),
            ),
          ),
          child: AnimatedSwitcher(
            duration: duration,
            switchInCurve: AppleMotion.curve,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: active
                ? Icon(
                    value == null
                        ? AppleIcons.minus
                        : cu.CupertinoIcons.check_mark,
                    key: ValueKey(value),
                    size: 18,
                    color: const Color(0xFFFFFFFF),
                  )
                : null,
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      enabled: true,
      excludeSemantics: true,
      identifier: identifier,
      label: label,
      checked: value ?? false,
      mixed: value == null,
      onTap: onChanged,
      child: cu.CupertinoButton(
        minimumSize: const Size.square(44),
        padding: EdgeInsets.zero,
        onPressed: onChanged,
        child: content == null
            ? mark
            : Padding(
                padding: const EdgeInsets.fromLTRB(6, 5, 16, 5),
                child: Row(
                  children: [
                    mark,
                    const SizedBox(width: 6),
                    Expanded(child: content!),
                  ],
                ),
              ),
      ),
    );
  }
}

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
          final destination = Platform.isIOS
              ? '应用文稿 / ${p.basename(plan.directory)}'
              : plan.directory;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12, left: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('确认下载', style: t.title)),
                      const _SheetClose(),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppleGroupedCard(
                          desktop: false,
                          radius: 20,
                          dividerIndent: 56,
                          children: [
                            for (int i = 0; i < types.length; i++)
                              if (counts[i] > 0)
                                _IosSelection(
                                  identifier: 'ios.file-kind.$i',
                                  label: '${types[i]}，${counts[i]} 个文件',
                                  value: enabled.contains(i),
                                  onChanged: () => change(() {
                                    if (!enabled.remove(i)) enabled.add(i);
                                  }),
                                  content: Row(
                                    children: [
                                      Expanded(
                                        child: Text(types[i], style: t.body),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${counts[i]}',
                                        style: t.subheadline.copyWith(
                                          color: pal.secondaryLabel,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 12, 8, 18),
                          child: Text(
                            '保存到  $destination\n已有文件将${m.settings.overwrite ? '覆盖' : '跳过'}',
                            style: t.footnote.copyWith(height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _IosPrimaryAction('下载 ${chosen.length} 个文件', onPressed: submit),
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
          control: _IosPrimaryAction('重试', onPressed: m.reload),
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
        final barBottom = metrics.bottomInset;

        final list = CustomScrollView(
          key: PageStorageKey(m.target?.id),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            cu.CupertinoSliverRefreshControl(onRefresh: m.reload),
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
                          height: 44,
                          desktop: false,
                          onPressed: () => m.selectAll(!all),
                        ),
                        const Spacer(),
                        LiquidGlassCapsuleButton(
                          label: fold ? '全部折叠' : '全部展开',
                          height: 44,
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
                child: IosGlassGroup(
                  radius: 28,
                  padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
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
                        height: 44,
                        horizontalPadding: 14,
                        fontSize: 15,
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
          builder: (d) => _IosInspector(
            m: m,
            index: index,
            modal: true,
            topPadding: 6,
            bottomPadding: 20,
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
            _IosSelection(
              identifier: 'ios.resource.$index',
              label: row.name,
              value: m.checked(index),
              onChanged: () => m.check(index),
            ),
            const SizedBox(width: 6),
            if (!group) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppleRadii.iosThumb),
                child: SizedBox.square(
                  dimension: 50,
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
                      fontSize: group ? 17 : 16,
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
                size: 44,
                iconSize: 21,
                color: pal.accent,
                desktop: false,
                onPressed: inspect,
              ),
            if (group || !split)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: AnimatedRotation(
                  turns: group && !m.folded.contains(index) ? 0.25 : 0,
                  duration: AppleMotion.duration(context, AppleMotion.quick),
                  curve: AppleMotion.curve,
                  child: Icon(
                    AppleIcons.chevronRight,
                    size: group ? 19 : 17,
                    color: group ? pal.secondaryLabel : pal.tertiaryLabel,
                  ),
                ),
              ),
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
    this.modal = false,
  });

  final AppModel m;
  final int index;
  final double topPadding;
  final double bottomPadding;
  final bool modal;

  @override
  Widget build(BuildContext context) {
    final row = m.rows[index];
    final t = AppleTypography.of(context, desktop: false);
    final image = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    final version = m.catalog!.version;

    return ListView(
      shrinkWrap: modal,
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(row.name, style: t.title),
                  ),
                  if (row.width > 0) ...[
                    const SizedBox(height: 3),
                    Text('${row.width} × ${row.height}', style: t.footnote),
                  ],
                ],
              ),
            ),
            if (modal) ...[const SizedBox(width: 10), const _SheetClose()],
          ],
        ),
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
          AppleGroupedCard(
            desktop: false,
            radius: 20,
            dividerIndent: 53,
            children: [
              for (final asset in row.assets)
                _InspectorAsset(asset: asset, version: version),
            ],
          ),
      ],
    );
  }
}

class _InspectorAsset extends StatelessWidget {
  const _InspectorAsset({required this.asset, required this.version});

  final AssetView asset;
  final int version;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final icon = switch (asset.kind) {
      1 || 4 => AppleIcons.playCircle,
      2 => AppleIcons.animation,
      _ => AppleIcons.image,
    };
    final parts = asset.relative.split('/');
    final pathStyle = t.footnote.copyWith(height: 1.4);
    void preview() => showPreview(context, version, asset);
    return Semantics(
      container: true,
      identifier: 'ios.asset.${asset.index}',
      button: true,
      label: '${asset.label}，${asset.format}，${asset.relative}',
      onTap: preview,
      excludeSemantics: true,
      child: AppleHoverRow(
        desktop: false,
        onTap: preview,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icon, size: 27, color: p.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        asset.label,
                        style: t.headline.copyWith(fontSize: 16),
                      ),
                      Text(asset.format, style: t.footnote),
                    ],
                  ),
                  const SizedBox(height: 5),
                  // Prefer a directory boundary over splitting a short file
                  // name from its extension. Oversized parts can still wrap.
                  Wrap(
                    key: ValueKey(asset.relative),
                    children: [
                      for (final part in parts.take(parts.length - 1))
                        Text('$part/', style: pathStyle),
                      Text(parts.last, style: pathStyle),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Icon(AppleIcons.expand, size: 19, color: p.secondaryLabel),
          ],
        ),
      ),
    );
  }
}

class _SheetClose extends StatelessWidget {
  const _SheetClose();

  @override
  Widget build(BuildContext context) {
    // Avoid embedding another UIKit view in a popup above glass: on iOS the
    // additional compositing layer can obscure rows behind the button.
    final p = ApplePalette.of(context, desktop: false);
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: p.fillSecondary),
      child: LiquidGlassIconButton(
        icon: AppleIcons.close,
        tooltip: '关闭',
        size: 44,
        iconSize: 20,
        desktop: false,
        onPressed: () => Navigator.maybePop(context),
      ),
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
          control: _IosPrimaryAction('浏览资源', onPressed: () => m.navigate(0)),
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
      padding: EdgeInsets.fromLTRB(20, metrics.topInset + 6, 20, 0),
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active.isNotEmpty)
                      LiquidGlassIconButton(
                        icon: AppleIcons.pause,
                        tooltip: '全部暂停',
                        size: 44,
                        iconSize: 18,
                        desktop: false,
                        onPressed: () => m.control('pause'),
                      ),
                    if (paused)
                      LiquidGlassIconButton(
                        icon: AppleIcons.play,
                        tooltip: '全部继续',
                        size: 44,
                        iconSize: 18,
                        desktop: false,
                        onPressed: () => m.control('resume'),
                      ),
                    if (groups[3].isNotEmpty)
                      LiquidGlassIconButton(
                        icon: AppleIcons.retry,
                        tooltip: '重试全部失败项',
                        size: 44,
                        iconSize: 18,
                        desktop: false,
                        onPressed: () => m.control('retry'),
                      ),
                    if (all.length > groups[1].length)
                      LiquidGlassIconButton(
                        icon: AppleIcons.delete,
                        tooltip: '清除历史',
                        size: 44,
                        iconSize: 18,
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
                      size: 17,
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
                      child: Icon(AppleIcons.folder, size: 19, color: tone),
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
                      size: 44,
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
                              size: 44,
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
              Icon(icon, size: 20, color: pal.secondaryLabel),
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
    ) => DecoratedBox(
      decoration: BoxDecoration(
        color: pal.fillSecondary,
        borderRadius: BorderRadius.circular(AppleRadii.capsule),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiquidGlassIconButton(
            icon: AppleIcons.minus,
            tooltip: '减少$label',
            size: 44,
            iconSize: 16,
            desktop: false,
            onPressed: value <= min ? null : () => onChanged(value - 1),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 26),
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: t.headline.copyWith(
                fontSize: 16,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          LiquidGlassIconButton(
            icon: AppleIcons.plus,
            tooltip: '增加$label',
            size: 44,
            iconSize: 16,
            desktop: false,
            onPressed: value >= max ? null : () => onChanged(value + 1),
          ),
        ],
      ),
    );

    Widget setting(String label, Widget? control, {String? note}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final title = Semantics(
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: t.body),
                if (note != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.footnote,
                  ),
                ],
              ],
            ),
          );
          if (control == null) return title;
          final font = MediaQuery.textScalerOf(context).scale(17);
          if (constraints.maxWidth < 260 + (font - 17) * 8) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 6), control],
            );
          }
          return Row(
            children: [
              Expanded(child: title),
              const SizedBox(width: 8),
              control,
            ],
          );
        },
      ),
    );

    Widget heading(String name) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          name,
          style: t.subheadline.copyWith(
            color: pal.secondaryLabel,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );

    Widget group(String name, List<Widget> rows, {String? footer}) => Semantics(
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(name),
            AppleGroupedCard(
              desktop: false,
              radius: 20,
              dividerIndent: 16,
              children: rows,
            ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(footer, style: t.footnote),
              ),
          ],
        ),
      ),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        metrics.topInset + 10,
        20,
        metrics.bottomInset,
      ),
      children: [
        heading('外观'),
        Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: ScopePicker(
            const ['系统', '浅色', '深色'],
            themeKeys.indexOf(settings.theme).clamp(0, 2),
            (i) => controller.setTheme(themeKeys[i]),
          ),
        ),
        group('下载', [
          setting(
            '保存位置',
            Platform.isIOS
                ? null
                : cu.CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    onPressed: controller.chooseDirectory,
                    child: const Text('选择', style: TextStyle(fontSize: 15)),
                  ),
            note: Platform.isIOS ? '应用文稿目录' : publicDir(settings),
          ),
          setting(
            '覆盖已有文件',
            Platform.isIOS
                ? SizedBox(
                    width: 64,
                    height: 44,
                    child: IosChromeView(
                      options: {
                        'kind': 'toggle',
                        'label': '覆盖已有文件',
                        'selection': settings.overwrite ? 1 : 0,
                      },
                      onActivate: (index) =>
                          controller.setOverwrite(index == 1),
                    ),
                  )
                : cu.CupertinoSwitch(
                    value: settings.overwrite,
                    onChanged: controller.setOverwrite,
                  ),
          ),
          setting(
            '并发文件数',
            stepper(
              '并发文件数',
              settings.concurrent,
              1,
              32,
              controller.setConcurrent,
            ),
          ),
          setting(
            '单文件连接数',
            stepper(
              '连接数',
              settings.connections,
              1,
              16,
              controller.setConnections,
            ),
          ),
          setting(
            '失败重试次数',
            stepper('重试次数', settings.retries, 0, 10, controller.setRetries),
          ),
        ], footer: settings.overwrite ? '下载成功后将替换同名目标文件。' : '将保留并跳过已有同名文件。'),
        group('存储', [
          setting(
            '预览缓存',
            cu.CupertinoButton(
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
                style: TextStyle(fontSize: 16, color: pal.destructive),
              ),
            ),
            note: controller.cacheSize,
          ),
        ]),
        Text(
          'Collection Down  ·  0.1.0',
          textAlign: TextAlign.center,
          style: t.footnote,
        ),
      ],
    );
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
    final safe = MediaQuery.paddingOf(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: DefaultTextStyle(
            style: AppleTypography.of(
              context,
              desktop: false,
            ).body.copyWith(color: const Color(0xFFFFFFFF)),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: cu.CupertinoPageScaffold(
                backgroundColor: const Color(0xFF000000),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    Positioned(
                      top: safe.top + 10,
                      left: safe.left + 16,
                      right: safe.right + 16,
                      child: Row(
                        children: [
                          LiquidGlassIconButton(
                            icon: AppleIcons.close,
                            tooltip: '关闭预览',
                            size: 44,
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
                              icon: playing
                                  ? AppleIcons.pause
                                  : AppleIcons.play,
                              tooltip: playing ? '暂停' : '播放',
                              size: 44,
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
          ),
        ),
      ),
    );
  }
}
