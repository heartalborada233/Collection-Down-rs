import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../platforms/windows/dialog.dart';

import 'package:flutter/services.dart';

import '../core/model.dart';
import '../core/bridge/api.dart' as api;
import '../platforms/controls.dart';
import '../platforms/ios/views.dart' show IosDetailView, confirmIosDownload;
import '../platforms/linux/theme.dart';
import '../platforms/macos/views.dart' show MacDetailView, confirmMacDownload;
import '../shared/components.dart';
import '../platforms/windows/detail.dart';
import 'preview.dart';

class DetailPage extends StatelessWidget {
  const DetailPage(this.m, {super.key});
  final AppModel m;
  @override
  Widget build(BuildContext c) {
    if (windows(c)) return WindowsDetail(m, confirm: () => confirm(c));
    if (appleDesktop(c)) return MacDetailView(m);
    if (applePhone(c)) return IosDetailView(m);
    if (m.catalog == null) {
      if (m.busy) {
        return EmptyView(
          Icons.cloud_download_outlined,
          '正在读取资源',
          '正在加载卡池、奖励和装扮组件',
          control: Column(
            children: [
              spinner(c),
              const SizedBox(height: 16),
              action(c, '取消', m.back),
            ],
          ),
        );
      }
      return EmptyView(
        Icons.cloud_off,
        '未能打开资源',
        m.error.isEmpty ? '查询已取消' : m.error,
        control: action(c, '重试', m.reload, primary: true),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => _ready(context, box.maxWidth),
    );
  }

  Widget _ready(BuildContext c, double width) {
    final s = palette(c);
    final warnings = m.catalog!.warnings;
    if (m.rows.isEmpty) {
      return EmptyView(
        Icons.inventory_2_outlined,
        '没有可用的资源',
        warnings.isEmpty ? '此项目暂未提供可下载的文件。' : warnings.join(' · '),
        control: action(c, '重新获取', m.reload),
      );
    }
    final visible = m.visible;
    final split = width >= 620;
    final list = ListView.builder(
      key: PageStorageKey(m.target?.id),
      itemCount: visible.length,
      padding: const EdgeInsets.only(right: 4),
      itemBuilder: (context, i) => _ResourceRow(m, visible[i], split),
    );
    final tree = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _commands(c),
        const SizedBox(height: 4),
        if (m.busy) meter(c, null),
        if (m.error.isNotEmpty) Notice(m.error, error: true, retry: m.reload),
        if (warnings.isNotEmpty)
          Notice(warnings.join(' · '), error: true, retry: m.reload),
        Expanded(
          child: breeze(c)
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: s.surface,
                    border: Border.all(color: s.outline),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(padding: const EdgeInsets.all(1), child: list),
                )
              : RefreshIndicator(onRefresh: m.reload, child: list),
        ),
        if (breeze(c)) const Divider(height: 1) else const SizedBox(height: 6),
        Container(
          padding: breeze(c)
              ? const EdgeInsets.only(top: 12, bottom: 5)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: breeze(c)
              ? null
              : BoxDecoration(
                  color: s.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '已选 ${m.selected.length} / ${m.selectable} 项',
                  style: TextStyle(color: s.onSurfaceVariant),
                ),
              ),
              action(
                c,
                '下载所选',
                m.selected.isEmpty || m.busy ? null : () => confirm(c),
                primary: true,
                icon: Icons.download,
              ),
            ],
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            m.selectAll(true),
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): () {
          if (m.selected.isNotEmpty) confirm(c);
        },
      },
      child: Focus(
        autofocus: false,
        child: split
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 6, child: tree),
                  const VerticalDivider(width: 28),
                  Expanded(flex: 5, child: _Inspector(m, m.current)),
                ],
              )
            : tree,
      ),
    );
  }

  Widget _commands(BuildContext c) {
    final all = m.selected.length == m.selectable;
    final fold = m.folded.isEmpty;
    if (breeze(c)) {
      return Row(
        children: [
          const Expanded(
            child: Text(
              '资源列表',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: all ? null : () => m.selectAll(true),
            child: const Text('全选'),
          ),
          TextButton(
            onPressed: m.selected.isEmpty ? null : () => m.selectAll(false),
            child: const Text('清空'),
          ),
          BreezeToolButton(
            icon: fold ? Icons.unfold_less : Icons.unfold_more,
            tooltip: fold ? '全部折叠' : '全部展开',
            onPressed: m.foldAll,
          ),
        ],
      );
    }
    return Row(
      children: [
        FilledButton.tonal(
          onPressed: () => m.selectAll(!all),
          child: Text(all ? '清空' : '全选'),
        ),
        const Spacer(),
        OutlinedButton(
          onPressed: m.foldAll,
          child: Text(fold ? '全部折叠' : '全部展开'),
        ),
      ],
    );
  }

  Future<void> confirm(BuildContext c) async {
    if (appleDesktop(c)) return confirmMacDownload(c, m);
    if (applePhone(c)) return confirmIosDownload(c, m);
    final files = m.chosen;
    final selection = breeze(c) ? Set.of(m.selected) : null;
    final version = m.catalog!.version;
    try {
      final plan = await api.prepareDownload(
        version: version,
        indices: files.map((v) => v.index).toList(),
      );
      if (!c.mounted || m.catalog?.version != version || m.busy) return;
      if (selection != null &&
          (!m.detail ||
              m.tab != 0 ||
              selection.length != m.selected.length ||
              !selection.containsAll(m.selected))) {
        return;
      }
      final counts = plan.counts;
      final enabled = {0, 1, 2};
      if (!files.any((a) => enabled.contains(a.kind))) {
        enabled.addAll(files.map((a) => a.kind));
      }
      final win = windows(c);
      Widget dialog(BuildContext d) => StatefulBuilder(
        builder: (d, change) {
          final chosen = files
              .where((v) => enabled.contains(v.kind))
              .map((v) => v.index)
              .toList();
          final submit = chosen.isEmpty ? null : () => Navigator.pop(d, chosen);
          if (win) {
            return Confirmation(
              counts: counts,
              directory: plan.directory,
              overwrite: m.settings.overwrite,
              enabled: enabled,
              toggle: (i) => change(() {
                if (!enabled.remove(i)) enabled.add(i);
              }),
              count: chosen.length,
              submit: submit,
            );
          }
          final labelColor = palette(breeze(d) ? d : c).onSurfaceVariant;
          final content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < types.length; i++)
                if (counts[i] > 0)
                  InkWell(
                    onTap: () => change(() {
                      if (!enabled.remove(i)) enabled.add(i);
                    }),
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 1),
                      child: Row(
                        children: [
                          mark(
                            d,
                            enabled.contains(i),
                            () => change(() {
                              if (!enabled.remove(i)) enabled.add(i);
                            }),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(types[i])),
                          Text(breeze(d) ? '${counts[i]} 个文件' : '${counts[i]}'),
                        ],
                      ),
                    ),
                  ),
              const Divider(height: 26),
              Text(
                '保存到  ${plan.directory}',
                style: TextStyle(color: labelColor),
              ),
              const SizedBox(height: 6),
              Text(
                '已有文件将${m.settings.overwrite ? '覆盖' : '跳过'}',
                style: TextStyle(color: labelColor),
              ),
            ],
          );
          if (breeze(c)) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '确认下载',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      BreezeToolButton(
                        icon: Icons.close,
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(d),
                      ),
                    ],
                  ),
                  const Divider(),
                  Row(
                    children: [
                      if (m.target?.cover.isNotEmpty == true) ...[
                        SizedBox(
                          width: 80,
                          height: 50,
                          child: Cover(m.target!.cover),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.catalog?.title ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${m.selected.length} 项资源 · 已选 ${chosen.length} 个文件',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  content,
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: submit,
                        icon: const Icon(Icons.download),
                        label: Text('下载 ${chosen.length} 个文件'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('确认下载', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 16),
                  content,
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: submit,
                    icon: const Icon(Icons.download),
                    label: Text('下载 ${chosen.length} 个文件'),
                  ),
                ],
              ),
            ),
          );
        },
      );
      final result = win
          ? await showWindowsDialog<List<int>>(context: c, builder: dialog)
          : breeze(c)
          ? await showBreezeDialog<List<int>>(
              context: c,
              maxWidth: 460,
              builder: dialog,
            )
          : await showModalBottomSheet<List<int>>(
              context: c,
              showDragHandle: true,
              isScrollControlled: true,
              useSafeArea: true,
              builder: dialog,
            );
      if (result != null) await m.enqueue(version, result);
    } catch (e) {
      m.tell(readable(e), failed: true);
    }
  }
}

class _ResourceRow extends StatelessWidget {
  const _ResourceRow(this.m, this.i, this.split);
  final AppModel m;
  final int i;
  final bool split;
  @override
  Widget build(BuildContext c) {
    final row = m.rows[i], group = m.group(i), s = palette(c);
    final thumb = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    void inspect() {
      m.selectRow(i);
      if (!split) {
        if (breeze(c)) {
          showBreezeDialog<void>(
            context: c,
            maxWidth: 460,
            maxHeight: 560,
            builder: (d) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      BreezeToolButton(
                        icon: Icons.close,
                        tooltip: '关闭',
                        size: 28,
                        iconSize: 16,
                        onPressed: () => Navigator.pop(d),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: _Inspector(m, i),
                  ),
                ),
              ],
            ),
          );
          return;
        }
        showModalBottomSheet<void>(
          context: c,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => FractionallySizedBox(
            heightFactor: .8,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _Inspector(m, i),
            ),
          ),
        );
      }
    }

    void open() {
      if (group) {
        m.fold(i);
      } else {
        inspect();
      }
    }

    final isBreeze = breeze(c);
    final selected = split && m.current == i;
    final radius = BorderRadius.circular(
      isBreeze ? BreezePalette.controlRadius : 12,
    );
    final pal = isBreeze ? BreezePalette.of(c) : null;
    final body = Material(
      color: selected
          ? (isBreeze ? pal!.selectionFill : s.secondaryContainer)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: selected && isBreeze
            ? BorderSide(color: pal!.focusBorder, width: 1)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: radius,
        onLongPress: () => m.check(i),
        onTap: open,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            math.min(4.0 + row.depth * (9), 52),
            6,
            6,
            6,
          ),
          child: Row(
            children: [
              if (group)
                Icon(
                  m.folded.contains(i)
                      ? Icons.chevron_right
                      : Icons.expand_more,
                  size: 20,
                ),
              mark(c, m.checked(i), () => m.check(i)),

              if (!group) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    isBreeze ? BreezePalette.controlRadius : 8,
                  ),
                  child: SizedBox.square(
                    dimension: 48,
                    child: Cover(
                      thumb?.thumbnail ?? '',

                      icon: row.assets.any((a) => a.kind == 1)
                          ? Icons.movie_outlined
                          : Icons.image_outlined,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: group ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    if (!group)
                      Text(
                        row.assets
                            .map((a) => a.format.split(' · ').first)
                            .toSet()
                            .join('  ·  '),
                        style: TextStyle(
                          fontSize: 12,
                          color: s.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (group)
                Text(
                  '${m.children(i).length} 项',
                  style: TextStyle(color: s.onSurfaceVariant, fontSize: 12),
                ),
              if (group && row.assets.isNotEmpty)
                tool(c, '查看资源', Icons.info_outline, inspect),
              if (!group && !split)
                Icon(Icons.chevron_right, size: 18, color: s.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
    return body;
  }
}

class _Inspector extends StatelessWidget {
  const _Inspector(this.m, this.i);
  final AppModel m;
  final int i;
  @override
  Widget build(BuildContext c) {
    final row = m.rows[i], s = palette(c);
    final image = row.assets.where((a) => a.thumbnail.isNotEmpty).firstOrNull;
    final version = m.catalog!.version;
    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 20),
      children: [
        Text(
          row.name,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        if (row.width > 0)
          Text(
            '${row.width} × ${row.height}',
            style: TextStyle(color: s.onSurfaceVariant),
          ),
        if (image != null) ...[
          const SizedBox(height: 14),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(MediaQuery.sizeOf(c).height * .33, 300),
              ),
              child: AspectRatio(
                aspectRatio: row.width > 0 && row.height > 0
                    ? row.width / row.height
                    : 1,
                child: Semantics(
                  button: true,
                  label: '预览${image.label}',
                  child: GestureDetector(
                    onTap: () => showPreview(
                      c,
                      version,
                      image,
                      resource: breeze(c) ? row : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Cover(image.thumbnail, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        for (final a in row.assets) ...[
          Material(
            color: breeze(c) ? BreezePalette.of(c).view : s.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                breeze(c) ? BreezePalette.controlRadius : 12,
              ),
              side: breeze(c)
                  ? BorderSide(color: BreezePalette.of(c).border, width: 1)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              onTap: () =>
                  showPreview(c, version, a, resource: breeze(c) ? row : null),
              leading: Icon(
                a.kind == 1 || a.kind == 4
                    ? Icons.play_circle_outline
                    : a.kind == 2
                    ? Icons.animation
                    : Icons.image_outlined,
                color: s.primary,
              ),
              title: Text(a.label),
              subtitle: Text(
                '${a.format}\n${a.relative}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.open_in_full, size: 17),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
