import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../features/detail.dart';
import '../../shared/components.dart';
import '../../shared/search_feed.dart';
import '../../shared/share.dart';
import '../controls.dart';
import 'theme.dart';

class BreezeSearchBar extends ConsumerWidget {
  const BreezeSearchBar(
    this.m, {
    super.key,
    required this.showPane,
    required this.togglePane,
    required this.toggleSidebar,
  });
  final AppModel m;
  final bool showPane;
  final VoidCallback togglePane, toggleSidebar;

  void submit() {
    if (m.detail) m.back();
    m.run(refresh: m.csv);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = BreezePalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final compact =
        width < 780 || MediaQuery.textScalerOf(context).scale(14) > 18;
    final mode = PopupMenuButton<int>(
      tooltip: '搜索方式',
      initialValue: m.mode,
      onSelected: (i) {
        if (i != m.mode) m.changeMode(i);
      },
      itemBuilder: (_) => [
        for (int i = 0; i < modes.length; i++)
          CheckedPopupMenuItem(
            value: i,
            checked: i == m.mode,
            child: Text(modes[i]),
          ),
      ],
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: pal.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (width > 560)
              Text(modes[m.mode])
            else
              const Icon(Icons.manage_search, size: 19),
            const Icon(Icons.expand_more, size: 16),
          ],
        ),
      ),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(4),
      borderSide: BorderSide(color: pal.border),
    );
    return Container(
      height: 52,
      color: pal.window,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          if (m.detail || width > 600)
            BreezeToolButton(
              icon: Icons.arrow_back,
              tooltip: '返回',
              onPressed: m.detail ? m.back : null,
            ),
          if (width > 700)
            BreezeToolButton(
              icon: Icons.arrow_forward,
              tooltip: '前进',
              onPressed:
                  !m.detail &&
                      !m.busy &&
                      m.target != null &&
                      m.hits.contains(m.target)
                  ? () => m.open(m.target!)
                  : null,
            ),
          if (width > 520)
            BreezeToolButton(
              icon: Icons.refresh,
              tooltip: '刷新',
              onPressed: m.busy ? null : m.reload,
            ),
          if (width > 600)
            const VerticalDivider(width: 18, indent: 12, endIndent: 12),
          mode,
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: m.query,
              focusNode: m.focus,
              style: const TextStyle(fontSize: 14),
              textInputAction: TextInputAction.search,
              keyboardType: m.byId ? TextInputType.number : TextInputType.text,
              onSubmitted: (_) => submit(),
              onChanged: (s) {
                if (m.csv && m.detail) m.back();
                m.changed(s);
              },
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: pal.view,
                hintText: hints[m.mode],
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 9,
                  horizontal: 10,
                ),
                prefixIcon: width >= 560
                    ? const Icon(Icons.search, size: 18)
                    : null,
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                suffixIconConstraints: const BoxConstraints(maxWidth: 32),
                suffixIcon: width < 460
                    ? null
                    : ValueListenableBuilder(
                        valueListenable: m.query,
                        builder: (_, v, _) => v.text.isEmpty
                            ? const SizedBox.shrink()
                            : BreezeToolButton(
                                icon: Icons.close,
                                tooltip: '清空搜索',
                                onPressed: m.clearSearch,
                              ),
                      ),
                enabledBorder: border,
                focusedBorder: border.copyWith(
                  borderSide: BorderSide(color: pal.focusBorder),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (compact)
            BreezeToolButton(
              icon: m.busy ? Icons.close : Icons.search,
              tooltip: m.busy ? '取消' : '搜索',
              onPressed: m.busy ? m.cancel : submit,
            )
          else
            OutlinedButton.icon(
              onPressed: m.busy ? m.cancel : submit,
              icon: Icon(m.busy ? Icons.close : Icons.search, size: 16),
              label: Text(m.busy ? '取消' : '搜索'),
            ),
          if (compact)
            BreezeToolButton(
              icon: Icons.qr_code_scanner,
              tooltip: '识别二维码',
              onPressed: ref.read(shareProvider).choose,
            )
          else
            TextButton.icon(
              onPressed: ref.read(shareProvider).choose,
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              label: const Text('二维码'),
            ),
          if (width >= 880 && !m.byId && compact)
            BreezeToolButton(
              icon: Icons.view_sidebar_outlined,
              tooltip: '详情栏',
              onPressed: togglePane,
            )
          else if (width >= 880 && !m.byId)
            TextButton.icon(
              onPressed: togglePane,
              icon: Icon(
                showPane ? Icons.view_sidebar : Icons.view_sidebar_outlined,
                size: 18,
              ),
              label: const Text('详情栏'),
            ),
          if (width >= 500)
            BreezeToolButton(
              icon: Icons.menu,
              tooltip: '切换侧栏',
              onPressed: toggleSidebar,
            ),
        ],
      ),
    );
  }
}

enum BreezeOrder {
  source('综合排序'),
  name('名称升序'),
  newest('ID 降序');

  const BreezeOrder(this.label);
  final String label;

  List<SearchHit> ordered(List<SearchHit> hits) {
    if (this == source) return hits;
    final copy = List.of(hits);
    if (this == name) {
      copy.sort((a, b) => a.name.compareTo(b.name));
    } else {
      // IDs can exceed a signed 64-bit integer.
      copy.sort(
        (a, b) => b.id.length != a.id.length
            ? b.id.length.compareTo(a.id.length)
            : b.id.compareTo(a.id),
      );
    }
    return copy;
  }
}

class BreezeSearchWorkspace extends StatelessWidget {
  const BreezeSearchWorkspace(
    this.m, {
    super.key,
    required this.showPane,
    required this.listMode,
    required this.tileWidth,
    required this.onListMode,
    required this.order,
    required this.onOrder,
    required this.onClose,
  });
  final AppModel m;
  final bool showPane, listMode;
  final double tileWidth;
  final ValueChanged<bool> onListMode;
  final BreezeOrder order;
  final ValueChanged<BreezeOrder> onOrder;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 880 && !m.byId;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide || !m.detail)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 46,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.searched ? '搜索结果' : '查找收藏集与装扮',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (m.searched && m.hits.isNotEmpty)
                          PopupMenuButton<BreezeOrder>(
                            tooltip: '对已加载结果排序',
                            initialValue: order,
                            onSelected: onOrder,
                            itemBuilder: (_) => [
                              for (final value in BreezeOrder.values)
                                CheckedPopupMenuItem(
                                  value: value,
                                  checked: order == value,
                                  child: Text(value.label),
                                ),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (MediaQuery.sizeOf(context).width >= 700)
                                    Text(
                                      order.label,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: pal.secondaryText,
                                      ),
                                    )
                                  else
                                    const Icon(Icons.sort, size: 16),
                                  const Icon(Icons.expand_more, size: 16),
                                ],
                              ),
                            ),
                          ),
                        if (!m.csv && m.searched)
                          for (final list in [false, true])
                            BreezeToolButton(
                              icon: list
                                  ? Icons.view_list_outlined
                                  : Icons.grid_view,
                              tooltip: list ? '列表视图' : '网格视图',
                              bordered: listMode == list,
                              backgroundColor: listMode == list
                                  ? pal.selectionFill
                                  : null,
                              onPressed: () => onListMode(list),
                            ),
                      ],
                    ),
                  ),
                  if (!m.detail && m.busy) meter(context, null),
                  if (!m.detail && m.error.isNotEmpty)
                    Notice(m.error, error: true, retry: m.reload),
                  Expanded(
                    child: !m.searched
                        ? SearchSuggestions(m)
                        : m.hits.isEmpty
                        ? const EmptyView(
                            Icons.search_off,
                            '没有找到相关资源',
                            '换个关键词，或尝试 CSV 查询',
                          )
                        : SearchFeed(
                            m,
                            alongsideDetail: wide,
                            slivers: [_results(context)],
                          ),
                  ),
                ],
              ),
            ),
          ),
        if (wide && showPane) ...[
          const VerticalDivider(width: 1),
          SizedBox(
            width: (MediaQuery.sizeOf(context).width * .274).clamp(326, 440),
            child: _detail(context),
          ),
        ] else if (!wide && m.detail)
          Expanded(child: _detail(context)),
      ],
    );
  }

  Widget _results(BuildContext context) {
    final pal = BreezePalette.of(context);
    final list = listMode || m.csv;
    final hits = order.ordered(m.hits);
    Widget tile(BuildContext c, int i) {
      final h = hits[i];
      final selected =
          m.detail && m.target?.id == h.id && m.target?.suit == h.suit;
      final label = '${h.suit ? '装扮' : '收藏集'} · ${h.id}';
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Cover(h.cover),
      );
      final texts = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: list
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            h.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: pal.secondaryText, fontSize: 12),
          ),
        ],
      );
      return Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: h.name,
          child: Material(
            color: selected ? pal.selectionFill : pal.view,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: selected ? pal.focusBorder : Colors.transparent,
              ),
            ),
            child: InkWell(
              onTap: () {
                if (!selected) m.open(h);
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: list
                    ? Row(
                        children: [
                          if (!m.csv) ...[
                            SizedBox(width: 62, height: 44, child: image),
                            const SizedBox(width: 10),
                          ],
                          Expanded(child: texts),
                          const Icon(Icons.chevron_right, size: 16),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: image),
                          const SizedBox(height: 5),
                          texts,
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
    }

    if (list) {
      return SliverList.builder(itemBuilder: tile, itemCount: hits.length);
    }
    return SliverLayoutBuilder(
      builder: (c, box) {
        final count = (box.crossAxisExtent / tileWidth).round().clamp(1, 12);
        final height =
            (box.crossAxisExtent / count) * .68 +
            MediaQuery.textScalerOf(c).scale(40) +
            13;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisExtent: height,
            mainAxisSpacing: 6,
            crossAxisSpacing: 5,
          ),
          itemBuilder: tile,
          itemCount: hits.length,
        );
      },
    );
  }

  Widget _detail(BuildContext c) {
    final pal = BreezePalette.of(c);
    final hit = m.target;
    return LayoutBuilder(
      builder: (c, box) {
        final showHeader = m.detail && hit != null && box.maxHeight >= 495;
        return ColoredBox(
          color: pal.window,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 46,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.detail && !showHeader ? m.title : '资源详情',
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
                        tooltip: '关闭详情栏',
                        onPressed: onClose,
                      ),
                    ],
                  ),
                ),
                if (showHeader) ...[
                  if (hit.cover.isNotEmpty && box.maxHeight >= 565)
                    SizedBox(
                      height: 112,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Cover(hit.cover),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${hit.suit ? '装扮' : '收藏集'} · ID ${hit.id}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: pal.secondaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        BreezeToolButton(
                          icon: Icons.copy_outlined,
                          tooltip: '复制 ID',
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: hit.id),
                            );
                            if (c.mounted) m.tell('已复制 ID');
                          },
                        ),
                      ],
                    ),
                  ),
                ],
                Expanded(
                  child: m.detail
                      ? DetailPage(m, key: ValueKey((hit?.suit, hit?.id)))
                      : const EmptyView(
                          Icons.view_sidebar_outlined,
                          '尚未选择资源',
                          '从左侧结果中选择收藏集或装扮，在这里查看文件并选择下载内容。',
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
