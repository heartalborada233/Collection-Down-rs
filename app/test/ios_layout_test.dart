import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/apple/glass.dart';
import 'package:collection_down/platforms/apple/tokens.dart';
import 'package:collection_down/platforms/ios/native_chrome.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as cu;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show catalog, prefs, redraw, tasks;
import 'windows_interaction_test.dart' show DesktopFixture;

Future<AppModel> mountIos(
  WidgetTester t,
  Size size, {
  FakeViewPadding padding = const FakeViewPadding(),
  double scale = 1,
  List<TaskView>? records,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.display.size = size;
  addTearDown(t.view.display.resetSize);
  t.view.padding = padding;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialProvider.overrideWithValue(prefs()),
        tasksProvider.overrideWith((_) => Stream.value(records ?? tasks)),
      ],
      child: const CollectionApp(desktop: false, uiTarget: TargetPlatform.iOS),
    ),
  );
  await redraw(t);
  return ProviderScope.containerOf(
    t.element(find.byType(CollectionApp)),
    listen: false,
  ).read(appProvider);
}

void main() {
  final fixture = DesktopFixture();
  setUpAll(() => RustLib.initMock(api: fixture));

  testWidgets(
    'A landscape phone keeps compact navigation inside both safe edges',
    (t) async {
      const size = Size(852, 393);
      final m = await mountIos(
        t,
        size,
        padding: const FakeViewPadding(left: 59, right: 59, bottom: 21),
      );
      expect(find.text('资料库'), findsNothing);
      final field = t.getRect(find.byType(cu.CupertinoSearchTextField));
      expect(field.left, greaterThanOrEqualTo(59));
      expect(
        t.getRect(find.bySemanticsLabel('识别二维码')).right,
        lessThanOrEqualTo(size.width - 59),
      );
      await t.tap(find.text('下载'));
      await redraw(t);
      expect(m.tab, 1);
      t.view.physicalSize = const Size(834, 1194);
      t.view.padding = const FakeViewPadding(top: 24, bottom: 20);
      await redraw(t);
      expect(find.text('资料库'), findsOneWidget);
      expect(m.tab, 1);
    },
  );

  testWidgets(
    'Search fits above a landscape keyboard, including ID validation',
    (t) async {
      final m = await mountIos(t, const Size(667, 320));
      m.changeMode(1, text: '0');
      t.view.viewInsets = const FakeViewPadding(bottom: 213);
      await m.run();
      await redraw(t);
      expect(find.text('请输入有效的数字 ID'), findsOneWidget);
      expect(find.byType(cu.CupertinoSearchTextField), findsOneWidget);
      expect(
        t.getRect(find.byType(cu.CupertinoSearchTextField)).bottom,
        lessThanOrEqualTo(107),
      );
    },
  );

  testWidgets(
    'Navigation, search and numeric settings expose distinct 44pt targets',
    (t) async {
      final m = await mountIos(
        t,
        const Size(390, 844),
        padding: const FakeViewPadding(top: 59, bottom: 34),
      );
      for (final label in ['识别二维码', '下载，3 项进行中', '设置']) {
        final target = find.bySemanticsLabel(label);
        expect(target, findsOneWidget, reason: label);
        expect(
          t.getSize(target).shortestSide,
          greaterThanOrEqualTo(44),
          reason: label,
        );
      }
      expect(
        t.getSize(find.byType(cu.CupertinoSearchTextField)).height,
        greaterThanOrEqualTo(44),
      );
      m.navigate(2);
      await redraw(t);
      final plus = find.bySemanticsLabel('增加并发文件数');
      expect(t.getSize(plus).shortestSide, greaterThanOrEqualTo(44));
      await t.tap(plus);
      await redraw(t);
      expect(m.settings.concurrent, 4);
    },
  );

  testWidgets(
    'Large text on a small phone still permits selection and confirmation',
    (t) async {
      final m = await mountIos(t, const Size(320, 640), scale: 2);
      m.catalog = catalog();
      m.detail = true;
      m.navigate(0);
      await redraw(t);
      await t.tap(find.bySemanticsIdentifier('ios.resource.1'));
      await redraw(t);
      expect(m.selected, {1});
      await t.tap(find.text('下载所选'));
      await redraw(t);
      expect(find.text('确认下载'), findsOneWidget);
      await t.binding.handlePopRoute();
      await redraw(t);
      m.navigate(1);
      await redraw(t);
      m.navigate(2);
      await redraw(t);
      expect(find.byType(cu.CupertinoSwitch), findsOneWidget);
    },
  );

  testWidgets(
    'A focused iPad ID field can be dismissed without a bottom inset',
    (t) async {
      final m = await mountIos(t, const Size(834, 1210));
      m.changeMode(1, focusInput: false);
      await redraw(t);
      final field = find.byType(cu.CupertinoSearchTextField);
      final dismiss = find.bySemanticsLabel('收起键盘');
      await t.enterText(field, '110542');
      await redraw(t);
      expect(t.view.viewInsets.bottom, 0);
      expect(m.focus.hasFocus, isTrue);
      expect(dismiss, findsOneWidget);
      expect(find.bySemanticsLabel('识别二维码'), findsNothing);
      await t.tap(dismiss);
      await redraw(t);
      expect(m.focus.hasFocus, isFalse);
      expect(m.query.text, '110542');
      expect(dismiss, findsNothing);
      expect(find.bySemanticsLabel('识别二维码'), findsOneWidget);
    },
  );

  testWidgets('A narrow iPad window keeps the non-modal ID keyboard', (
    t,
  ) async {
    final m = await mountIos(t, const Size(834, 1210));
    t.view.physicalSize = const Size(390, 844);
    m.changeMode(1, focusInput: false);
    await redraw(t);
    expect(find.text('资料库'), findsNothing);
    final field = find.byType(cu.CupertinoSearchTextField);
    expect(
      t.widget<cu.CupertinoSearchTextField>(field).keyboardType,
      const TextInputType.numberWithOptions(signed: true),
    );
  });

  for (final size in const [Size(390, 844), Size(834, 1210)]) {
    testWidgets(
      'A focused ID search releases its form and header during keyboard dismissal at $size',
      (t) async {
        final m = await mountIos(t, size);
        final field = find.byType(cu.CupertinoSearchTextField);
        final submit = find.bySemanticsIdentifier('ios.search.submit');
        m.changeMode(1, focusInput: false);
        await redraw(t);
        expect(
          t.widget<cu.CupertinoSearchTextField>(field).keyboardType,
          size.width >= 700
              ? const TextInputType.numberWithOptions(signed: true)
              : TextInputType.number,
        );
        await t.enterText(field, '110542');
        t.view.viewInsets = const FakeViewPadding(bottom: 340);
        await redraw(t);
        expect(m.focus.hasFocus, isTrue);
        expect(find.bySemanticsLabel('收起键盘'), findsOneWidget);

        await t.tap(submit);
        for (final bottom in [340.0, 273.5, 95.0, 0.0]) {
          t.view.viewInsets = FakeViewPadding(bottom: bottom);
          await t.pump(const Duration(milliseconds: 32));
          expect(m.detail, isTrue);
          expect(field, findsNothing);
          expect(submit, findsNothing);
          expect(find.bySemanticsLabel('收起键盘'), findsNothing);
          expect(find.bySemanticsLabel('返回'), findsOneWidget);
          if (size.width >= 700) {
            expect(find.bySemanticsLabel('隐藏侧栏'), findsOneWidget);
          }
        }
        await redraw(t);
        expect(m.focus.hasFocus, isFalse);
        await t.tap(find.bySemanticsIdentifier('ios.resource.1'));
        await redraw(t);
        expect(m.selected, {1});
        await t.tap(find.bySemanticsLabel('返回'));
        await redraw(t);
        expect(field, findsOneWidget);
        expect(submit, findsOneWidget);
        expect(m.query.text, '110542');
        expect(m.focus.hasFocus, isFalse);
      },
    );
  }

  testWidgets(
    'Direct ID lookup on a large iPad does not reserve an empty results pane',
    (t) async {
      final m = await mountIos(t, const Size(1194, 834));
      m.target = const SearchHit(id: '1', name: '测试', cover: '', suit: false);
      m.catalog = catalog();
      m.detail = true;
      m.navigate(0);
      await redraw(t);
      expect(find.text('搜索结果 (0)'), findsNothing);
      expect(find.text('资料库'), findsOneWidget);
      expect(find.byType(AppleBadge), findsOneWidget);
    },
  );

  testWidgets(
    'iPad hides and restores its sidebar without replacing the current draft',
    (t) async {
      final m = await mountIos(t, const Size(834, 1194));
      await t.enterText(find.byType(cu.CupertinoSearchTextField), '草稿');
      final before = t.getSize(find.byType(cu.CupertinoSearchTextField));
      await t.tap(find.bySemanticsLabel('隐藏侧栏'));
      await redraw(t);
      expect(find.text('资料库'), findsNothing);
      expect(
        t.getSize(find.byType(cu.CupertinoSearchTextField)).width,
        greaterThan(before.width),
      );
      await t.tap(find.bySemanticsLabel('显示侧栏'));
      await redraw(t);
      await t.tap(find.bySemanticsLabel('设置'));
      await redraw(t);
      await t.tap(find.text('深色'));
      await redraw(t);
      expect(m.settings.theme, 'dark');
      await t.tap(find.bySemanticsLabel('搜索'));
      await redraw(t);
      expect(find.text('资料库'), findsOneWidget);
      expect(m.query.text, '草稿');
      expect(m.tab, 0);
    },
  );

  testWidgets(
    'Search result, selection, confirmation and return preserve the catalog',
    (t) async {
      final m = await mountIos(t, const Size(390, 844));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await redraw(t);
      }

      await tap(find.text('BanG Dream!'));
      await tap(find.text('测试收藏集'));
      await tap(find.bySemanticsIdentifier('ios.resource.1'));
      await tap(find.text('下载所选'));
      expect(find.text('确认下载'), findsOneWidget);
      await tap(find.text('视频').last);
      await tap(find.text('下载 1 个文件'));
      expect(fixture.requested, [2]);
      expect(m.tab, 1);
      await tap(find.bySemanticsLabel('搜索').last);
      expect(m.selected, {1});
      expect(m.detail, isTrue);
      await t.dragFrom(const Offset(5, 260), const Offset(125, 0));
      await redraw(t);
      expect(m.detail, isFalse);
      expect(find.text('测试收藏集'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
    },
  );

  testWidgets(
    'Segment labels inherit readable foregrounds instead of the debug TextStyle',
    (t) async {
      final m = await mountIos(t, const Size(390, 844));
      void checkInk(String label) {
        final text = find.text(label).first;
        final rendered = t
            .widget<RichText>(
              find.descendant(of: text, matching: find.byType(RichText)),
            )
            .text
            .style!;
        final expected = ApplePalette.of(t.element(text), desktop: false);
        expect(rendered.color, expected.label);
        expect(rendered.decoration, TextDecoration.none);
      }

      checkInk('关键词');
      m.navigate(1);
      await redraw(t);
      checkInk('进行中');
      m.navigate(2);
      await redraw(t);
      await t.tap(find.text('深色'));
      await t.pumpAndSettle();
      checkInk('浅色');
    },
  );

  testWidgets(
    'The scope capsule moves continuously, including quick reversals',
    (t) async {
      final m = await mountIos(t, const Size(390, 844));
      final picker = find.byType(IosSegments);
      final pill = find.descendant(
        of: picker,
        matching: find.byKey(const ValueKey('ios-selection-pill')),
      );
      final decoration =
          t.widget<DecoratedBox>(pill).decoration as ShapeDecoration;
      expect(decoration.shape, isA<StadiumBorder>());
      final start = t.getRect(pill);
      await t.tap(find.descendant(of: picker, matching: find.text('装扮 ID')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 70));
      final middle = t.getRect(pill);
      expect(middle.left, greaterThan(start.left));
      expect(middle.left, lessThan(start.left + start.width * 2));
      expect(middle.size, start.size);
      expect(m.mode, 2);
      expect(m.focus.hasFocus, isFalse);
      await t.tap(find.descendant(of: picker, matching: find.text('收藏集 ID')));
      await t.pump();
      expect(t.getRect(pill).left, closeTo(middle.left, .5));
      await t.pump(const Duration(milliseconds: 280));
      expect(t.getRect(pill).left, closeTo(start.left + start.width, .5));
      expect(m.mode, 1);
    },
  );

  testWidgets('iPad sidebar selection slides and honors Reduce Motion', (
    t,
  ) async {
    await mountIos(t, const Size(834, 1194));
    final selected = find.byKey(const ValueKey('ios-selection-pill')).first;
    final start = t.getCenter(selected).dy;
    final settings = find.bySemanticsLabel('设置');
    final target = t.getCenter(settings).dy;
    await t.tap(settings);
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(t.getCenter(selected).dy, inExclusiveRange(start, target));
    await t.pump(const Duration(milliseconds: 280));
    expect(t.getCenter(selected).dy, closeTo(target, .5));
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await t.pump();
    await t.tap(find.bySemanticsLabel('搜索'));
    await t.pump();
    expect(t.getCenter(selected).dy, closeTo(start, .5));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Empty download action matches the primary label and returns to search',
    (t) async {
      final m = await mountIos(t, const Size(402, 874), records: const []);
      final search = find.descendant(
        of: find.byType(LiquidGlassCapsuleButton),
        matching: find.text('搜索'),
      );
      final primaryStyle = t.widget<Text>(search).style!;
      await t.tap(find.bySemanticsLabel('下载'));
      await redraw(t);
      final browse = find.text('浏览资源');
      final style = t.widget<Text>(browse).style!;
      expect(style.fontWeight, FontWeight.w600);
      expect(style.fontSize, 16);
      expect(style.fontWeight, primaryStyle.fontWeight);
      expect(style.fontSize, primaryStyle.fontSize);
      final action = find.ancestor(
        of: browse,
        matching: find.byType(cu.CupertinoButton),
      );
      expect(t.getSize(action).height, greaterThanOrEqualTo(44));
      await t.tap(browse);
      await redraw(t);
      expect(m.tab, 0);
      expect(find.byType(cu.CupertinoSearchTextField), findsOneWidget);
    },
  );

  testWidgets(
    'Library reveals at a fixed internal width and reverses without a jump',
    (t) async {
      final m = await mountIos(
        t,
        const Size(834, 1194),
        padding: const FakeViewPadding(top: 24, bottom: 20),
      );
      final sidebar = find.byKey(
        const ValueKey('ios-sidebar-reveal'),
        skipOffstage: false,
      );
      final field = find.byType(cu.CupertinoSearchTextField);
      final original = t.getRect(field);
      final open = t.getSize(sidebar).width;
      final labelWidth = t.getSize(find.text('资料库')).width;
      await t.tap(find.bySemanticsLabel('隐藏侧栏'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      final halfway = t.getSize(sidebar).width;
      expect(halfway, inExclusiveRange(0, open));
      expect(t.getRect(field).left, lessThan(original.left));
      expect(t.getSize(find.text('资料库')).width, closeTo(labelWidth, .5));
      await t.tap(find.bySemanticsLabel('显示侧栏'));
      await t.pump();
      expect(t.getSize(sidebar).width, closeTo(halfway, .5));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.getSize(sidebar).width, inExclusiveRange(halfway, open));
      await redraw(t);
      expect(t.getRect(field), original);
      expect(m.tab, 0);
      await t.tap(find.bySemanticsLabel('隐藏侧栏'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      t.view.physicalSize = const Size(390, 844);
      await redraw(t);
      expect(find.text('资料库'), findsNothing);
      expect(find.bySemanticsLabel('下载，3 项进行中'), findsOneWidget);
      t.view.physicalSize = const Size(1194, 834);
      await redraw(t);
      expect(find.bySemanticsLabel('显示侧栏'), findsOneWidget);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await t.pump();
      await t.tap(find.bySemanticsLabel('显示侧栏'));
      await t.pump();
      expect(t.getSize(sidebar).width, open);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'A resource has a 26pt circle, a 44pt target and a distinct mixed state',
    (t) async {
      final m = await mountIos(t, const Size(402, 874));
      m.catalog = catalog();
      m.detail = true;
      m.navigate(0);
      await redraw(t);
      final first = find.bySemanticsIdentifier('ios.resource.1');
      final group = find.bySemanticsIdentifier('ios.resource.0');
      final mark = find.byKey(const ValueKey('ios-selection-mark'));
      expect(t.getSize(first), const Size.square(44));
      expect(t.getSize(mark.first), const Size.square(26));
      // Tap the outer padding, not just the visible ink. This must not open
      // the row inspector or collapse its group.
      await t.tapAt(t.getTopLeft(first) + const Offset(3, 3));
      await redraw(t);
      expect(m.selected, {1});
      expect(m.checked(0), isNull);
      expect(find.byIcon(cu.CupertinoIcons.minus), findsOneWidget);
      expect(m.folded, isEmpty);
      await t.tap(group);
      await redraw(t);
      expect(m.checked(0), isTrue);
      expect(m.selected.length, 8);
      await t.tap(group);
      await redraw(t);
      expect(m.selected, isEmpty);
      expect(m.checked(0), isFalse);
    },
  );

  testWidgets(
    'The regular-width plan is centered, has full-row toggles and cancels safely',
    (t) async {
      final m = await mountIos(t, const Size(834, 1194));
      fixture.requested = null;
      m.catalog = catalog();
      m.detail = true;
      m.check(1);
      await redraw(t);
      await t.tap(find.text('下载所选'));
      await redraw(t);
      final kind = find.bySemanticsIdentifier('ios.file-kind.0');
      final bounds = t.getRect(kind);
      expect(bounds.width, lessThanOrEqualTo(540));
      expect(bounds.center.dx, closeTo(417, 1));
      expect(bounds.height, greaterThanOrEqualTo(44));
      expect(
        t.getSize(
          find.descendant(
            of: kind,
            matching: find.byKey(const ValueKey('ios-selection-mark')),
          ),
        ),
        const Size.square(26),
      );
      expect(find.text('下载 2 个文件'), findsOneWidget);
      await t.tapAt(Offset(bounds.right - 10, bounds.center.dy));
      await redraw(t);
      expect(find.text('下载 1 个文件'), findsOneWidget);
      await t.tapAt(Offset(bounds.left + 28, bounds.center.dy));
      await redraw(t);
      expect(find.text('下载 2 个文件'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('关闭'));
      await redraw(t);
      expect(find.text('确认下载'), findsNothing);
      expect(fixture.requested, isNull);
      expect(m.selected, {1});
    },
  );

  testWidgets(
    'Long file paths wrap without touching the next row or its separator',
    (t) async {
      final m = await mountIos(t, const Size(402, 874));
      const root = '收藏集-113818/收藏集/BanG Dream! ×小豆泥联动';
      const original = '$root/static/彩彩小豆泥Ⅰ.png';
      const watermark = '$root/static_watermarked/彩彩小豆泥Ⅰ.png';
      m.catalog = const CatalogView(
        version: 1,
        title: '文件布局',
        warnings: [],
        rows: [
          ResourceView(
            key: 'card',
            name: '彩彩小豆泥Ⅰ',
            depth: 0,
            width: 1242,
            height: 1863,
            assets: [
              AssetView(
                index: 34,
                kind: 0,
                label: '原图',
                format: 'PNG',
                relative: original,
                thumbnail: '',
              ),
              AssetView(
                index: 35,
                kind: 3,
                label: '水印图',
                format: 'PNG',
                relative: watermark,
                thumbnail: '',
              ),
            ],
          ),
        ],
      );
      m.detail = true;
      m.navigate(0);
      await redraw(t);
      await t.tap(find.text('彩彩小豆泥Ⅰ'));
      await redraw(t);
      for (final scale in [1.0, 1.6]) {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        await redraw(t);
        for (final (id, path) in [(34, original), (35, watermark)]) {
          final row = find.bySemanticsIdentifier('ios.asset.$id');
          final item = t.getRect(row);
          final content = find.byKey(ValueKey(path));
          final text = t.getRect(content);
          expect(item.bottom - text.bottom, greaterThanOrEqualTo(12));
          expect(text.height, greaterThan(30));
          final parts = t.widgetList<Text>(
            find.descendant(of: content, matching: find.byType(Text)),
          );
          expect(parts.map((e) => e.data).join(), path);
          expect(parts.last.data, '彩彩小豆泥Ⅰ.png');
          expect(parts.every((e) => e.maxLines == null), isTrue);
          expect(t.getSemantics(row).label, contains(path));
        }
      }
      await t.tap(find.bySemanticsLabel('关闭'));
      await redraw(t);
      expect(find.byKey(const ValueKey(original)), findsNothing);
    },
  );

  testWidgets('Compact search shortens the hint, not the typed text', (
    t,
  ) async {
    final m = await mountIos(t, const Size(402, 874), scale: 1.7);
    final field = find.byType(cu.CupertinoSearchTextField);
    expect(t.widget<cu.CupertinoSearchTextField>(field).placeholder, '关键词');
    await t.enterText(field, 'BanG Dream! ×小豆泥联动');
    t.platformDispatcher.textScaleFactorTestValue = 1;
    await redraw(t);
    expect(t.widget<cu.CupertinoSearchTextField>(field).placeholder, hints[0]);
    expect(m.query.text, 'BanG Dream! ×小豆泥联动');
  });

  // Exercise all four screens at accessibility sizes without network or native channels.
  for (final size in [
    const Size(320, 568),
    const Size(393, 852),
    const Size(740, 524),
    const Size(852, 390),
    const Size(1210, 834),
  ]) {
    for (final scale in [1.0, 1.6, 2.5, 3.1]) {
      testWidgets('Long CSV IDs, details and settings at $size × $scale', (
        t,
      ) async {
        final m = await mountIos(t, size, scale: scale);
        m.searched = true;
        m.mode = 3;
        m.total = 36;
        m.hits = List.generate(
          36,
          (i) => SearchHit(
            id: '12345678901$i',
            name: '春日限定 · 第 $i 辑',
            cover: '',
            suit: false,
          ),
        );
        m.navigate(0);
        await redraw(t);
        m.target = m.hits.first;
        m.catalog = catalog();
        m.detail = true;
        m.selectAll(true);
        await redraw(t);
        m.navigate(1);
        await redraw(t);
        m.navigate(2);
        await redraw(t);
        await t.dragFrom(
          Offset(size.width * 0.7, size.height * 0.6),
          const Offset(0, -300),
        );
        await redraw(t);
      });
    }
  }
}
