import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:collection_down/platforms/windows/detail.dart';
import 'package:collection_down/shared/thumbnail.dart';
import 'package:collection_down/platforms/windows/window_frame.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show capture, catalog, export, fonts, mount;
import 'windows_interaction_test.dart' show DesktopFixture, key, focused;
import 'windows_layout_test.dart' show draw;

const size = Size(1280, 720);
const dpi = 1.25;
final windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  setUpAll(() => RustLib.initMock(api: DesktopFixture()));

  Future<AppModel> launch(
    WidgetTester t,
    GlobalKey key, {
    Size screen = size,
  }) => mount(
    t,
    desktop: true,
    size: screen,
    dpi: dpi,
    boundary: key,
    theme: 'dark',
  );

  Future<void> shot(WidgetTester t, GlobalKey key, String name) =>
      capture(t, key, 'audit-125-$name', pixelRatio: dpi);

  void icons(WidgetTester t) {
    for (final icon in t.widgetList<Icon>(find.byType(Icon))) {
      if (icon.icon == null) continue;
      expect(icon.icon!.fontFamily, 'SegoeIcons', reason: icon.toString());
    }
  }

  testWidgets('Audit 01–05, 07–11, 13, 18–20 · dark desktop at 120 DPI', (
    t,
  ) async {
    final root = GlobalKey();
    final m = await launch(t, root);
    await draw(t);
    await shot(t, root, 'home');
    final field = find.byType(f.TextBox);
    final c = t.element(field);
    expect(c.fluent.brightness, Brightness.dark);
    expect(find.byType(WindowFrame), findsOneWidget);
    expect(find.text('Collection Down'), findsOneWidget);
    final pane = t
        .widget<f.NavigationView>(find.byType(f.NavigationView))
        .pane!;
    expect(pane.size!.openWidth, 240);
    expect(pane.size!.compactWidth, 48);
    final indicator = pane.indicator as f.StickyNavigationIndicator;
    expect(indicator.indicatorSize, 3);
    expect(40 - 2 * indicator.leftPadding, 16);
    expect(t.getTopLeft(find.byType(f.NavigationView)).dy, 48);
    final buttons = find.descendant(
      of: find.byType(WindowFrame),
      matching: find.byType(f.HoverButton),
    );
    final captions = buttons
        .evaluate()
        .map((e) => (e.renderObject as RenderBox).size)
        .where((size) => size == const Size(46, 48));
    expect(captions, hasLength(3));
    expect(find.byType(f.FilledButton), findsOneWidget);
    expect(t.getSize(field).height, closeTo(32, 1));
    expect(t.getSize(find.byType(f.FilledButton)).height, closeTo(32, 1));
    expect(t.getSize(find.byType(ViewSelector)).height, closeTo(32, 1));
    expect(c.fluent.accentColor.lighter, const Color(0xff60cdff));
    expect(c.colors.textOnAccentFillColorPrimary, const Color(0xff000000));
    expect(c.type.caption!.fontVariations, [
      const ui.FontVariation('opsz', 12),
    ]);
    expect(c.type.title!.fontWeight, FontWeight.w400);
    expect(c.type.body!.fontFamily, 'Segoe UI Variable');
    expect(c.type.body!.fontFamilyFallback, contains('Microsoft YaHei UI'));
    for (final style in [
      c.fluent.buttonTheme.defaultButtonStyle!,
      c.fluent.buttonTheme.filledButtonStyle!,
    ]) {
      final shape = style.shape!;
      for (final state in [
        <WidgetState>{},
        {WidgetState.hovered},
      ]) {
        final bevel = shape.resolve(state) as f.RoundedRectangleGradientBorder;
        expect(bevel.width, 1);
        expect((bevel.gradient as LinearGradient).colors.toSet(), hasLength(2));
      }
      expect(
        shape.resolve({WidgetState.disabled}),
        isA<RoundedRectangleBorder>(),
      );
      expect(
        shape.resolve({WidgetState.pressed}),
        isA<RoundedRectangleBorder>(),
      );
    }
    final base = c.colors.solidBackgroundFillColorBase;
    final layer = Color.alphaBlend(c.colors.layerFillColorDefault, base);
    final card = Color.alphaBlend(
      c.colors.cardBackgroundFillColorDefault,
      layer,
    );
    expect(layer.computeLuminance(), greaterThan(base.computeLuminance()));
    expect(card.computeLuminance(), greaterThan(layer.computeLuminance()));
    if (export) {
      final query = t.getRect(find.byType(Surface).first);
      await t.runAsync(() async {
        final boundary =
            root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: dpi);
        final bytes = (await img.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        Color pixel(double x, double y) {
          final index = ((y * dpi).floor() * img.width + (x * dpi).floor()) * 4;
          return Color.fromARGB(
            255,
            bytes.getUint8(index),
            bytes.getUint8(index + 1),
            bytes.getUint8(index + 2),
          );
        }

        expect(pixel(160, 420), base);
        expect(pixel(255, 400).r, closeTo(layer.r, 1 / 255));
        expect(
          pixel(query.center.dx, query.top + 12).r,
          closeTo(card.r, 1 / 255),
        );
        final marker = <(int, int)>[];
        for (int y = 60; y < 130; y++) {
          for (int x = 0; x < 26; x++) {
            final color = pixel(x / dpi, y / dpi);
            if (color.b - color.r > .25) marker.add((x, y));
          }
        }
        expect(marker.first.$1, greaterThanOrEqualTo(4 * dpi));
        expect(marker.map((p) => p.$1).toSet().length, closeTo(3 * dpi, 1));
        expect(marker.map((p) => p.$2).toSet().length, closeTo(16 * dpi, 1));
        img.dispose();
      });
    }
    icons(t);
    await t.enterText(find.byType(EditableText), '黎歌Neeko');
    await draw(t);
    expect(m.focus.hasFocus, isTrue);
    await shot(t, root, 'focus');
    m.navigate(1);
    await draw(t);
    icons(t);
    await shot(t, root, 'downloads');
    m.navigate(0);
    final data = catalog();
    m.target = const SearchHit(
      id: '106726',
      name: '黎歌Neeko',
      suit: false,
      cover: '',
    );
    m.catalog = CatalogView(
      version: data.version,
      title: '黎歌Neeko',
      rows: data.rows,
      warnings: const [],
    );
    m.detail = true;
    m.current = 1;
    m.check(1);
    await draw(t);
    icons(t);
    final identity = t.widget<Text>(find.text('黎歌Neeko'));
    expect(identity.style!.fontWeight, FontWeight.w400);
    final parts = (identity.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(parts.first.text, '黎歌');
    expect(parts.last.style!.fontWeight, FontWeight.w600);
    expect(
      find.descendant(of: find.byType(f.CommandBar), matching: find.text('刷新')),
      findsOneWidget,
    );
    expect(find.byType(Inspector), findsOneWidget);
    final check = find.byType(f.Checkbox).first;
    expect(t.getSize(check), const Size.square(20));
    final theme = f.CheckboxTheme.of(t.element(check));
    for (final shape in [
      theme.checkedDecoration,
      theme.uncheckedDecoration,
      theme.thirdstateDecoration,
    ]) {
      final d = shape!.resolve({}) as BoxDecoration;
      expect(d.borderRadius, BorderRadius.circular(4));
    }
    await shot(t, root, 'detail');
    await t.tap(find.text('下载所选'));
    await draw(t);
    expect(find.byType(Confirmation), findsOneWidget);
    icons(t);
    await shot(t, root, 'confirm');
  }, variant: windows);

  testWidgets('Audit 06, 12, 14–17, 21 · fields, popup anchor and save state', (
    t,
  ) async {
    final root = GlobalKey();
    final m = await launch(t, root);
    m.navigate(2);
    await draw(t);
    await shot(t, root, 'settings');
    icons(t);
    final cards = find.byType(Surface);
    expect(cards, findsNWidgets(7));
    final first = t.getRect(cards.first);
    expect(first.height, inInclusiveRange(58.0, 68.0));
    expect(t.widget<Surface>(cards.first).radius, 4);
    expect(t.getRect(cards.at(2)).top - t.getRect(cards.at(1)).bottom, 4);
    final combo = find.byType(WindowsPicker<String>);
    final rect = t.getRect(combo);
    expect(rect.width, greaterThanOrEqualTo(120));
    expect(rect.height, closeTo(32, 1));
    expect(find.byType(f.NumberBox<int>), findsNWidgets(3));
    expect(
      t.getSize(find.byType(f.NumberBox<int>).first).height,
      closeTo(32, 1),
    );
    expect(find.text('关'), findsOneWidget);
    expect(find.text('保存设置'), findsNothing);
    expect(find.text('撤销更改'), findsNothing);
    await t.tap(find.byType(f.ToggleSwitch));
    await draw(t);
    expect(find.text('开'), findsOneWidget);
    expect(m.settings.overwrite, isTrue);
    await shot(t, root, 'changed');
    await t.tap(find.byType(f.ToggleSwitch));
    await draw(t);
    expect(find.text('关'), findsOneWidget);
    await t.tap(combo);
    await t.pumpAndSettle();
    final popupItem = find.text('深色').last;
    expect(find.text('浅色'), findsOneWidget);
    final center = t.getCenter(popupItem);
    expect(center.dy, closeTo(rect.center.dy, 4));
    await shot(t, root, 'popup');
    await t.tap(find.text('浅色'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(t.getCenter(find.text('深色').last).dy, closeTo(center.dy, 2));
    await draw(t);
    expect(find.text('浅色'), findsOneWidget);
    expect(m.settings.theme, "light");
    expect(t.getRect(combo), rect);
    t.view.physicalSize = const Size(2560, 1440) * dpi;
    await draw(t);
    expect(t.getSize(cards.first).width, 1000);
    expect(t.getTopLeft(cards.first).dx, first.left);
  }, variant: windows);

  testWidgets(
    'Thumbnails · simultaneous decodes expose at most two stills per frame',
    (t) async {
      final frame = (await t.runAsync(
        () => createTestImage(width: 64, height: 48, cache: false),
      ))!;
      addTearDown(frame.dispose);
      final provider = MemoryImage(Uint8List.fromList([101, 22, 35]));
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: frame.clone())),
        ),
      );
      addTearDown(() => cache.evict(provider));
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (int n = 0; n < 7; n++)
                SizedBox.square(
                  dimension: 72,
                  child: CoverThumbnail(
                    provider: provider,
                    fit: BoxFit.cover,
                    placeholder: const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
        ),
      );
      expect(find.byType(RawImage), findsNothing);
      for (int i = 1; i <= 3; i++) {
        await t.pump();
        expect(find.byType(RawImage), findsNWidgets(2 * i));
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
    variant: windows,
  );

  test('Audit 22 · nine native resolutions in the runner icon', () {
    final contents = ByteData.sublistView(
      File('windows/runner/resources/app_icon.ico').readAsBytesSync(),
    );
    expect(contents.getUint16(2, Endian.little), 1);
    final count = contents.getUint16(4, Endian.little);
    final sizes = <int>[];
    for (int i = 0; i < count; i++) {
      final entry = 6 + i * 16;
      final width = contents.getUint8(entry);
      sizes.add(width == 0 ? 256 : width);
      expect(contents.getUint8(entry + 1), width);
      final offset = contents.getUint32(entry + 12, Endian.little);
      expect(contents.getUint32(offset), 0x89504e47);
      expect(contents.getUint32(offset + 16), sizes.last);
    }
    expect(sizes, [16, 20, 24, 32, 40, 48, 64, 128, 256]);
  });

  testWidgets(
    'Release 01–02, 08 · mouse dismissal hides rings, keys restore them and pick a theme',
    (t) async {
      final root = GlobalKey();
      final m = await launch(t, root);
      Finder command(String name) =>
          find.byWidgetPredicate((w) => w is Command && w.label == name);
      expect(
        t.getCenter(command('返回搜索')).dx,
        lessThan(t.getCenter(command('导航菜单')).dx),
      );
      expect(t.widget<Command>(command('返回搜索')).invoke, isNull);
      m.navigate(2);
      await t.pumpAndSettle();
      final picker = find.byType(WindowsPicker<String>);
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      Future<void> click(Offset point) async {
        await mouse.moveTo(point);
        await mouse.down(point);
        await t.pump(const Duration(milliseconds: 70));
        await mouse.up();
        await t.pumpAndSettle();
      }

      await click(t.getCenter(picker));
      expect(find.text('跟随系统'), findsOneWidget);
      await click(t.getCenter(find.text('设置').last));
      expect(find.text('跟随系统'), findsNothing);
      expect(m.settings.theme, 'dark');
      expect(
        f.FocusTheme.of(t.element(picker)).primaryBorder!.style,
        BorderStyle.none,
      );
      expect(focused(picker), isTrue);
      await shot(t, root, 'mouse-close');
      await key(t, LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(find.text('浅色'), findsOneWidget);
      final style = f.FocusTheme.of(t.element(picker));
      expect(style.primaryBorder!.width, 2);
      expect(style.secondaryBorder!.width, 1);
      await key(t, LogicalKeyboardKey.home);
      await key(t, LogicalKeyboardKey.escape);
      expect(m.settings.theme, 'dark');
      await key(t, LogicalKeyboardKey.enter);
      await key(t, LogicalKeyboardKey.arrowUp);
      await key(t, LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(m.settings.theme, 'light');
      expect(focused(picker), isTrue);
      expect(
        t.element(picker).colors.textFillColorPrimary,
        const Color(0xff1b1b1b),
      );
      await key(t, LogicalKeyboardKey.f4);
      await key(t, LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(
        focused(find.text('选择目录')),
        isTrue,
        reason: FocusManager.instance.primaryFocus?.toString(),
      );
      await key(t, LogicalKeyboardKey.tab, shift: true);
      expect(focused(picker), isTrue);
      await key(t, LogicalKeyboardKey.f4);
      await key(t, LogicalKeyboardKey.tab, shift: true);
      await t.pumpAndSettle();
      expect(focused(picker), isFalse);
      await key(t, LogicalKeyboardKey.tab);
      expect(focused(picker), isTrue);
      expect(find.text('深色'), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'Release 05–07, 12–14, 20 · accent, hover, pressed, and control geometry',
    (t) async {
      final root = GlobalKey();
      final m = await launch(t, root);
      final text = find.byType(f.TextBox);
      final c = t.element(text);
      final field = t.widget<f.TextBox>(text);
      expect(field.cursorWidth, 1.5);
      expect(field.showCursor, isTrue);
      expect(
        t.getSize(find.widgetWithText(f.Button, '二维码')).height,
        closeTo(32, 1),
      );
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await t.tap(text);
      await t.pump(const Duration(milliseconds: 80));
      await mouse.moveTo(t.getCenter(find.text('收藏集 ID')));
      await t.pump(const Duration(milliseconds: 180));
      await shot(t, root, 'segment-hover');
      final normal = c.fluent.buttonTheme.defaultButtonStyle!;
      final filled = c.fluent.buttonTheme.filledButtonStyle!;
      expect(
        normal.backgroundColor!.resolve({}),
        c.colors.controlFillColorDefault,
      );
      expect(
        normal.backgroundColor!.resolve({WidgetState.hovered}),
        c.colors.controlFillColorSecondary,
      );
      expect(
        normal.backgroundColor!.resolve({WidgetState.pressed}),
        c.colors.controlFillColorTertiary,
      );
      expect(
        normal.foregroundColor!.resolve({WidgetState.pressed}),
        c.secondary,
      );
      final bg = filled.backgroundColor!;
      expect(
        bg.resolve({WidgetState.hovered})!.computeLuminance(),
        greaterThan(bg.resolve({})!.computeLuminance()),
      );
      expect(
        bg.resolve({WidgetState.pressed})!.computeLuminance(),
        lessThan(bg.resolve({})!.computeLuminance()),
      );
      expect(
        filled.foregroundColor!.resolve({WidgetState.pressed})!.a,
        closeTo(.7, .01),
      );
      m.navigate(2);
      await t.pumpAndSettle();
      final picker = t.getRect(find.byType(WindowsPicker<String>));
      for (final num in find.byType(f.NumberBox<int>).evaluate()) {
        final box = (num.renderObject as RenderBox);
        expect((num.widget as f.NumberBox<int>).textAlign, TextAlign.start);
        expect(box.size.width, picker.width);
        expect(box.size.height, closeTo(32, 1));
        expect(box.localToGlobal(Offset.zero).dx, picker.left);
      }
    },
    variant: windows,
  );

  testWidgets(
    'Release 09,16 · wide settings keep the thumb on the viewport edge',
    (t) async {
      final root = GlobalKey();
      final m = await launch(t, root, screen: const Size(1920, 660));
      m.navigate(2);
      await t.pumpAndSettle();
      final settings = find.byKey(const PageStorageKey('settings'));
      final bar = find
          .descendant(of: settings, matching: find.byType(RawScrollbar))
          .first;
      final bounds = t.getRect(bar);
      expect(bounds.right, greaterThan(1860));
      final first = t.getRect(find.byType(Surface).first);
      expect(first.width, 1000);
      expect(t.widget<RawScrollbar>(bar).thickness, 3);
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(bounds.centerRight - const Offset(13, 0));
      await t.pumpAndSettle();
      expect(t.widget<RawScrollbar>(bar).thickness, 6);
      expect(t.widget<RawScrollbar>(bar).trackVisibility, isTrue);
      expect(t.getRect(find.byType(Surface).first), first);
      await shot(t, root, 'wide');
      await mouse.moveTo(bounds.centerRight - const Offset(15, 0));
      await t.pumpAndSettle();
      expect(t.widget<RawScrollbar>(bar).thickness, 3);
    },
    variant: windows,
  );

  testWidgets(
    'Settings reclaim the entire rail width on collapse and restore it on expansion',
    (t) async {
      final root = GlobalKey();
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      const scale = 1.5;
      final m = await mount(
        t,
        desktop: true,
        size: const Size(1268, 714),
        dpi: scale,
        boundary: root,
        theme: 'system',
      );
      m.navigate(2);
      await t.pumpAndSettle();
      final button = find.byWidgetPredicate(
        (w) => w is Command && w.label == '导航菜单',
      );
      final page = find.byKey(const PageStorageKey('settings'));
      final cards = find.byType(Surface);
      final first = cards.first;
      final initial = t.getRect(first);
      expect(t.getRect(page).width - initial.width, inInclusiveRange(0, 10));
      await capture(t, root, 'audit-150-expanded', pixelRatio: scale);
      Future<void> toggle() async {
        await t.tap(button);
        await t.pumpAndSettle();
      }

      await toggle();
      final folded = t.getRect(first);
      expect(cards, findsNWidgets(7));
      expect(
        t.getRect(cards.last).bottom,
        lessThanOrEqualTo(t.getRect(page).bottom),
      );
      expect(find.text('清理缓存').hitTestable(), findsOneWidget);
      final number = find.byType(f.NumberBox<int>).first;
      final pickerText = t.widget<Text>(find.text('跟随系统'));
      expect(pickerText.textAlign, TextAlign.start);
      expect(
        t.getRect(number).right,
        t.getRect(find.byType(WindowsPicker<String>)).right,
      );
      await capture(t, root, 'audit-150-folded', pixelRatio: scale);
      expect(initial.left - folded.left, closeTo(192, 1));
      expect(folded.width - initial.width, closeTo(192, 1));
      expect(folded.right, closeTo(initial.right, 1));
      expect(t.getRect(page).right - folded.right, inInclusiveRange(0, 10));
      for (int i = 1; i < cards.evaluate().length; i++) {
        expect(t.getRect(cards.at(i)).right, closeTo(folded.right, 1));
      }
      await toggle();
      expect(t.getRect(first), initial);
      t.view.physicalSize = const Size(1920, 1080) * scale;
      await t.pumpAndSettle();
      expect(t.getSize(first).width, 1000);
      await toggle();
      expect(
        t.getRect(page).right - t.getRect(first).right,
        inInclusiveRange(0, 10),
      );
      await toggle();
      expect(t.getSize(first).width, 1000);
    },
    variant: windows,
  );

  for (final size in [
    const Size(1268, 714),
    const Size(1920, 1080),
    const Size(1440, 580),
  ]) {
    testWidgets(
      'Pane motion keeps labels, badges and settings in sync at $size',
      (t) async {
        final m = await mount(
          t,
          desktop: true,
          size: size,
          dpi: 1.5,
          theme: 'dark',
        );
        m.navigate(2);
        await t.pumpAndSettle();
        final menu = find.byWidgetPredicate(
          (w) => w is Command && w.label == '导航菜单',
        );
        final card = find.byType(Surface).first;
        final picker = find.byType(WindowsPicker<String>);
        final icon = find.byIcon(f.WindowsIcons.settings);
        final badge = find.byType(f.InfoBadge);
        final title = find.text('搜索');
        final input = find.byType(EditableText).first;
        final editing = t.state(input);
        final startIcon = t.getCenter(icon);
        final expanded = t.getRect(card);
        final expandedBadge = t.getCenter(badge);
        await t.tap(menu);
        await t.pumpAndSettle();
        final compact = t.getRect(card);
        final compactBadge = t.getCenter(badge);
        await t.tap(menu);
        await t.pumpAndSettle();
        expect(t.getRect(card), expanded);
        expect(expanded.left - compact.left, closeTo(192, .01));
        expect(expandedBadge.dx, greaterThan(compactBadge.dx));
        final inset = expanded.right - t.getRect(picker).right;
        var last = expanded;
        var lastBadge = expandedBadge;
        Future<void> toggle({required bool closing, int frames = 18}) async {
          await t.tap(menu);
          final origin = last.left;
          for (var i = 0; i <= frames; ++i) {
            await t.pump(Duration(milliseconds: i == 0 ? 0 : 16));
            final next = t.getRect(card);
            final nextBadge = t.getCenter(badge);
            if (i == 0) {
              expect(next, last, reason: 'No jump on the toggle frame');
              expect(nextBadge.dx, closeTo(lastBadge.dx, .1));
            }
            if (i == 1) {
              expect(
                (next.left - origin).abs(),
                lessThan(4),
                reason: 'Ease into motion',
              );
            }
            // The 250 ms curve accelerates gently, then spends the
            // second half settling into the destination. Check both
            // directions, including a reversal from a partial position.
            if (i == 4 || i == 8 || i == 12) {
              final target = closing ? compact : expanded;
              final fraction = (next.left - origin) / (target.left - origin);
              final expected = switch (i) {
                4 => .18,
                8 => .66,
                _ => .94,
              };
              expect(fraction, closeTo(expected, .012));
            }
            if (i == 15) {
              final target = closing ? compact : expanded;
              expect(
                next.left,
                closeTo(target.left, 2),
                reason: 'Ease to rest',
              );
            }
            final progress =
                (expanded.left - next.left) / (expanded.left - compact.left);
            expect(progress, inInclusiveRange(-.001, 1.001));
            expect(
              next.right,
              closeTo(
                expanded.right + (compact.right - expanded.right) * progress,
                .1,
              ),
            );
            expect(next.top, expanded.top);
            expect(next.bottom, expanded.bottom);
            expect(t.getRect(picker).right, closeTo(next.right - inset, .1));
            expect(t.getCenter(icon), startIcon);
            expect(t.state(input), same(editing));
            if (progress < .20) expect(title, findsOneWidget);
            if (progress > .99) expect(title, findsNothing);
            final direction = closing ? 1 : -1;
            expect(
              (last.left - next.left) * direction,
              inInclusiveRange(-.1, 32.0),
            );
            expect(
              (lastBadge.dx - nextBadge.dx) * direction,
              inInclusiveRange(-.1, 36.0),
            );
            last = next;
            lastBadge = nextBadge;
          }
        }

        await toggle(closing: true);
        expect(last, compact);
        await toggle(closing: false);
        expect(last, expanded);
        await toggle(closing: true, frames: 7);
        expect(last.left, inExclusiveRange(compact.left, expanded.left));
        await toggle(closing: false);
        expect(last, expanded);
      },
      variant: windows,
    );
  }

  testWidgets(
    'With motion disabled a pane toggle has no intermediate positions',
    (t) async {
      final m = await mount(
        t,
        desktop: true,
        size: const Size(1600, 900),
        appearance: const WindowsAppearance(motion: false),
      );
      m.navigate(2);
      await t.pumpAndSettle();
      final menu = find.byWidgetPredicate(
        (w) => w is Command && w.label == '导航菜单',
      );
      final card = find.byType(Surface).first;
      final start = t.getRect(card);
      await t.tap(menu);
      await t.pump();
      expect(t.getRect(card), start);
      await t.pump(const Duration(milliseconds: 2));
      expect(t.getRect(card).left, start.left - 192);
      expect(t.getRect(card).right, 1600 - 32);
      await t.tap(menu);
      await t.pump();
      expect(t.getRect(card).left, start.left - 192);
      await t.pump(const Duration(milliseconds: 2));
      expect(t.getRect(card), start);
      await t.pumpAndSettle();
      expect(t.getRect(card), start);
    },
    variant: windows,
  );
}
