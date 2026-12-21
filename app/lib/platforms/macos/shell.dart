import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        Colors,
        Material,
        MaterialType,
        NoSplash,
        TargetPlatform,
        Theme,
        VisualDensity;

import '../../core/model.dart';
import '../../features/body.dart';
import '../../shared/share.dart';
import '../apple/dialogs.dart';
import '../apple/glass.dart';
import '../apple/icons.dart';
import '../apple/motion.dart';
import '../apple/tokens.dart';
import 'native_window.dart';
import 'views.dart';

class MacShell extends ConsumerStatefulWidget {
  const MacShell({super.key, this.nativeWindow = false});

  final bool nativeWindow;

  @override
  ConsumerState<MacShell> createState() => _MacShellState();
}

class _MacShellState extends ConsumerState<MacShell> {
  bool _collapsed = false;
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onExitRequested: () async {
        if (ref.read(activeProvider) == 0) return AppExitResponse.exit;
        final exit = await showAppleConfirmDialog(
          context,
          title: '仍有下载任务',
          message: '当前队列中仍有正在进行的任务，确定要退出吗？',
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
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final accent = dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);

    final baseTheme = Theme.of(context);
    final macThemeData = dark
        ? MacosThemeData.dark().copyWith(primaryColor: accent)
        : MacosThemeData.light().copyWith(primaryColor: accent);

    return MacosTheme(
      data: macThemeData,
      child: cu.CupertinoTheme(
        data: cu.CupertinoThemeData(
          brightness: brightness,
          primaryColor: accent,
        ),
        child: Theme(
          data: baseTheme.copyWith(
            platform: TargetPlatform.macOS,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            visualDensity: VisualDensity.standard,
            scaffoldBackgroundColor: dark
                ? const Color(0xFF1C1C1E)
                : const Color(0xFFF5F5F7),
            colorScheme: baseTheme.colorScheme.copyWith(
              primary: accent,
              surface: dark ? const Color(0xFF262629) : const Color(0xFFFFFFFF),
              onSurface: dark
                  ? const Color(0xFFF5F5F7)
                  : const Color(0xFF1D1D1F),
              onSurfaceVariant: dark
                  ? const Color(0xFF98989D)
                  : const Color(0xFF6E6E73),
              outlineVariant: dark
                  ? const Color(0x38545458)
                  : const Color(0x243C3C43),
            ),
            textTheme: baseTheme.textTheme.apply(
              fontFamilyFallback: appleFontFallback,
            ),
          ),
          child: _MacWorkspace(
            nativeWindow: widget.nativeWindow,
            collapsed: _collapsed,
            onToggleSidebar: () => setState(() => _collapsed = !_collapsed),
          ),
        ),
      ),
    );
  }
}

class _MacWorkspace extends ConsumerWidget {
  const _MacWorkspace({
    required this.nativeWindow,
    required this.collapsed,
    required this.onToggleSidebar,
  });

  final bool nativeWindow;
  final bool collapsed;
  final VoidCallback onToggleSidebar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(appProvider);
    final p = ApplePalette.of(context, desktop: true);
    final detail = m.tab == 0 && m.detail;

    SingleActivator cmd(LogicalKeyboardKey key, {bool alt = false}) =>
        SingleActivator(key, meta: true, alt: alt);

    void focusSearch() {
      if (nativeWindow) {
        unawaited(NativeMacWindow.channel.invokeMethod<void>('focusSearch'));
        return;
      }
      m.navigate(0);
      if (m.detail) m.back();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) m.focus.requestFocus();
      });
    }

    return CallbackShortcuts(
      bindings: {
        cmd(LogicalKeyboardKey.keyL): focusSearch,
        cmd(LogicalKeyboardKey.keyF): focusSearch,
        cmd(LogicalKeyboardKey.keyJ): () => m.navigate(1),
        cmd(LogicalKeyboardKey.comma): () => m.navigate(2),
        cmd(LogicalKeyboardKey.keyS, alt: true): nativeWindow
            ? () => NativeMacWindow.channel.invokeMethod<void>('toggleSidebar')
            : onToggleSidebar,
        if (!detail && m.tab == 0 && !m.focus.hasFocus)
          cmd(LogicalKeyboardKey.keyV): ref.read(shareProvider).paste,
        if (detail && m.selected.isNotEmpty && !m.busy)
          cmd(LogicalKeyboardKey.keyD): () => confirmMacDownload(context, m),
        if (detail) cmd(LogicalKeyboardKey.keyA): () => m.selectAll(true),
        if (m.tab == 0)
          cmd(LogicalKeyboardKey.keyR): m.busy ? m.cancel : m.reload,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          type: MaterialType.transparency,
          child: nativeWindow
              ? NativeMacWindow(
                  child: ColoredBox(
                    color: m.tab == 2 ? p.canvas : p.surface,
                    child: FeatureBody(m),
                  ),
                )
              : _preview(context, ref, m, p, detail),
        ),
      ),
    );
  }

  // Windows can also launch the macOS UI preview without an AppKit host.
  Widget _preview(
    BuildContext context,
    WidgetRef ref,
    AppModel m,
    ApplePalette p,
    bool detail,
  ) {
    final active = ref.watch(activeProvider);
    final t = AppleTypography.of(context, desktop: true);
    final narrow = collapsed || MediaQuery.sizeOf(context).width < 780;
    return ColoredBox(
      color: p.canvas,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppleSpacing.macSidebarMargin,
              AppleSpacing.macSidebarMargin,
              0,
              AppleSpacing.macSidebarMargin,
            ),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: narrow
                  ? AppleSpacing.macSidebarCollapsed
                  : AppleSpacing.macSidebarExpanded,
              child: _MacFloatingSidebar(
                narrow: narrow,
                selectedTab: m.tab,
                activeDownloads: active,
                onToggle: onToggleSidebar,
                onSelect: m.navigate,
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ApplePageEntrance(
                  key: ValueKey((m.tab, detail)),
                  detail: detail,
                  desktop: true,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: AppleSpacing.macToolbarHeight,
                    ),
                    child: FeatureBody(m),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _MacFloatingToolbar(
                    title: m.title,
                    tab: m.tab,
                    detail: detail,
                    onBack: m.back,
                    onQr: ref.read(shareProvider).choose,
                    onRefresh: m.reload,
                    palette: p,
                    type: t,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MacFloatingSidebar extends StatelessWidget {
  const _MacFloatingSidebar({
    required this.narrow,
    required this.selectedTab,
    required this.activeDownloads,
    required this.onToggle,
    required this.onSelect,
  });

  final bool narrow;
  final int selectedTab;
  final int activeDownloads;
  final VoidCallback onToggle;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);

    return LiquidGlassSurface(
      radius: AppleRadii.macSidebar,
      desktop: true,
      blurSigma: 26,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Derive visual mode from live animated width so collapsing or
          // expanding never overflows mid-transition.
          final isCompact = narrow || constraints.maxWidth < 140;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              isCompact ? 8 : 10,
              8,
              isCompact ? 8 : 10,
              10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: isCompact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    LiquidGlassIconButton(
                      icon: AppleIcons.sidebar,
                      tooltip: '切换侧栏',
                      size: 30,
                      iconSize: 16,
                      color: p.sidebarIcon,
                      desktop: true,
                      onPressed: onToggle,
                    ),
                    if (!isCompact) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Collection Down',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.headline.copyWith(fontSize: 13.5),
                        ),
                      ),
                    ],
                  ],
                ),
                if (!isCompact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 18, 8, 6),
                    child: Text(
                      '资料库',
                      style: t.caption.copyWith(
                        color: p.secondaryLabel,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 14),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      _MacSidebarItem(
                        icon: AppleIcons.search,
                        label: '搜索',
                        selected: selectedTab == 0,
                        narrow: isCompact,
                        onTap: () => onSelect(0),
                      ),
                      const SizedBox(height: 3),
                      _MacSidebarItem(
                        icon: AppleIcons.downloads,
                        label: '下载',
                        selected: selectedTab == 1,
                        narrow: isCompact,
                        badgeCount: activeDownloads,
                        onTap: () => onSelect(1),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: ColoredBox(
                    color: p.separator,
                    child: const SizedBox(height: 0.6, width: double.infinity),
                  ),
                ),
                _MacSidebarItem(
                  icon: AppleIcons.settings,
                  label: '设置',
                  selected: selectedTab == 2,
                  narrow: isCompact,
                  onTap: () => onSelect(2),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MacSidebarItem extends StatelessWidget {
  const _MacSidebarItem({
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
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: true);
    final t = AppleTypography.of(context, desktop: true);
    // macOS Tahoe rule: monochrome label color for sidebar icons.
    final iconColor = p.sidebarIcon;
    final radius = BorderRadius.circular(
      concentricRadius(AppleRadii.macSidebar, 6),
    );

    return Semantics(
      selected: selected,
      button: true,
      label: badgeCount > 0 ? '$label，$badgeCount 项进行中' : label,
      child: AppleHoverRow(
        selected: selected,
        borderRadius: radius,
        desktop: true,
        onTap: onTap,
        padding: EdgeInsets.symmetric(horizontal: narrow ? 0 : 10, vertical: 7),
        child: narrow
            ? SizedBox(
                height: 22,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Icon(icon, size: 17, color: iconColor),
                    if (badgeCount > 0)
                      Positioned(
                        right: 4,
                        top: -2,
                        child: AppleBadge(count: badgeCount, compact: true),
                      ),
                  ],
                ),
              )
            : Row(
                children: [
                  Icon(icon, size: 16, color: iconColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (badgeCount > 0) ...[
                    const SizedBox(width: 6),
                    AppleBadge(count: badgeCount, compact: true),
                  ],
                ],
              ),
      ),
    );
  }
}

class _MacFloatingToolbar extends StatelessWidget {
  const _MacFloatingToolbar({
    required this.title,
    required this.tab,
    required this.detail,
    required this.onBack,
    required this.onQr,
    required this.onRefresh,
    required this.palette,
    required this.type,
  });

  final String title;
  final int tab;
  final bool detail;
  final VoidCallback onBack;
  final VoidCallback onQr;
  final VoidCallback onRefresh;
  final ApplePalette palette;
  final AppleTypography type;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final t = type;

    return IgnorePointer(
      ignoring: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              p.canvas.withValues(alpha: 0.92),
              p.canvas.withValues(alpha: 0.72),
              p.canvas.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.65, 1.0],
          ),
        ),
        child: SizedBox(
          height: AppleSpacing.macToolbarHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                AppleToolbarSwitcher(
                  child: detail
                      ? Padding(
                          key: const ValueKey('back'),
                          padding: const EdgeInsets.only(right: 10),
                          child: LiquidGlassIconButton(
                            icon: AppleIcons.back,
                            tooltip: '返回',
                            size: 32,
                            iconSize: 16,
                            standalone: true,
                            desktop: true,
                            onPressed: onBack,
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('no-back')),
                ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.title.copyWith(fontSize: 16),
                  ),
                ),
                const SizedBox(width: 10),
                AppleToolbarSwitcher(
                  child: tab == 0
                      ? LiquidGlassCapsule(
                          key: const ValueKey('tools-search'),
                          desktop: true,
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LiquidGlassIconButton(
                                icon: AppleIcons.qrCode,
                                tooltip: '识别二维码',
                                size: 30,
                                iconSize: 16,
                                desktop: true,
                                onPressed: onQr,
                              ),
                              LiquidGlassIconButton(
                                icon: AppleIcons.refresh,
                                tooltip: '刷新',
                                size: 30,
                                iconSize: 16,
                                desktop: true,
                                onPressed: onRefresh,
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('tools-none')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
