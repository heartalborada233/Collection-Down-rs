import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Theme;

import '../../core/model.dart';
import '../../features/body.dart';
import '../../shared/components.dart' show Cover;
import '../../shared/share.dart';
import '../apple/dialogs.dart';
import '../apple/glass.dart';
import '../apple/icons.dart';
import '../apple/motion.dart';
import '../apple/tokens.dart';
import 'native_chrome.dart';

int paneCount(double width, {double height = double.infinity}) =>
    height < 500 || width < 700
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
      topInset: mq.padding.top + AppleSpacing.iosNavRowHeight,
      bottomInset: mq.padding.bottom + AppleSpacing.iosTabBarClearance,
      panes: paneCount(mq.size.width, height: mq.size.height),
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
  bool _sidebarHidden = false;

  void _toggleSidebar() => setState(() => _sidebarHidden = !_sidebarHidden);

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

    final palette = ApplePalette.of(context, desktop: false);
    // Derive the pane count and keyboard state in the same build as the
    // model. Deferring navigation to layout can mix two pages' controls
    // while the keyboard changes the viewport during an ID lookup.
    final mq = MediaQuery.of(context);
    final compactHeight = mq.size.height < 500;
    final panes = paneCount(
      mq.size.width - mq.padding.horizontal,
      height: mq.size.height,
    );
    final keyboard = mq.viewInsets.bottom > 0;
    final editing = keyboard && m.tab == 0 && !detail;
    final hideHeader = editing && mq.size.height - mq.viewInsets.bottom < 230;
    final large = !detail && !compactHeight;
    final showTabs = panes == 1 && !keyboard;
    final titleHeight = hideHeader
        ? 0.0
        : large
        ? AppleSpacing.iosLargeTitleHeight
        : AppleSpacing.iosNavRowHeight;
    final top = mq.padding.top + titleHeight;
    final bottom =
        mq.padding.bottom + (showTabs ? AppleSpacing.iosTabBarClearance : 16);

    // Replace the form and its header together, not the native tab bar.
    // The bar keeps its selection animation and accessibility focus.
    final page = IosChromeMetrics(
      key: ValueKey(detail),
      topInset: top,
      bottomInset: bottom,
      panes: panes,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ApplePageEntrance(
            key: ValueKey(m.tab),
            detail: detail,
            desktop: false,
            child: FeatureBody(m),
          ),
          if (!hideHeader)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _IosHeader(
                model: m,
                detail: detail,
                large: large,
                height: titleHeight,
                offset: _scrollOffset,
                onToggleSidebar: panes > 1 ? _toggleSidebar : null,
                sidebarHidden: _sidebarHidden,
                onQr: ref.read(shareProvider).choose,
              ),
            ),
          if (detail && panes == 1)
            Positioned(
              left: 0,
              top: top,
              bottom: bottom,
              width: 18,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => _drag = 0,
                onHorizontalDragUpdate: (event) => _drag += event.delta.dx,
                onHorizontalDragEnd: (event) {
                  if (_drag > 75 || (event.primaryVelocity ?? 0) > 400) {
                    m.back();
                  }
                },
              ),
            ),
        ],
      ),
    );
    final mainPane = cu.CupertinoPageScaffold(
      backgroundColor: palette.canvas,
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          if (event.depth == 0 && event.metrics.axis == Axis.vertical) {
            final next = event.metrics.pixels.clamp(0.0, 64.0);
            if ((next - _scrollOffset.value).abs() > 0.5) {
              _scrollOffset.value = next;
            }
          }
          return false;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            page,
            if (showTabs)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _IosFloatingTabBar(
                  selectedIndex: m.tab,
                  activeDownloads: count,
                  onSelect: m.navigate,
                ),
              ),
          ],
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: palette.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: cu.CupertinoTheme(
        data: cu.CupertinoThemeData(
          brightness: Theme.of(context).brightness,
          primaryColor: palette.accent,
        ),
        // Cupertino controls merge their text with the ambient style. A
        // MaterialApp without a Material scaffold supplies a debug style.
        child: DefaultTextStyle(
          style: AppleTypography.of(context, desktop: false).body,
          child: ColoredBox(
            color: palette.canvas,
            child: SafeArea(
              top: false,
              bottom: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (panes > 1)
                    _IpadSidebarReveal(
                      visible: !_sidebarHidden,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          mq.padding.top + 8,
                          0,
                          mq.padding.bottom + 12,
                        ),
                        child: SizedBox(
                          width: AppleSpacing.ipadSidebarWidth,
                          child: _IpadFloatingSidebar(
                            model: m,
                            activeDownloads: count,
                          ),
                        ),
                      ),
                    ),
                  if (panes == 3 && detail && m.hits.isNotEmpty) ...[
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
                  Expanded(
                    key: const ValueKey('ios-main'),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              m.tab == 2 ||
                                  (m.tab == 0 && !detail && m.hits.isEmpty)
                              ? 720
                              : double.infinity,
                        ),
                        child: mainPane,
                      ),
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

/// Content scrolls below the title. Fade its top edge for legibility instead
/// of sandwiching glass buttons on top of another full-width glass surface.
class _IosHeader extends StatelessWidget {
  const _IosHeader({
    required this.model,
    required this.detail,
    required this.large,
    required this.height,
    required this.offset,
    required this.onQr,
    required this.onToggleSidebar,
    required this.sidebarHidden,
  });

  final AppModel model;
  final bool detail, large;
  final double height;
  final ValueListenable<double> offset;
  final VoidCallback onQr;
  final VoidCallback? onToggleSidebar;
  final bool sidebarHidden;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final safe = MediaQuery.paddingOf(context).top;
    final isSearch = model.tab == 0;
    final leading = <Widget>[
      if (onToggleSidebar != null)
        IosNavigationButton(
          symbol: 'sidebar.left',
          icon: AppleIcons.sidebar,
          label: sidebarHidden ? '显示侧栏' : '隐藏侧栏',
          onPressed: onToggleSidebar!,
        ),
      if (detail)
        IosNavigationButton(
          symbol: 'chevron.backward',
          icon: AppleIcons.back,
          label: '返回',
          onPressed: model.back,
        ),
    ];
    // A floating iPad number pad does not change the bottom inset. Focus,
    // not viewport geometry, tells us when to offer the dismiss action.
    final trailing = !isSearch
        ? null
        : detail
        ? IosNavigationButton(
            symbol: 'arrow.clockwise',
            icon: AppleIcons.refresh,
            label: '刷新',
            onPressed: model.reload,
          )
        : ListenableBuilder(
            listenable: model.focus,
            builder: (_, _) => model.focus.hasFocus
                ? IosNavigationButton(
                    symbol: 'keyboard.chevron.compact.down',
                    icon: cu.CupertinoIcons.keyboard_chevron_compact_down,
                    label: '收起键盘',
                    onPressed: model.focus.unfocus,
                  )
                : IosNavigationButton(
                    symbol: 'qrcode',
                    icon: AppleIcons.qrCode,
                    label: '识别二维码',
                    onPressed: onQr,
                  ),
          );
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      builder: (context, pixels, _) {
        final fraction = large ? (pixels / 44).clamp(0.0, 1.0) : 1.0;
        final rowHeight =
            height - (height - AppleSpacing.iosNavRowHeight) * fraction;
        final left = leading.length * 52.0;
        final right = trailing == null ? 0.0 : 52.0;
        final centered = math.max(left, right);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                p.canvas,
                p.canvas.withValues(alpha: 0.96),
                p.canvas.withValues(alpha: 0),
              ],
              stops: const [0, 0.77, 1],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, safe, 20, 8),
            child: SizedBox(
              height: rowHeight,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: left + (centered - left) * fraction,
                      right: right + (centered - right) * fraction,
                    ),
                    child: Align(
                      alignment: Alignment.lerp(
                        Alignment.centerLeft,
                        Alignment.center,
                        fraction,
                      )!,
                      child: Semantics(
                        header: true,
                        child: Text(
                          model.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.35),
                          style: TextStyle.lerp(
                            t.largeTitle,
                            t.headline,
                            fraction,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    spacing: 8,
                    children: [...leading, const Spacer(), ?trailing],
                  ),
                ],
              ),
            ),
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
    final safe = MediaQuery.paddingOf(context).bottom;
    if (Platform.isIOS) {
      return SizedBox(
        height: safe + AppleSpacing.iosTabBarHeight,
        child: IosChromeView(
          options: {
            'kind': 'tabs',
            'selection': selectedIndex,
            'downloads': activeDownloads,
          },
          onActivate: (index) {
            if (index != null && index >= 0 && index < 3) onSelect(index);
          },
        ),
      );
    }
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    final items = [
      (AppleIcons.search, AppleIcons.search, '搜索'),
      (AppleIcons.downloads, AppleIcons.downloadsFilled, '下载'),
      (AppleIcons.settings, AppleIcons.settingsFilled, '设置'),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppleSpacing.iosTabBarHorizontalMargin,
        0,
        AppleSpacing.iosTabBarHorizontalMargin,
        safe + AppleSpacing.iosTabBarBottomGap,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SizedBox(
            height: AppleSpacing.iosTabBarHeight,
            child: LiquidGlassSurface(
              radius: AppleRadii.iosTabBar,
              desktop: false,
              blurSigma: 28,
              padding: const EdgeInsets.all(5),
              child: IosSelectionTrack(
                index: selectedIndex,
                color: p.selectionPill,
                children: [
                  for (int i = 0; i < items.length; i++)
                    Semantics(
                      identifier:
                          'ios.tabs.${const ['search', 'downloads', 'settings'][i]}',
                      excludeSemantics: true,
                      onTap: () => onSelect(i),
                      selected: i == selectedIndex,
                      button: true,
                      label: i == 1 && activeDownloads > 0
                          ? '下载，$activeDownloads 项进行中'
                          : items[i].$3,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onSelect(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  i == selectedIndex
                                      ? items[i].$2
                                      : items[i].$1,
                                  size: 22,
                                  color: i == selectedIndex
                                      ? p.accent
                                      : p.label,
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
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.4),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The contents retain their full width while the trailing edge follows the
/// main pane. This avoids reflowing labels and recreating UIKit on reversal.
class _IpadSidebarReveal extends StatelessWidget {
  const _IpadSidebarReveal({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(end: visible ? 1 : 0),
    duration: AppleMotion.duration(context, const Duration(milliseconds: 320)),
    curve: Curves.easeInOut,
    child: ExcludeSemantics(
      excluding: !visible,
      child: IgnorePointer(ignoring: !visible, child: child),
    ),
    builder: (context, fraction, child) => Offstage(
      offstage: fraction == 0,
      child: ClipRect(
        clipBehavior: fraction == 1 ? Clip.none : Clip.hardEdge,
        child: Align(
          key: const ValueKey('ios-sidebar-reveal'),
          alignment: AlignmentDirectional.centerEnd,
          widthFactor: fraction,
          child: child,
        ),
      ),
    ),
  );
}

class _IpadFloatingSidebar extends StatelessWidget {
  const _IpadFloatingSidebar({
    required this.model,
    required this.activeDownloads,
  });

  final AppModel model;
  final int activeDownloads;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    return IosGlassGroup(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 8, 20),
            child: Semantics(
              header: true,
              child: Text(
                '资料库',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.title.copyWith(fontSize: 24),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                SizedBox(
                  height:
                      3 *
                      math.max(
                        52.0,
                        MediaQuery.textScalerOf(context).scale(17) * 1.32 + 24,
                      ),
                  child: IosSelectionTrack(
                    index: model.tab,
                    axis: Axis.vertical,
                    color: p.selectionPill,
                    children: [
                      _IpadSidebarRow(
                        id: 'search',
                        icon: AppleIcons.search,
                        label: '搜索',
                        selected: model.tab == 0,
                        onTap: () => model.navigate(0),
                      ),
                      _IpadSidebarRow(
                        id: 'downloads',
                        icon: AppleIcons.downloads,
                        label: '下载',
                        selected: model.tab == 1,
                        badgeCount: activeDownloads,
                        onTap: () => model.navigate(1),
                      ),
                      _IpadSidebarRow(
                        id: 'settings',
                        icon: AppleIcons.settings,
                        label: '设置',
                        selected: model.tab == 2,
                        onTap: () => model.navigate(2),
                      ),
                    ],
                  ),
                ),
                if (model.recent.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 24, 8, 6),
                    child: Text(
                      '最近搜索',
                      style: t.footnote.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  for (final (mode, text) in model.recent)
                    _IpadSidebarRow(
                      icon: AppleIcons.clock,
                      label: text,
                      selected: false,
                      onTap: () =>
                          model.changeMode(mode, text: text, submit: true),
                    ),
                ],
              ],
            ),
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
    this.id,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final String? id;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context, desktop: false);
    final t = AppleTypography.of(context, desktop: false);
    return Semantics(
      identifier: id == null ? null : 'ios.tabs.$id',
      selected: selected,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: badgeCount > 0 ? '$label，$badgeCount 项进行中' : label,
      child: AppleHoverRow(
        borderRadius: BorderRadius.circular(AppleRadii.capsule),
        desktop: false,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(
              icon,
              size: 23,
              color: id == null ? p.secondaryLabel : p.accent,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.subheadline.copyWith(
                  fontSize: 17,
                  color: selected ? p.accent : p.label,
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
