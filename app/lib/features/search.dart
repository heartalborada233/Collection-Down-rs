import '../platforms/controls.dart';
import '../platforms/ios/views.dart' show IosSearchView;
import '../platforms/linux/theme.dart';
import '../platforms/macos/views.dart' show MacSearchView;

import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../platforms/windows/search.dart';
import '../shared/brand.dart';
import '../shared/components.dart';
import '../shared/search_feed.dart';

class SearchPage extends StatelessWidget {
  const SearchPage(this.m, {super.key});
  final AppModel m;

  @override
  Widget build(BuildContext c) {
    if (windows(c)) return WindowsSearch(m);
    if (appleDesktop(c)) return MacSearchView(m);
    if (applePhone(c)) return IosSearchView(m);
    final s = palette(c);
    final compact = MediaQuery.sizeOf(c).height < 500;
    final run = m.busy ? m.cancel : () => m.run(refresh: m.csv);
    final inputType = m.byId ? TextInputType.number : TextInputType.text;
    final field = SearchBar(
      controller: m.query,
      focusNode: m.focus,
      hintText: hints[m.mode],
      keyboardType: inputType,
      onChanged: m.changed,
      onSubmitted: (_) => m.run(),
      textInputAction: TextInputAction.search,
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(s.surfaceContainerHigh),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.only(left: 18, right: 6),
      ),
      trailing: [
        tool(
          c,
          m.busy
              ? '取消'
              : m.csv
              ? '刷新'
              : '搜索',
          m.busy
              ? Icons.close
              : m.csv
              ? Icons.refresh
              : Icons.search,
          run,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (adaptive(c))
          SearchControls(m)
        else ...[
          field,
          SizedBox(height: compact ? 2 : 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < modes.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      selected: m.mode == i,
                      showCheckmark: false,
                      selectedColor: s.secondaryContainer,
                      side: m.mode == i
                          ? BorderSide.none
                          : BorderSide(color: s.outlineVariant),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      label: Text(i == 3 ? 'CSV' : modes[i]),
                      onSelected: (_) => m.changeMode(i),
                    ),
                  ),
              ],
            ),
          ),
        ],
        SizedBox(height: compact ? 2 : 12),
        if (m.busy) meter(c, null),
        if (m.error.isNotEmpty)
          Notice(m.error, error: true, retry: () => m.run(refresh: true)),
        if (m.searched) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              m.csv
                  ? '已显示 ${m.hits.length} / ${m.total} 项  ·  ${m.source}'
                  : '“${m.submitted}”  ·  已加载 ${m.hits.length} 项',
              style: TextStyle(color: s.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: m.hits.isEmpty
                ? const EmptyView(
                    Icons.search_off,
                    '没有找到相关资源',
                    '换个关键词，或尝试 CSV 查询',
                  )
                : results(c),
          ),
        ] else if (m.busy)
          Expanded(child: Center(child: spinner(c)))
        else
          Expanded(child: adaptive(c) ? SearchSuggestions(m) : _Start(m)),
      ],
    );
  }

  Widget results(BuildContext c) {
    final s = palette(c);
    final Widget list;
    if (m.csv) {
      if (breeze(c)) {
        final pal = BreezePalette.of(c);
        list = SliverToBoxAdapter(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: pal.view,
              borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
              border: Border.all(color: pal.border, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
              child: Column(
                children: [
                  for (int i = 0; i < m.hits.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, thickness: 1, color: pal.border),
                    _BreezeCsvRow(hit: m.hits[i], onTap: () => m.open(m.hits[i])),
                  ],
                ],
              ),
            ),
          ),
        );
      } else {
        list = SliverList.builder(
          itemCount: m.hits.length,
          itemBuilder: (c, i) {
            final h = m.hits[i];
            return ListTile(
              onTap: () => m.open(h),
              dense: false,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(h.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Text(
                '#${h.id}',
                style: TextStyle(color: s.onSurfaceVariant),
              ),
            );
          },
        );
      }
    } else {
      list = SearchWaterfall(
        m,
        tile: (c, h, correction) {
          if (breeze(c)) {
            return _BreezeResultCard(
              hit: h,
              correction: correction,
              onTap: () => m.open(h),
            );
          }
          return Material(
            color: s.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: InkWell(
              onTap: () => m.open(h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Cover.result(h, correction: correction),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: Text(
                      h.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 10, 12),
                    child: Text(
                      '${h.suit ? '装扮' : '收藏集'}   #${h.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
    return SearchFeed(m, slivers: [list]);
  }
}

class _BreezeCsvRow extends StatefulWidget {
  const _BreezeCsvRow({required this.hit, required this.onTap});
  final SearchHit hit;
  final VoidCallback onTap;

  @override
  State<_BreezeCsvRow> createState() => _BreezeCsvRowState();
}

class _BreezeCsvRowState extends State<_BreezeCsvRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ColoredBox(
          color: _hovered ? pal.hoverFill : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.hit.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pal.text),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '#${widget.hit.id}',
                  style: TextStyle(fontSize: 12, color: pal.secondaryText),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BreezeResultCard extends StatefulWidget {
  const _BreezeResultCard({
    required this.hit,
    required this.correction,
    required this.onTap,
  });

  final SearchHit hit;
  final double correction;
  final VoidCallback onTap;

  @override
  State<_BreezeResultCard> createState() => _BreezeResultCardState();
}

class _BreezeResultCardState extends State<_BreezeResultCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final radius = BorderRadius.circular(BreezePalette.controlRadius);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: pal.view,
            borderRadius: radius,
            border: Border.all(
              color: _hovered ? pal.focusBorder : pal.border,
              width: 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Cover.result(widget.hit, correction: widget.correction),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 3),
                  child: Text(
                    widget.hit.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: pal.text,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Text(
                    '${widget.hit.suit ? '装扮' : '收藏集'}   #${widget.hit.id}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: pal.secondaryText),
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

class _Start extends StatelessWidget {
  const _Start(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext c) {
    final s = palette(c);
    final options = m.recent.isNotEmpty
        ? m.recent
        : const [(0, 'BanG Dream!'), (1, '106726'), (2, '67861')];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(
              size: Size.square(122),
              painter: CollectionMark(illustration: true, accent: s.primary),
            ),
            const SizedBox(height: 20),
            Text(
              '查找收藏集与装扮',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 22),
            ),
            const SizedBox(height: 8),
            Text(
              '按名称或 ID 搜索，预览并批量下载资源',
              textAlign: TextAlign.center,
              style: TextStyle(color: s.onSurfaceVariant, fontSize: 14),
            ),
            const SizedBox(height: 26),
            Text(
              m.recent.isEmpty ? '试试这些' : '最近搜索',
              style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in options)
                  action(
                    c,
                    item.$1 == 0
                        ? item.$2
                        : '${item.$1 == 1 ? '收藏集' : '装扮'} ${item.$2}',
                    () => m.changeMode(item.$1, text: item.$2, submit: true),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
