import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Colors, Theme;

import '../../core/model.dart';
import '../../features/body.dart';
import '../../shared/components.dart' show Cover;
import '../../shared/share.dart';
import '../apple/dialogs.dart';
import '../apple/glass.dart';
import '../apple/icons.dart';
import '../apple/motion.dart';
import '../apple/tokens.dart';

int paneCount(double width) => width < 700
    ? 1
    : width < 1100
    ? 2
    : 3;

/// Supplies dynamic top/bottom inset clearances beneath floating Liquid Glass
/// bars so iOS and iPadOS scrollable content refracts underneath them cleanly.
class IosChromeMetrics extends InheritedWidget {
  const IosChromeMetrics({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.panes,
    required super.child,
  });

  final double topInset;
  final double bottomInset;
  final int panes;

  static IosChromeMetrics of(BuildContext context) {
    final found = context
        .dependOnInheritedWidgetOfExactType<IosChromeMetrics>();
    if (found != null) return found;
    final mq = MediaQuery.of(context);
    return IosChromeMetrics(
      topInset: mq.padding.top + AppleSpacing.iosNavRowHeight + 8,
      bottomInset: mq.padding.bottom + AppleSpacing.iosTabBarClearance,
      panes: paneCount(mq.size.width),
      child: const SizedBox.shrink(),
    );
  }

  @override
  bool updateShouldNotify(IosChromeMetrics oldWidget) =>
      oldWidget.topInset != topInset ||
      oldWidget.bottomInset != bottomInset ||
      oldWidget.panes != panes;
}

class AppleMobileShell extends ConsumerStatefulWidget {
  const AppleMobileShell({super.key});

  @override
  ConsumerState<AppleMobileShell> createState() => _MobileState();
}

class _MobileState extends ConsumerState<AppleMobileShell> {
  late final AppLifecycleListener _listener;
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);
  double _drag = 0;
  Future<void> _transitions = Future.value();
  int _lastTab = 0;
  bool _lastDetail = false;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onHide: () => _transition('background'),
      onResume: () => _transition('foreground'),
    );
  }

  void _transition(String action) {
    if (!Platform.isIOS) return;
    final model = ref.read(appProvider);
    _transitions = _transitions.then((_) => model.control(action));
  }

  @override
  void dispose() {
    _listener.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(appProvider);
    final count = ref.watch(activeProvider);
    final detail = m.tab == 0 && m.detail;

    if (m.tab != _lastTab || detail != _lastDetail) {
      _lastTab = m.tab;
      _lastDetail = detail;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollOffset.value != 0) _scrollOffset.value = 0;
      });
    }

    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final accent = dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);

    return cu.CupertinoTheme(
      data: cu.CupertinoThemeData(brightness: brightness, primaryColor: accent),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panes = paneCount(constraints.maxWidth);
          final mq = MediaQuery.of(context);
          final p = ApplePalette.of(context, desktop: false);
          final keyboardVisible = mq.viewInsets.bottom > 0;
          final showLargeTitle =
              m.tab == 0 &&
              !detail &&
              panes == 1 &&
              !keyboardVisible &&
              mq.size.height > 600;
          final showTabBar = panes == 1 && !keyboardVisible;

          final navBarHeight =
              mq.padding.top +
              AppleSpacing.iosNavRowHeight +
              (showLargeTitle ? AppleSpacing.iosLargeTitleHeight + 6 : 6);
          final bottomClearance = showTabBar
              ? mq.padding.bottom + AppleSpacing.iosTabBarClearance
              : mq.padding.bottom + 20;

          final mainPane = cu.CupertinoPageScaffold(
            backgroundColor: p.canvas,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 &&
                    notification.metrics.axis == Axis.vertical) {
                  final next = notification.metrics.pixels.clamp(0.0, 120.0);
                  if ((next - _scrollOffset.value).abs() > 0.5) {
                    _scrollOffset.value = next;
                  }
                }
                return false;
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IosChromeMetrics(
                    topInset: navBarHeight,
                    bottomInset: bottomClearance,
                    panes: panes,
                    child: ApplePageEntrance(
                      key: ValueKey((m.tab, detail)),
                      detail: detail,
                      desktop: false,
                      child: FeatureBody(m),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: _IosGlassNavBar(
                      title: m.title,
                      tab: m.tab,
                      detail: detail,
                      showLargeTitle: showLargeTitle,
                      scrollOffset: _scrollOffset,
                      onBack: m.back,
                      onQr: ref.read(shareProvider).choose,
                      onRefresh: m.reload,
                    ),
                  ),
                  if (panes == 1)
                    Positioned(
                      left: AppleSpacing.iosTabBarHorizontalMargin,
                      right: AppleSpacing.iosTabBarHorizontalMargin,
                      bottom:
                          mq.padding.bottom + AppleSpacing.iosTabBarBottomGap,
                      child: IgnorePointer(
                        ignoring: !showTabBar,
                        child: AnimatedSlide(
                          duration: AppleMotion.duration(
                            context,
                            AppleMotion.standard,
                          ),
                          curve: AppleMotion.curve,
                          offset: showTabBar
                              ? Offset.zero
                              : const Offset(0, 1.4),
                          child: AnimatedOpacity(
                            duration: AppleMotion.duration(
                              context,
                              AppleMotion.quick,
                            ),
                            opacity: showTabBar ? 1.0 : 0.0,
                            child: Align(
                              alignment: Alignment.center,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 420,
                                ),
                                child: _IosFloatingTabBar(
                                  selectedIndex: m.tab,
                                  activeDownloads: count,
                                  onSelect: m.navigate,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (detail && panes == 1)
                    Positioned(
                      left: 0,
                      top: navBarHeight,
                      bottom: 0,
                      width: 18,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragStart: (_) => _drag = 0,
                        onHorizontalDragUpdate: (event) =>
                            _drag += event.delta.dx,
                        onHorizontalDragEnd: (event) {
                          if (_drag > 75 ||
                              (event.primaryVelocity ?? 0) > 400) {
                            m.back();
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
          );

          if (panes == 1) return mainPane;

          return ColoredBox(
            color: p.canvas,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    mq.padding.top + 12,
                    0,
                    mq.padding.bottom + 12,
                  ),
                  child: SizedBox(
                    width: AppleSpacing.ipadSidebarWidth,
                    child: _IpadFloatingSidebar(
                      selectedIndex: m.tab,
                      activeDownloads: count,
                      onSelect: m.navigate,
                    ),
                  ),
                ),
                if (panes == 3 && detail) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    width: AppleSpacing.ipadResultsWidth,
                    child: _IpadResultsColumn(
                      model: m,
                      topSafe: mq.padding.top,
                      bottomSafe: mq.padding.bottom,
                    ),
                  ),
                ],
                Expanded(child: mainPane),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _IosGlassNavBar extends StatelessWidget {
  const _IosGlassNavBar({
    required this.title,
    required this.tab,
    required this.detail,
    required this.showLargeTitle,
    required this.scrollOffset,
    required this.onBack,
    required this.onQr,
    required this.onRefresh,
  });

  final String title;
  final int tab;
  final bool detail;
  final bool showLargeTitle;
  final ValueNotifier<double> scrollOffset;
  final VoidCallback onBack;
  final VoidCallback onQr;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final topSafe = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder<double>(
      valueListenable: scrollOffset,
      builder: (context, offset, _) {
        final collapse = showLargeTitle ? (offset / 44.0).clamp(0.0, 1.0) : 1.0;
        final largeOpacity = (1.0 - collapse * 1.4).clamp(0.0, 1.0);
        final inlineOpacity = showLargeTitle
            ? ((collapse - 0.35) / 0.65).clamp(0.0, 1.0)
            : 1.0;
        final showGlassBacking = offset > 4 || !showLargeTitle;

        final trailing = tab == 0
            ? LiquidGlassCapsule(
                desktop: false,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: LiquidGlassIconButton(
                  icon: detail ? AppleIcons.refresh : AppleIcons.qrCode,
                  tooltip: detail ? '刷新' : '识别二维码',
                  size: 30,
                  iconSize: 18,
                  desktop: false,
                  onPressed: detail ? onRefresh : onQr,
                ),
              )
            : null;

        final barContent = Padding(
          padding: EdgeInsets.fromLTRB(16, topSafe, 16, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: AppleSpacing.iosNavRowHeight,
                child: Row(
                  children: [
                    AppleToolbarSwitcher(
                      child: detail
                          ? Padding(
                              key: const ValueKey('ios-back'),
                              padding: const EdgeInsets.only(right: 8),
                              child: LiquidGlassIconButton(
                                icon: AppleIcons.back,
                                tooltip: '返回',
                                size: 36,
                                iconSize: 20,
                                standalone: true,
                                desktop: false,
                                onPressed: onBack,
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('ios-no-back')),
                    ),
                    Expanded(
                      child: Opacity(
                        opacity: inlineOpacity,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.headline.copyWith(fontSize: 17),
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: AppleMotion.duration(
                        context,
                        AppleMotion.standard,
                      ),
                      curve: AppleMotion.curve,
                      child: AppleToolbarSwitcher(
                        child: trailing == null
                            ? const SizedBox.shrink(
                                key: ValueKey('ios-no-trailing'),
                              )
                            : Padding(
                                key: ValueKey(tab),
                                padding: const EdgeInsets.only(left: 8),
                                child: trailing,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              if (showLargeTitle)
                ClipRect(
                  child: SizedBox(
                    height: AppleSpacing.iosLargeTitleHeight * (1.0 - collapse),
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      maxHeight: AppleSpacing.iosLargeTitleHeight,
                      child: Opacity(
                        opacity: largeOpacity,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.largeTitle,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        if (!showGlassBacking) return barContent;
        return LiquidGlassSurface(
          radius: 0,
          border: false,
          shadow: false,
          blurSigma: 22,
          desktop: false,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: p.separator.withValues(
                    alpha: (offset / 20.0).clamp(0.0, 1.0),
                  ),
                  width: 0.5,
                ),
              ),
            ),
            child: barContent,
          ),
        );
      },
    );
  }
}

class _IosFloatingTabBar extends StatelessWidget {
  const _IosFloatingTabBar({
    required this.selectedIndex,
    required this.activeDownloads,
    required this.onSelect,
  });

  final int selectedIndex;
  final int activeDownloads;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final items = [
      (AppleIcons.search, AppleIcons.search, '搜索'),
      (AppleIcons.downloads, AppleIcons.downloadsFilled, '下载'),
      (AppleIcons.settings, AppleIcons.settingsFilled, '设置'),
    ];
    final innerRadius = concentricRadius(AppleRadii.iosTabBar, 5);

    return SizedBox(
      height: AppleSpacing.iosTabBarHeight,
      child: LiquidGlassSurface(
        radius: AppleRadii.iosTabBar,
        desktop: false,
        blurSigma: 28,
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (int i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == selectedIndex,
                  button: true,
                  label: i == 1 && activeDownloads > 0
                      ? '下载，$activeDownloads 项进行中'
                      : items[i].$3,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: i == selectedIndex
                            ? p.selectionPill
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(innerRadius),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                i == selectedIndex ? items[i].$2 : items[i].$1,
                                size: 22,
                                color: i == selectedIndex ? p.accent : p.label,
                              ),
                              if (i == 1 && activeDownloads > 0)
                                Positioned(
                                  right: -11,
                                  top: -5,
                                  child: AppleBadge(
                                    count: activeDownloads,
                                    compact: true,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            items[i].$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(
                              fontSize: 10.5,
                              fontWeight: i == selectedIndex
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: i == selectedIndex ? p.accent : p.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IpadFloatingSidebar extends StatelessWidget {
  const _IpadFloatingSidebar({
    required this.selectedIndex,
    required this.activeDownloads,
    required this.onSelect,
  });

  final int selectedIndex;
  final int activeDownloads;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final items = [
      (AppleIcons.search, '搜索'),
      (AppleIcons.downloads, '下载'),
      (AppleIcons.settings, '设置'),
    ];
    final rowRadius = BorderRadius.circular(concentricRadius(20, 8));

    return LiquidGlassSurface(
      radius: 20,
      desktop: false,
      blurSigma: 26,
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
            child: Text('资料库', style: t.title.copyWith(fontSize: 22)),
          ),
          for (int i = 0; i < 2; i++) ...[
            _IpadSidebarRow(
              icon: items[i].$1,
              label: items[i].$2,
              selected: selectedIndex == i,
              badgeCount: i == 1 ? activeDownloads : 0,
              radius: rowRadius,
              onTap: () => onSelect(i),
            ),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: ColoredBox(
              color: p.separator,
              child: const SizedBox(height: 0.6),
            ),
          ),
          _IpadSidebarRow(
            icon: items[2].$1,
            label: items[2].$2,
            selected: selectedIndex == 2,
            radius: rowRadius,
            onTap: () => onSelect(2),
          ),
        ],
      ),
    );
  }
}

class _IpadSidebarRow extends StatelessWidget {
  const _IpadSidebarRow({
    required this.icon,
    required this.label,
    required this.selected,
    required this.radius,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final BorderRadius radius;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    return Semantics(
      selected: selected,
      button: true,
      label: badgeCount > 0 ? '$label，$badgeCount 项进行中' : label,
      child: AppleHoverRow(
        selected: selected,
        borderRadius: radius,
        desktop: false,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 19, color: selected ? p.accent : p.label),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.subheadline.copyWith(
                  fontSize: 16,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (badgeCount > 0) AppleBadge(count: badgeCount, compact: true),
          ],
        ),
      ),
    );
  }
}

class _IpadResultsColumn extends StatelessWidget {
  const _IpadResultsColumn({
    required this.model,
    required this.topSafe,
    required this.bottomSafe,
  });

  final AppModel model;
  final double topSafe;
  final double bottomSafe;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface.withValues(alpha: p.dark ? 0.65 : 0.72),
        border: Border(
          left: BorderSide(color: p.separator, width: 0.5),
          right: BorderSide(color: p.separator, width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, topSafe + 16, 16, 10),
            child: Text(
              '搜索结果 (${model.hits.length})',
              style: t.headline.copyWith(fontSize: 15),
            ),
          ),
          ColoredBox(color: p.separator, child: const SizedBox(height: 0.5)),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(8, 8, 8, bottomSafe + 16),
              itemCount: model.hits.length,
              separatorBuilder: (_, _) => Padding(
                padding: const EdgeInsets.only(left: 60),
                child: ColoredBox(
                  color: p.separator,
                  child: const SizedBox(height: 0.5),
                ),
              ),
              itemBuilder: (c, i) {
                final hit = model.hits[i];
                final selected =
                    model.target?.id == hit.id &&
                    model.target?.suit == hit.suit;
                return AppleHoverRow(
                  selected: selected,
                  borderRadius: BorderRadius.circular(12),
                  desktop: false,
                  onTap: () => model.open(hit),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox.square(
                          dimension: 42,
                          child: Cover(hit.cover, icon: AppleIcons.stack),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hit.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.subheadline.copyWith(
                                fontSize: 14,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${hit.suit ? '装扮' : '收藏集'}  #${hit.id}',
                              style: t.caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
