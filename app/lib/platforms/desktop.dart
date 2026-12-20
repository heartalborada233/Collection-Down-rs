import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../features/body.dart';
import '../features/detail.dart';
import '../shared/share.dart';
import 'linux/theme.dart';

/// Linux KDE Breeze / Kirigami desktop workspace.
class DesktopWorkspace extends ConsumerStatefulWidget {
  const DesktopWorkspace({super.key});

  @override
  ConsumerState<DesktopWorkspace> createState() => _DesktopState();
}

class _DesktopState extends ConsumerState<DesktopWorkspace> {
  bool collapsed = false;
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
    final detail = m.tab == 0 && m.detail;
    final narrow = collapsed || MediaQuery.sizeOf(context).width < 780;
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
          if (m.detail) m.back();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) m.focus.requestFocus();
          });
        },
        key(LogicalKeyboardKey.keyJ): () => m.navigate(1),
        key(LogicalKeyboardKey.comma): () => m.navigate(2),
        if (detail && m.selected.isNotEmpty && !m.busy)
          key(LogicalKeyboardKey.keyD): () => DetailPage(m).confirm(context),
        if (detail) key(LogicalKeyboardKey.keyA): () => m.selectAll(true),
        const SingleActivator(LogicalKeyboardKey.f5): m.reload,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: pal.view,
          body: Row(
            children: [
              // Window color set for sidebar chrome (animated smoothly)
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: narrow ? 52 : 196,
                color: pal.window,
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Use live animated width so expanding 52 -> 196 never overflows.
                    final isCompact = narrow || box.maxWidth < 130;
                    return Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: isCompact
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              BreezeToolButton(
                                icon: Icons.menu,
                                tooltip: '切换侧栏',
                                onPressed: () =>
                                    setState(() => collapsed = !collapsed),
                              ),
                              if (!isCompact) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Collection Down',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: pal.text,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView(
                              padding: EdgeInsets.zero,
                              children: [
                                _BreezeNavItem(
                                  icon: items[0].$1,
                                  label: items[0].$2,
                                  selected: m.tab == 0,
                                  narrow: isCompact,
                                  onTap: () => m.navigate(0),
                                ),
                                const SizedBox(height: 2),
                                _BreezeNavItem(
                                  icon: items[1].$1,
                                  label: items[1].$2,
                                  selected: m.tab == 1,
                                  narrow: isCompact,
                                  badgeCount: active,
                                  onTap: () => m.navigate(1),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 13, thickness: 1, color: pal.border),
                          _BreezeNavItem(
                            icon: items[2].$1,
                            label: items[2].$2,
                            selected: m.tab == 2,
                            narrow: isCompact,
                            onTap: () => m.navigate(2),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: pal.border),
              Expanded(
                child: Column(
                  children: [
                    // Header color set for toolbar
                    Container(
                      height: 46,
                      color: pal.header,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            child: detail
                                ? Padding(
                                    key: const ValueKey('breeze-back'),
                                    padding: const EdgeInsets.only(right: 6),
                                    child: BreezeToolButton(
                                      icon: Icons.arrow_back,
                                      tooltip: '返回',
                                      onPressed: m.back,
                                    ),
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey('breeze-no-back'),
                                  ),
                          ),
                          Expanded(
                            child: Text(
                              m.title,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: pal.text,
                              ),
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            child: m.tab == 0
                                ? Row(
                                    key: const ValueKey('breeze-tools'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      BreezeToolButton(
                                        icon: Icons.qr_code_scanner,
                                        tooltip: '识别二维码',
                                        onPressed:
                                            ref.read(shareProvider).choose,
                                      ),
                                      const SizedBox(width: 4),
                                      BreezeToolButton(
                                        icon: Icons.refresh,
                                        tooltip: '刷新',
                                        onPressed: m.reload,
                                      ),
                                    ],
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey('breeze-no-tools'),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: pal.border),
                    // View color set for primary content area
                    Expanded(
                      child: ColoredBox(
                        color: pal.view,
                        child: BreezePageEntrance(
                          key: ValueKey((m.tab, detail)),
                          detail: detail,
                          child: FeatureBody(m),
                        ),
                      ),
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

  @override
  Widget build(BuildContext context) {
    final pal = BreezePalette.of(context);
    final bg = widget.selected
        ? pal.selectionFill
        : (_hovered ? pal.hoverFill : Colors.transparent);
    final borderColor = widget.selected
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
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              height: 36,
              padding: EdgeInsets.symmetric(
                horizontal: widget.narrow ? 0 : 10,
              ),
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
