import 'dart:io';
import 'dart:ui' as ui;

import 'package:collection_down/core/model.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/features/detail.dart';
import 'package:collection_down/features/downloads.dart';
import 'package:collection_down/features/search.dart';
import 'package:collection_down/features/settings.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Preferences prefs([String theme = 'system']) => Preferences(
  directory: r'C:\Users\Visitor\Downloads\Collection Down',
  tree: '',
  concurrent: 3,
  connections: 8,
  retries: 2,
  overwrite: false,
  theme: theme,
  warning: '',
);

const folder = ResourceView(
  name: '收藏集',
  key: 'a',
  depth: 0,
  width: 0,
  height: 0,
  assets: [],
);
ResourceView item(int n, {int depth = 1}) => ResourceView(
  name: '清晨的第一班列车 · 春日限定纪念卡第 $n 弹',
  key: 'a/$n',
  depth: depth,
  width: 1080,
  height: 1620,
  assets: [
    AssetView(
      index: n * 2,
      kind: 0,
      label: '原图',
      format: 'PNG · 图片',
      relative: '收藏集/$n.png',
      thumbnail: '',
    ),
    AssetView(
      index: n * 2 + 1,
      kind: 1,
      label: '视频',
      format: 'MP4 · 视频',
      relative: '收藏集/$n.mp4',
      thumbnail: '',
    ),
  ],
);
CatalogView catalog() => CatalogView(
  version: 1,
  title: '春日限定 · 收藏集',
  rows: [
    folder,
    for (int n = 1; n <= 8; n++) item(n),
    item(9, depth: 0),
    item(10),
  ],
  warnings: const [],
);
TaskView task(int i, String state) => TaskView(
  id: '$i',
  path: '',
  relative: '收藏集-12345/春日限定/列车纪念卡 $i.mp4',
  uri: '',
  state: state,
  error: state == 'failed' ? '网络连接超时，请检查网络并重试。' : '',
  speed: state == 'running' ? 810390 : 0,
  total: 65000128,
  written: 22302891,
  created: 12345678,
  frame: state == 'rendering' ? 5 : 0,
  frames: state == 'rendering' ? 24 : 0,
  fraction: state == 'done' ? 1 : .34,
);
final tasks = [
  task(1, 'running'),
  task(2, 'done'),
  task(3, 'failed'),
  task(4, 'paused'),
  task(5, 'rendering'),
  task(6, 'exporting'),
];

Future<AppModel> mount(
  WidgetTester t, {
  required bool desktop,
  required Size size,
  bool framed = true,
  String theme = 'light',
  GlobalKey? boundary,
  double dpi = 1,
  WindowsAppearance appearance = const WindowsAppearance(),
  List<TaskView>? taskData,
  Stream<List<TaskView>>? stream,
}) async {
  t.view.physicalSize = size * dpi;
  t.view.devicePixelRatio = dpi;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialProvider.overrideWithValue(prefs(theme)),
        tasksProvider.overrideWith(
          (ref) => stream ?? Stream.value(taskData ?? tasks),
        ),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: CollectionApp(
          desktop: desktop,
          appearance: appearance,
          framed: framed,
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  return ProviderScope.containerOf(
    t.element(find.byType(CollectionApp)),
    listen: false,
  ).read(appProvider);
}

Future<void> redraw(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 480));
  expect(t.takeException(), isNull);
}

// Optional local screenshot export for visual review. Fonts stay on the host.
const export = bool.fromEnvironment('UI_SCREENSHOTS');
Future<void> fonts() async {
  final pub =
      Platform.environment['PUB_CACHE'] ??
      '${Platform.environment['LOCALAPPDATA']}/Pub/Cache';
  final families = {
    'Microsoft YaHei UI': 'C:/Windows/Fonts/msyh.ttc',
    'Roboto': 'C:/Windows/Fonts/msyh.ttc',
    'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
    'Segoe UI Variable': 'C:/Windows/Fonts/SegUIVar.ttf',
    'Segoe Fluent Icons': 'C:/Windows/Fonts/SegoeIcons.ttf',
    'Segoe MDL2 Assets': 'C:/Windows/Fonts/segmdl2.ttf',
    'packages/fluent_ui/FluentIcons':
        '$pub/hosted/pub.dev/fluent_ui-4.18.2+1/fonts/FluentIcons.ttf',
    'packages/fluent_ui/SegoeIcons':
        '$pub/hosted/pub.dev/fluent_ui-4.18.2+1/fonts/SegoeIcons.ttf',
    'MaterialIcons':
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  };
  for (final pair in families.entries) {
    final file = File(pair.value);
    if (!file.existsSync()) continue;
    final loader = FontLoader(pair.key)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

Future<void> capture(
  WidgetTester tester,
  GlobalKey key,
  String name, {
  double pixelRatio = 1,
}) async {
  if (!export) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    File('../target/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  test('Nested selection includes parent assets and handles folded groups', () {
    final m = AppModel(prefs())..catalog = catalog();
    addTearDown(m.dispose);
    m.check(1);
    expect(m.checked(0), isNull);
    m.check(0);
    expect(m.checked(0), true);
    expect(m.chosen, hasLength(16));
    m.foldAll();
    expect(m.visible, [0, 9]);
    m.check(9);
    expect(m.selected.length, m.selectable);
    m.check(0);
    expect(m.selected, {9, 10});
    m.selectAll(false);
    expect(m.chosen, isEmpty);
  });
  for (final desktop in [true, false]) {
    final widths = desktop
        ? [480, 800, 960, 1280, 1920]
        : [320, 360, 600, 720, 900, 1024];
    for (final w in widths) {
      final name = '${desktop ? 'windows' : 'android'}-$w';
      testWidgets('$name search, details, downloads, settings', (tester) async {
        final key = GlobalKey();
        final m = await mount(
          tester,
          desktop: desktop,
          size: Size(
            w.toDouble(),
            w == 320
                ? 568
                : w == 480
                ? 540
                : 800,
          ),
          theme: (w == 800 || w == 900) ? 'dark' : 'light',
          boundary: key,
        );
        expect(find.byType(SearchPage), findsOneWidget);
        expect(
          find.byType(
            desktop
                ? f.NavigationView
                : w >= 600
                ? NavigationRail
                : NavigationBar,
          ),
          findsOneWidget,
        );
        await capture(tester, key, '$name-home');
        m.searched = true;
        m.submitted = m.query.text = '列车';
        m.hits = List.generate(
          14,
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
        await capture(tester, key, '$name-results');
        m.catalog = catalog();
        m.detail = true;
        m.current = 1;
        m.check(1);
        await redraw(tester);
        expect(find.byType(DetailPage), findsOneWidget);
        await capture(tester, key, '$name-detail');
        m.navigate(1);
        await redraw(tester);
        expect(find.byType(DownloadsPage), findsOneWidget);
        await capture(tester, key, '$name-tasks');
        m.navigate(2);
        await redraw(tester);
        expect(find.byType(SettingsPage), findsOneWidget);
        await capture(tester, key, '$name-settings');
        m.back();
        m.back();
        await redraw(tester);
        expect(find.byType(SearchPage), findsOneWidget);
        expect(m.query.text, '列车');
      });
    }
  }
  testWidgets('Windows keyboard navigation and returning to search', (
    tester,
  ) async {
    final m = await mount(tester, desktop: true, size: const Size(1100, 720));
    m.catalog = catalog();
    m.detail = true;
    m.navigate(0);
    await redraw(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await redraw(tester);
    expect(m.tab, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await redraw(tester);
    expect(find.byType(SearchPage), findsOneWidget);
    expect(m.focus.hasFocus, isTrue);
  });

  testWidgets('Per-mode inputs, hits, pagination and invalid IDs', (
    tester,
  ) async {
    final m = await mount(tester, desktop: false, size: const Size(360, 780));
    m.query.text = m.submitted = '列车';
    m.hits = const [SearchHit(id: '42', name: '春日', suit: false, cover: '')];
    m.searched = true;
    m.page = 4;
    m.changeMode(1);
    m.query.text = '18446744073709551616';
    await m.run();
    await redraw(tester);
    expect(m.error, contains('数字 ID'));
    m.changeMode(2);
    m.query.text = '77';
    m.changeMode(0);
    await redraw(tester);
    expect(m.hits.single.name, '春日');
    expect(m.query.text, '列车');
    expect(m.page, 4);
    expect(m.error, isEmpty);
    m.changeMode(2);
    expect(m.query.selection.textInside(m.query.text), '77');
  });
  testWidgets(
    'Compact Android screens keep the list usable with the keyboard visible',
    (tester) async {
      final m = await mount(tester, desktop: false, size: const Size(320, 568));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      m.mode = 3;
      m.searched = true;
      m.source = 'CSV';
      m.hits = const [
        SearchHit(id: '106726', name: '收藏集', suit: false, cover: ''),
      ];
      m.navigate(0);
      tester.view.viewInsets = const FakeViewPadding(bottom: 285);
      await redraw(tester);
      expect(find.text('收藏集'), findsOneWidget);
    },
  );
  for (final desktop in [true, false]) {
    testWidgets(
      'Narrow ${desktop ? 'Windows' : 'Android'} detail and error dialogs',
      (tester) async {
        final m = await mount(
          tester,
          desktop: desktop,
          size: Size(desktop ? 480 : 360, 610),
        );
        m.catalog = catalog();
        m.detail = true;
        m.navigate(0);
        await redraw(tester);
        await tester.tap(find.text(m.rows[1].name).first);
        await redraw(tester);
        expect(find.text('视频'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await redraw(tester);
        m.navigate(1);
        await redraw(tester);
        await tester.tap(find.text('下载失败').first);
        await redraw(tester);
        expect(find.text('关闭'), findsOneWidget);
        await tester.tap(find.text('关闭'));
        await redraw(tester);
        expect(find.text('关闭'), findsNothing);
      },
    );
  }

  testWidgets(
    'Windows resource menu accepts secondary clicks and toggles selection',
    (tester) async {
      final m = await mount(tester, desktop: true, size: const Size(1100, 720));
      m.catalog = catalog();
      m.detail = true;
      m.current = 1;
      m.navigate(0);
      await redraw(tester);
      final name = m.rows[1].name;
      final point = tester.getCenter(find.text(name).first);
      final gesture = await tester.startGesture(
        point,
        kind: ui.PointerDeviceKind.mouse,
        buttons: 2,
      );
      await gesture.up();
      await redraw(tester);
      expect(find.byType(f.MenuFlyout), findsOneWidget);
      await tester.tap(find.text('选择').first);
      await redraw(tester);
      expect(m.selected, {1});
    },
  );
}
