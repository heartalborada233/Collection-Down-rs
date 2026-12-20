import 'package:collection_down/core/bridge/frb_generated.dart';

import 'windows_interaction_test.dart' show DesktopFixture;

import 'package:collection_down/core/model.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/apple/glass.dart';
import 'package:collection_down/platforms/apple/motion.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show catalog, prefs, redraw, tasks;

Future<AppModel> _mountApple(
  WidgetTester tester, {
  required TargetPlatform target,
  required Size size,
  String theme = 'light',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialProvider.overrideWithValue(prefs(theme)),
        tasksProvider.overrideWith((ref) => Stream.value(tasks)),
      ],
      child: CollectionApp(desktop: false, uiTarget: target),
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
  final fixture = DesktopFixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  for (final theme in ['light', 'dark']) {
    testWidgets('macOS Tahoe shell and views ($theme)', (tester) async {
      final m = await _mountApple(
        tester,
        target: TargetPlatform.macOS,
        size: const Size(1280, 820),
        theme: theme,
      );

      // Search home
      expect(find.byType(mac.MacosTextField), findsOneWidget);
      expect(find.byType(SearchBar), findsNothing);
      expect(find.byType(AppleBadge), findsOneWidget);
      expect(find.textContaining('下载 ('), findsNothing);
      expect(tester.takeException(), isNull);

      // Search results waterfall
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
      expect(find.text('春日限定 · 第 0 辑'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Detail split view
      m.catalog = catalog();
      m.detail = true;
      m.current = 1;
      m.check(1);
      await redraw(tester);
      expect(find.text('下载所选'), findsOneWidget);

      // Narrow macOS collapses sidebar and opens centered sheet (not BottomSheet)
      tester.view.physicalSize = const Size(640, 700);
      await redraw(tester);
      await tester.tap(find.text(m.rows[1].name).first);
      await redraw(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('视频'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await redraw(tester);

      // Downloads view: 6 tasks from 收藏集-12345 collapse into 1 group card
      // with ONE shared AppleDownloadControl + failed dialog (not AlertDialog)
      tester.view.physicalSize = const Size(1280, 820);
      m.navigate(1);
      await redraw(tester);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('收藏集-12345'), findsOneWidget);
      expect(find.byType(AppleDownloadControl), findsOneWidget);
      expect(find.text('列车纪念卡 1.mp4'), findsNothing);
      await tester.tap(find.text('收藏集-12345'));
      await redraw(tester);
      expect(find.text('列车纪念卡 1.mp4'), findsOneWidget);
      // Still only one group-level AppleDownloadControl when expanded
      expect(find.byType(AppleDownloadControl), findsOneWidget);
      await tester.tap(find.text('下载失败').first);
      await redraw(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('关闭'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await redraw(tester);

      // Changes are applied without toolbar actions.
      m.navigate(2);
      await redraw(tester);
      final macSwitch = find.byType(mac.MacosSwitch);
      expect(macSwitch, findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(find.text('还原'), findsNothing);
      await tester.tap(macSwitch);
      await redraw(tester);
      expect(fixture.saved?.overwrite, isTrue);
      expect(m.settings.overwrite, isTrue);
      expect(tester.widget<mac.MacosSwitch>(macSwitch).value, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('iOS 26 phone shell and views ($theme)', (tester) async {
      final m = await _mountApple(
        tester,
        target: TargetPlatform.iOS,
        size: const Size(390, 844),
        theme: theme,
      );

      // Search home with floating capsule Tab Bar and AppleBadge
      expect(find.byType(cu.CupertinoSearchTextField), findsOneWidget);
      expect(find.byType(SearchBar), findsNothing);
      expect(find.byType(AppleBadge), findsOneWidget);
      expect(find.textContaining('下载 ('), findsNothing);
      expect(tester.takeException(), isNull);

      // Search CSV list
      m.mode = 3;
      m.searched = true;
      m.source = 'CSV';
      m.hits = const [
        SearchHit(id: '106726', name: '收藏集测试', suit: false, cover: ''),
      ];
      m.navigate(0);
      await redraw(tester);
      expect(find.text('收藏集测试'), findsOneWidget);

      // Narrow iOS detail inspector uses Cupertino sheet, not Material BottomSheet
      m.catalog = catalog();
      m.detail = true;
      m.navigate(0);
      await redraw(tester);
      await tester.tap(find.text(m.rows[1].name).first);
      await redraw(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('视频'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await redraw(tester);

      // Downloads view: collapsed TaskGroup with ONE AppleDownloadControl
      m.navigate(1);
      await redraw(tester);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('收藏集-12345'), findsOneWidget);
      expect(find.byType(AppleDownloadControl), findsOneWidget);
      expect(find.text('列车纪念卡 1.mp4'), findsNothing);
      await tester.tap(find.text('收藏集-12345'));
      await redraw(tester);
      expect(find.text('列车纪念卡 1.mp4'), findsOneWidget);
      expect(find.byType(AppleDownloadControl), findsOneWidget);
      await tester.tap(find.text('下载失败').first);
      await redraw(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(cu.CupertinoAlertDialog), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await redraw(tester);

      // Changes are applied without toolbar actions.
      m.navigate(2);
      await redraw(tester);
      expect(find.text('保存'), findsNothing);
      expect(find.text('还原'), findsNothing);
      final cuSwitch = find.byType(cu.CupertinoSwitch);
      expect(cuSwitch, findsOneWidget);
      await tester.tap(cuSwitch);
      await redraw(tester);
      expect(find.text('还原'), findsNothing);
      expect(fixture.saved?.overwrite, isTrue);
      expect(m.settings.overwrite, isTrue);
      expect(tester.widget<cu.CupertinoSwitch>(cuSwitch).value, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('iPadOS 2-pane and 3-pane adaptive layouts', (tester) async {
    final m = await _mountApple(
      tester,
      target: TargetPlatform.iOS,
      size: const Size(820, 1100),
    );
    expect(find.text('资料库'), findsOneWidget);
    expect(tester.takeException(), isNull);

    m.hits = const [
      SearchHit(id: '1', name: '结果一', suit: false, cover: ''),
      SearchHit(id: '2', name: '结果二', suit: true, cover: ''),
    ];
    m.target = m.hits.first;
    m.catalog = catalog();
    m.detail = true;
    m.navigate(0);
    tester.view.physicalSize = const Size(1280, 900);
    await redraw(tester);
    expect(find.text('搜索结果 (2)'), findsOneWidget);
    expect(find.text('结果一'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
