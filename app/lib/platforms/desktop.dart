import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../features/body.dart';
import '../features/detail.dart';
import '../shared/components.dart';
import 'linux/search.dart';
import 'linux/theme.dart';
import 'linux/transfers.dart';

/// Linux KDE Breeze / Kirigami desktop workspace.
class DesktopWorkspace extends ConsumerStatefulWidget {
  const DesktopWorkspace({super.key});

  @override
  ConsumerState<DesktopWorkspace> createState() => _DesktopState();
}

class _DesktopState extends ConsumerState<DesktopWorkspace> {
  bool collapsed = false;
  bool paneVisible = true;
  bool listMode = false;
  double tileWidth = 175;
  BreezeOrder order = BreezeOrder.source;

  void togglePane(AppModel m) {
    if (m.detail) {
      m.back();
      setState(() => paneVisible = false);
    } else {
      setState(() => paneVisible = !paneVisible);
    }
  }

  late final AppLifecycleListener listener;

  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(
      onExitRequested: () async {
        if (ref.read(activeProvider) == 0) return AppExitResponse.exit;
        final exit = await showBreezeConfirmDialog(
          context,
          title: '仍有下载任务，确定退出？',
          explanation: '当前仍有正在进行的下载任务，退出后将中断本次传输。',
          confirm: '退出',
          cancel: '返回',
          destructive: true,
        );
        return exit ? AppExitResponse.exit : AppExitResponse.cancel;
      },
    );
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(appProvider);
    final active = ref.watch(activeProvider);
    final records = m.tab == 1 ? ref.watch(tasksProvider).value : null;
    final speed =
        records
            ?.where((t) => activeStates.contains(t.state))
            .fold<int>(0, (sum, t) => sum + t.speed) ??
        0;
    final detail = m.tab == 0 && m.detail;
    final size = MediaQuery.sizeOf(context);
    final narrow = collapsed || size.width < 880;
    final showPane = paneVisible || detail;
    final showStatus = size.height >= 430;
    final pal = BreezePalette.of(context);
    final items = [
      (Icons.search, '搜索'),
      (Icons.download_outlined, '下载'),
      (Icons.settings_outlined, '设置'),
    ];

    SingleActivator key(LogicalKeyboardKey k) =>
        SingleActivator(k, control: true);

    return CallbackShortcuts(
      bindings: {
        key(LogicalKeyboardKey.keyL): () {
          m.navigate(0);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) m.focus.requestFocus();
          });
        },
        key(LogicalKeyboardKey.keyJ): () => m.navigate(1),
        key(LogicalKeyboardKey.comma): () => m.navigate(2),
        if (detail && m.selected.isNotEmpty && !m.busy && m.catalog != null)
          key(LogicalKeyboardKey.keyD): () => DetailPage(m).confirm(context),
        if (detail) const SingleActivator(LogicalKeyboardKey.escape): m.back,
        if (detail) key(LogicalKeyboardKey.keyA): () => m.selectAll(true),
        const SingleActivator(LogicalKeyboardKey.keyM, alt: true): () =>
            setState(() => collapsed = !collapsed),
        if (m.tab == 0) const SingleActivator(LogicalKeyboardKey.f5): m.reload,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: pal.view,
          body: Column(
            children: [
              if (m.tab == 0)
                BreezeSearchBar(
                  m,
                  showPane: showPane,
                  togglePane: () => togglePane(m),
                  toggleSidebar: () => setState(() => collapsed = !collapsed),
                )
              else
                Container(
                  height: 48,
                  color: pal.window,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      if (m.tab == 1)
                        const Expanded(child: BreezeTransferTools())
                      else ...[
                        Icon(items[m.tab].$1, size: 19),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            m.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      BreezeToolButton(
                        icon: Icons.menu,
                        tooltip: '切换侧栏',
                        onPressed: () => setState(() => collapsed = !collapsed),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: narrow ? 52 : 177,
                      color: pal.window,
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < items.length; i++) ...[
                            if (i == 2) const Spacer(),
                            _BreezeNavItem(
                              icon: items[i].$1,
                              label: items[i].$2,
                              selected: m.tab == i,
                              narrow: narrow,
                              badgeCount: i == 1 ? active : 0,
                              onTap: () => m.navigate(i),
                            ),
                            const SizedBox(height: 4),
                          ],
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: m.tab != 0
                          ? BreezePageEntrance(
                              key: ValueKey(m.tab),
                              detail: false,
                              child: FeatureBody(m),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (m.message.isNotEmpty)
                                  Notice(
                                    m.message,
                                    error: m.messageError,
                                    close: m.dismiss,
                                  ),
                                Expanded(
                                  child: BreezeSearchWorkspace(
                                    m,
                                    showPane: showPane,
                                    listMode: listMode,
                                    order: order,
                                    onOrder: (value) =>
                                        setState(() => order = value),
                                    tileWidth: tileWidth,
                                    onListMode: (value) =>
                                        setState(() => listMode = value),
                                    onClose: () => togglePane(m),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              if (showStatus) ...[
                const Divider(height: 1),
                Container(
                  height: 30,
                  color: pal.window,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          switch (m.tab) {
                            1 =>
                              '进行中 $active 项　·　${bytes(speed)}/s　·　共 ${records?.length ?? 0} 条记录',
                            2 => '设置更改会自动保存',
                            _ => [
                              if (m.searched)
                                '已加载 ${m.hits.length}${m.csv ? ' / ${m.total}' : ''} 项',
                              if (m.csv && m.source.isNotEmpty) m.source,
                              if (detail)
                                '${m.title}  ·  已选 ${m.selected.length} 项'
                              else if (m.searched)
                                '未选择'
                              else
                                '就绪',
                            ].join('    |    '),
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: pal.secondaryText,
                          ),
                        ),
                      ),
                      if (m.tab == 0 &&
                          !m.csv &&
                          !listMode &&
                          m.hits.isNotEmpty &&
                          (!m.detail || size.width >= 880) &&
                          size.width >= 650) ...[
                        BreezeToolButton(
                          icon: Icons.remove,
                          size: 26,
                          iconSize: 15,
                          tooltip: '缩小封面',
                          onPressed: tileWidth <= 130
                              ? null
                              : () => setState(() => tileWidth -= 15),
                        ),
                        SizedBox(
                          width: 142,
                          child: Slider(
                            min: 130,
                            max: 265,
                            divisions: 9,
                            value: tileWidth,
                            semanticFormatterCallback: (v) =>
                                '封面宽度 ${v.round()}',
                            onChanged: (v) =>
                                setState(() => tileWidth = v.roundToDouble()),
                          ),
                        ),
                        BreezeToolButton(
                          icon: Icons.add,
                          size: 26,
                          iconSize: 15,
                          tooltip: '放大封面',
                          onPressed: tileWidth >= 265
                              ? null
                              : () => setState(() => tileWidth += 15),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BreezeNavItem extends StatefulWidget {
  const _BreezeNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.narrow,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool narrow;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_BreezeNavItem> createState() => _BreezeNavItemState();
}

class _BreezeNavItemState extends State<_BreezeNavItem> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final bg = widget.selected
        ? pal.selectionFill
        : (_hovered ? pal.hoverFill : Colors.transparent);
    final borderColor = widget.selected || _focused
        ? pal.focusBorder
        : (_hovered ? pal.border : Colors.transparent);
    final iconColor = widget.selected ? pal.accentButton : pal.text;

    return Tooltip(
      message: widget.badgeCount > 0
          ? '${widget.label} (${widget.badgeCount})'
          : widget.label,
      child: Semantics(
        selected: widget.selected,
        button: true,
        label: widget.badgeCount > 0
            ? '${widget.label}，${widget.badgeCount} 项进行中'
            : widget.label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onFocusChange: (v) => setState(() => _focused = v),
            borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              height: 36,
              padding: EdgeInsets.symmetric(horizontal: widget.narrow ? 0 : 10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(
                  BreezePalette.controlRadius,
                ),
                border: Border.all(color: borderColor, width: 1),
              ),
              child: widget.narrow
                  ? Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        Icon(widget.icon, size: 19, color: iconColor),
                        if (widget.badgeCount > 0)
                          Positioned(
                            right: 2,
                            top: 2,
                            child: BreezeBadge(count: widget.badgeCount),
                          ),
                      ],
                    )
                  : Row(
                      children: [
                        Icon(widget.icon, size: 18, color: iconColor),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: pal.text,
                            ),
                          ),
                        ),
                        if (widget.badgeCount > 0) ...[
                          const SizedBox(width: 6),
                          BreezeBadge(count: widget.badgeCount),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
