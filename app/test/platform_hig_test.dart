import 'package:collection_down/features/preview.dart' show MobileVideoControls;
import 'package:media_kit_video/media_kit_video.dart'
    show MaterialVideoControlsTheme;
import 'package:collection_down/features/download_file_info.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/android/download_controls.dart';
import 'package:collection_down/platforms/linux/theme.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart'
    show capture, export, fonts, catalog, prefs, redraw, task, tasks;

Future<AppModel> _mountPlatform(
  WidgetTester tester, {
  required TargetPlatform target,
  required Size size,
  String theme = 'light',
  GlobalKey? boundary,
  List<TaskView>? records,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialProvider.overrideWithValue(prefs(theme)),
        tasksProvider.overrideWith((ref) => Stream.value(records ?? tasks)),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: CollectionApp(
          desktop: target == TargetPlatform.windows,
          uiTarget: target,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return ProviderScope.containerOf(
    tester.element(find.byType(CollectionApp)),
    listen: false,
  ).read(appProvider);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  testWidgets('Mobile seek bar clears system gestures after rotation', (
    tester,
  ) async {
    const key = ValueKey('video controls');
    for (final insets in [
      const EdgeInsets.only(bottom: 34),
      const EdgeInsets.only(left: 48, bottom: 12),
      const EdgeInsets.only(right: 48),
    ]) {
      const gestures = EdgeInsets.fromLTRB(24, 0, 24, 24);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            viewPadding: insets,
            padding: insets,
            systemGestureInsets: gestures,
          ),
          child: const MobileVideoControls(child: SizedBox.expand(key: key)),
        ),
      );
      final context = tester.element(find.byKey(key));
      final theme = MaterialVideoControlsTheme.of(context);
      expect(MediaQuery.paddingOf(context).bottom, 0);
      for (final style in [theme.normal, theme.fullscreen]) {
        final seek = style.seekBarMargin;
        expect(seek.bottom, insets.bottom > 24 ? insets.bottom : 24);
        expect(seek.left, greaterThan(insets.left));
        expect(seek.right, greaterThan(insets.right));
        expect(seek.horizontal, greaterThan(gestures.horizontal));
        expect(style.seekBarAlignment, Alignment.center);
        expect(
          style.bottomButtonBarMargin.bottom,
          greaterThan(seek.bottom + style.seekBarContainerHeight / 2),
        );
      }
    }
  });
  testWidgets(
    'Android completed history keeps actions and status in their rows',
    (tester) async {
      final m = await _mountPlatform(
        tester,
        target: TargetPlatform.android,
        size: const Size(375, 816),
        records: List.generate(95, (i) => task(i, 'done')),
      );
      m.navigate(1);
      await redraw(tester);
      expect(find.text('95 条记录'), findsNothing);
      expect(
        tester.getCenter(find.byTooltip('清除历史')).dy,
        closeTo(tester.getCenter(find.byType(FilterChip).first).dy, 1),
      );
      final group = find.text('收藏集-12345');
      await tester.tap(group);
      await redraw(tester);
      final first = find.byType(DownloadFileInfo).first;
      final info = tester.widget<DownloadFileInfo>(first);
      final status = find.descendant(
        of: first,
        matching: find.textContaining('已完成'),
      );
      final path = find.descendant(of: first, matching: find.text(info.path));
      expect(
        tester.getRect(status).left,
        greaterThan(tester.getRect(path).right),
      );
      expect(tester.getRect(first).height, lessThan(48));
      await tester.tap(group);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsNothing);
    },
  );
  testWidgets('Android active downloads share the two-line file layout', (
    tester,
  ) async {
    final m = await _mountPlatform(
      tester,
      target: TargetPlatform.android,
      size: const Size(375, 816),
      records: [task(1, 'running'), task(2, 'done'), task(3, 'paused')],
    );
    m.navigate(1);
    await redraw(tester);
    await tester.tap(find.text('收藏集-12345').first);
    await redraw(tester);
    final files = find.byType(DownloadFileInfo);
    expect(files, findsNWidgets(3));
    final running = files.at(0);
    final summary = find.descendant(
      of: running,
      matching: find.textContaining('下载中'),
    );
    expect(tester.widget<Text>(summary).data, contains('KB/s\n'));
    expect(
      tester.getRect(summary).left,
      greaterThan(tester.getRect(find.text('列车纪念卡 1.mp4')).right),
    );
    final rowHeights = [
      for (final i in [0, 1, 2]) tester.getTopLeft(files.at(i)).dy,
    ];
    expect(
      (rowHeights[1] - rowHeights[0]).abs(),
      closeTo((rowHeights[2] - rowHeights[1]).abs(), 5),
    );
  });
  for (final target in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    testWidgets('$target aggregates downloads by root even in wide windows', (
      tester,
    ) async {
      final other = TaskView(
        id: '99',
        path: '',
        uri: '',
        relative: '装扮-777/组件/头像.png',
        state: 'done',
        error: '',
        speed: 0,
        total: 1024,
        written: 1024,
        created: 12345679,
        frame: 0,
        frames: 0,
        fraction: 1,
      );
      final m = await _mountPlatform(
        tester,
        target: target,
        size: target == TargetPlatform.android || target == TargetPlatform.iOS
            ? const Size(375, 812)
            : const Size(1440, 900),
        records: [task(1, 'running'), other, task(2, 'failed')],
      );
      m.navigate(1);
      await redraw(tester);
      final first = find.text('收藏集-12345');
      final second = find.text('装扮-777');
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(find.byType(DownloadFileInfo), findsNothing);
      await tester.tap(first);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsNWidgets(2));
      expect(find.text('头像.png'), findsNothing);
      tester.view.physicalSize = const Size(1920, 1080);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsNWidgets(2));
      await tester.tap(first);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsNothing);
      await tester.tap(second);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsOneWidget);
      expect(find.text('头像.png'), findsOneWidget);
    });
    testWidgets('$target compact downloads and settings survive resizing', (
      tester,
    ) async {
      final mobile =
          target == TargetPlatform.android || target == TargetPlatform.iOS;
      final key = GlobalKey();
      final m = await _mountPlatform(
        tester,
        boundary: key,
        target: target,
        size: mobile ? const Size(375, 816) : const Size(1024, 768),
      );
      if (mobile) {
        tester.view.padding = const FakeViewPadding(top: 50, bottom: 20);
      }
      m.navigate(1);
      await redraw(tester);
      await tester.tap(find.text('收藏集-12345').first);
      await redraw(tester);
      expect(find.byType(DownloadFileInfo), findsWidgets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final tab in [1, 2]) {
        m.navigate(tab);
        for (final size
            in mobile
                ? [
                    const Size(375, 816),
                    const Size(320, 640),
                    const Size(800, 390),
                    const Size(640, 320),
                    const Size(840, 1024),
                  ]
                : [const Size(700, 580), const Size(1200, 800)]) {
          tester.platformDispatcher.textScaleFactorTestValue =
              size.width == 320 || size.width == 700 ? 1.5 : 1;
          tester.view.physicalSize = size;
          tester.view.padding = mobile && size.height > size.width
              ? const FakeViewPadding(top: 50, bottom: 20)
              : const FakeViewPadding();
          await redraw(tester);
          await capture(
            tester,
            key,
            "compact-${target.name}-$tab-${size.width.toInt()}",
          );
          if (target == TargetPlatform.android && size.height <= 390) {
            expect(find.byType(AppBar), findsNothing);
            expect(find.byType(NavigationRail), findsOneWidget);
          }
          if (target == TargetPlatform.android &&
              size.width == 375 &&
              tab == 2) {
            expect(find.byType(AppBar), findsNothing);
            expect(
              tester.getTopLeft(find.text('外观')).dy,
              inInclusiveRange(50, 66),
            );
            final toggle = tester.getRect(find.byType(Switch));
            expect(
              toggle.left,
              greaterThan(tester.getRect(find.text('覆盖已有文件')).right),
            );
            expect(
              toggle.center.dy,
              lessThan(tester.getBottomLeft(find.text('保留并跳过同名文件')).dy),
            );
          }
        }
      }
    });
  }
  for (final theme in ['light', 'dark']) {
    testWidgets('Linux KDE Breeze HIG shell and views ($theme)', (
      tester,
    ) async {
      final m = await _mountPlatform(
        tester,
        target: TargetPlatform.linux,
        size: const Size(1200, 800),
        theme: theme,
      );

      // Breeze shell uses TextField (no Material SearchBar), BreezeBadge, BreezeToolButton
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(SearchBar), findsNothing);
      expect(find.byType(BreezeBadge), findsOneWidget);
      expect(find.textContaining('下载 ('), findsNothing);
      expect(find.byType(BreezeToolButton), findsWidgets);

      // Window vs View surface distinction
      final pal = BreezePalette.of(tester.element(find.byType(TextField)));
      expect(pal.window, isNot(equals(pal.view)));
      expect(pal.header, isNot(equals(pal.view)));
      expect(tester.takeException(), isNull);

      // Search results use no RefreshIndicator or FloatingActionButton
      m.searched = true;
      m.submitted = m.query.text = '列车';
      m.hits = List.generate(
        8,
        (i) => SearchHit(
          id: '$i',
          name: '春日限定 · 第 $i 辑',
          cover: '',
          suit: i.isOdd,
        ),
      );
      m.navigate(0);
      await redraw(tester);
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);

      // Detail narrow inspector uses centered Breeze Dialog (not BottomSheet)
      m.catalog = catalog();
      m.detail = true;
      m.current = 1;
      m.check(1);
      tester.view.physicalSize = const Size(580, 700);
      await redraw(tester);
      expect(find.byType(RefreshIndicator), findsNothing);
      await tester.tap(find.text(m.rows[1].name).first);
      await redraw(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('视频'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await redraw(tester);

      // Downloads uses collapsed TaskGroup + BreezeProgressBar + framed Breeze Dialog
      tester.view.physicalSize = const Size(1200, 800);
      m.navigate(1);
      await redraw(tester);
      expect(find.text('收藏集-12345'), findsOneWidget);
      expect(find.text('列车纪念卡 1.mp4'), findsNothing);
      expect(find.byType(BreezeProgressBar), findsOneWidget);
      await tester.tap(find.text('收藏集-12345'));
      await redraw(tester);
      expect(find.text('列车纪念卡 1.mp4'), findsOneWidget);
      // Verify animated sidebar resize stays overflow-free mid-transition
      tester.view.physicalSize = const Size(580, 700);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('下载失败').first);
      await redraw(tester);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await redraw(tester);

      // Settings renders with indent: 14 dividers and no overflow
      m.navigate(2);
      await redraw(tester);
      final dividers = tester.widgetList<Divider>(find.byType(Divider));
      expect(dividers.any((d) => d.indent == 14), isTrue);
      expect(dividers.any((d) => d.indent == 54), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Android Material 3 shell and views ($theme)', (tester) async {
      final m = await _mountPlatform(
        tester,
        target: TargetPlatform.android,
        size: const Size(360, 780),
        theme: theme,
      );

      // NavigationBar has distinct selectedIcon on every destination
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.destinations.length, 3);
      for (final d in navBar.destinations) {
        expect((d as NavigationDestination).selectedIcon, isNotNull);
      }

      // Search uses MD3 FilterChip (not ChoiceChip) & tonal SearchBar
      expect(find.byType(FilterChip), findsNWidgets(4));
      expect(find.byType(ChoiceChip), findsNothing);
      final searchBar = tester.widget<SearchBar>(find.byType(SearchBar));
      expect(searchBar.backgroundColor, isNotNull);
      expect(tester.takeException(), isNull);

      // Downloads uses MD3 FilterChip + MaterialProgressBar
      m.navigate(1);
      await redraw(tester);
      expect(find.byType(FilterChip), findsNWidgets(4));
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(MaterialProgressBar), findsWidgets);

      // Settings uses MD3 SegmentedButton (no legacy DropdownButton)
      m.navigate(2);
      await redraw(tester);
      expect(find.byType(SegmentedButton<String>), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(tester.takeException(), isNull);

      // Tablet width shows NavigationRail with selectedIcon + VerticalDivider
      tester.view.physicalSize = const Size(840, 900);
      await redraw(tester);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.destinations.length, 3);
      for (final d in rail.destinations) {
        expect(d.selectedIcon, isNotNull);
      }
      expect(find.byType(VerticalDivider), findsOneWidget);

      // Extra-large screen constrains Settings width (maxWidth <= 720)
      tester.view.physicalSize = const Size(1280, 800);
      await redraw(tester);
      final settingsBox = tester.getSize(find.byType(ListView).first);
      expect(settingsBox.width, lessThanOrEqualTo(720));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Windows WinUI 3 grouped progress bars respect reduced motion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final groupedTasks = [
      const TaskView(
        id: 'a1',
        path: '',
        relative: '收藏集-100/春日/a1.mp4',
        uri: '',
        state: 'running',
        error: '',
        speed: 400000,
        total: 1000000,
        written: 400000,
        created: 1,
        frame: 0,
        frames: 0,
        fraction: 0.4,
      ),
      const TaskView(
        id: 'a2',
        path: '',
        relative: '收藏集-100/春日/a2.mp4',
        uri: '',
        state: 'done',
        error: '',
        speed: 0,
        total: 1000000,
        written: 1000000,
        created: 2,
        frame: 0,
        frames: 0,
        fraction: 1.0,
      ),
      const TaskView(
        id: 'b1',
        path: '',
        relative: '主题-200/套装/b1.png',
        uri: '',
        state: 'paused',
        error: '',
        speed: 0,
        total: 500000,
        written: 200000,
        created: 3,
        frame: 0,
        frames: 0,
        fraction: 0.4,
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialProvider.overrideWithValue(prefs('light')),
          tasksProvider.overrideWith((ref) => Stream.value(groupedTasks)),
        ],
        child: const CollectionApp(
          desktop: true,
          appearance: WindowsAppearance(motion: false),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final m = ProviderScope.containerOf(
      tester.element(find.byType(CollectionApp)),
      listen: false,
    ).read(appProvider);
    m.navigate(1);
    await redraw(tester);
    expect(find.text('收藏集-100'), findsOneWidget);
    expect(find.text('主题-200'), findsOneWidget);
    // Child rows stay collapsed until expanded
    expect(find.text('a1.mp4'), findsNothing);
    // One shared '打开所在目录' button for 收藏集-100 even when expanded
    await tester.tap(find.text('收藏集-100'));
    await redraw(tester);
    expect(find.text('a1.mp4'), findsOneWidget);
    expect(find.text('a2.mp4'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('打开所在目录')), findsOneWidget);
    final bars = tester
        .widgetList<WindowsProgressBar>(find.byType(WindowsProgressBar))
        .toList();
    expect(bars.any((b) => b.state == WindowsProgressState.paused), isTrue);
    expect(bars.any((b) => b.state == WindowsProgressState.active), isTrue);
    expect(tester.takeException(), isNull);
  });
}
