import 'dart:io';
import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/api.dart' show PreviewView;
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:collection_down/platforms/windows/detail.dart';
import 'package:collection_down/platforms/windows/downloads.dart';
import 'package:collection_down/platforms/windows/preview.dart';
import 'package:collection_down/platforms/windows/motion.dart' show ControlFill;
import 'package:collection_down/platforms/windows/transfer_row.dart';
import 'package:collection_down/shared/components.dart' show Cover;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show capture, export, fonts, item, mount;
import 'windows_interaction_test.dart' show DesktopFixture, key;

class _PreviewFixture extends DesktopFixture {
  final opened = <int>[];

  @override
  Future<PreviewView> crateApiGetPreview({
    required int version,
    required int index,
    required bool refresh,
  }) async {
    opened.add(index);
    return PreviewView(
      location: 'preview-$index.jpg',
      mirrors: const [],
      agent: '',
    );
  }
}

ResourceView _folder(String name, {int depth = 0, int? ownFiles}) =>
    ResourceView(
      name: name,
      key: name,
      depth: depth,
      width: 0,
      height: 0,
      assets: ownFiles == null ? const [] : item(ownFiles).assets,
    );

void _catalog(AppModel m, List<ResourceView> rows) {
  m.catalog = CatalogView(
    version: 1,
    title: '春日限定 · 收藏集',
    rows: rows,
    warnings: const [],
  );
  m.detail = true;
  m.selectRow(rows.indexWhere((r) => r.assets.isNotEmpty));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  final api = _PreviewFixture();
  setUpAll(() => RustLib.initMock(api: api));
  setUp(api.opened.clear);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Grid keeps sibling order, nested groups and their own files', (
    t,
  ) async {
    final root = GlobalKey();
    final m = await mount(
      t,
      desktop: true,
      size: const Size(1280, 1110),
      theme: 'dark',
      boundary: root,
    );
    _catalog(m, [
      _folder('纪念卡'),
      item(1),
      _folder('典藏卡', depth: 1, ownFiles: 2),
      item(3, depth: 2),
      item(4, depth: 2),
      item(5),
      _folder('表情包'),
      item(7),
    ]);
    await t.pumpAndSettle();
    Finder check(int index) => find.byWidgetPredicate(
      (w) =>
          w is f.Checkbox &&
          (w.semanticLabel ?? '').startsWith('选择${m.rows[index].name}'),
    );
    Future<void> tap(Finder target) async {
      await t.tap(target.first);
      await t.pumpAndSettle();
    }

    double top(int index) => t.getTopLeft(check(index)).dy;
    expect(top(0), lessThan(top(1)));
    expect(top(1), lessThan(top(2)));
    expect(top(2), lessThan(top(3)));
    expect(top(3), top(4));
    expect(top(4), lessThan(top(5)));
    expect(top(5), lessThan(top(6)));
    await tap(check(3));
    expect(m.selected, {3});
    expect(t.widget<f.Checkbox>(check(2)).checked, isNull);
    await tap(check(2));
    expect(m.selected, {2, 3, 4});
    expect(m.chosen, hasLength(6));
    expect(find.text('3 / 5 项'), findsOneWidget);
    expect(find.text('3 / 3 项'), findsOneWidget);
    await capture(t, root, 'winui-review/grid-nested');
    await tap(find.text('典藏卡'));
    expect(m.folded, {2});
    expect(check(3), findsNothing);
    await tap(check(0));
    expect(m.selected, {1, 2, 3, 4, 5});
    await tap(find.text('列表视图'));
    expect(m.folded, {2});
    expect(check(3), findsNothing);
    expect(t.widget<f.Checkbox>(check(0)).checked, isTrue);
    await tap(find.text('网格视图'));
    await tap(find.text('全部展开'));
    expect(check(3), findsOneWidget);
    await tap(find.text('全部折叠'));
    expect(m.visible, [0, 6]);
    await tap(find.text('全选'));
    expect(m.selected, {1, 2, 3, 4, 5, 7});
    await tap(check(0));
    expect(m.selected, {7});
    await tap(find.text('清空选择'));
    expect(m.selected, isEmpty);
    await key(t, LogicalKeyboardKey.keyA, ctrl: true);
    expect(m.selected, hasLength(m.selectable));
    await tap(find.text('全部展开'));
    expect(m.folded, isEmpty);
  }, variant: windows);

  testWidgets(
    'One preview target per file, gallery navigation and outside dismissal',
    (t) async {
      final root = GlobalKey();
      final model = await mount(
        t,
        desktop: true,
        size: const Size(1280, 800),
        boundary: root,
      );
      final frame = (await t.runAsync(() async {
        const sample = String.fromEnvironment('WINUI_TEST_IMAGE');
        if (export && sample.isNotEmpty) {
          final codec = await ui.instantiateImageCodec(
            File(sample).readAsBytesSync(),
          );
          try {
            return (await codec.getNextFrame()).image;
          } finally {
            codec.dispose();
          }
        }
        return createTestImage(width: 240, height: 360, cache: false);
      }))!;
      addTearDown(frame.dispose);
      final cache = PaintingBinding.instance.imageCache;
      for (int i = 0; i < 3; i++) {
        final provider = FileImage(File('preview-$i.jpg'));
        cache.putIfAbsent(
          provider,
          () => OneFrameImageStreamCompleter(
            SynchronousFuture(ImageInfo(image: frame.clone())),
          ),
        );
        addTearDown(() => cache.evict(provider));
      }
      final gallery = ResourceView(
        name: '春日列车',
        key: 'card',
        depth: 1,
        width: 1200,
        height: 1800,
        assets: [
          for (var i = 0; i < 3; i++)
            AssetView(
              index: i,
              kind: 0,
              label: ['默认', '原图', '预览图'][i],
              format: 'JPG',
              relative: '春日列车/插画-$i.jpg',
              thumbnail: '',
            ),
        ],
      );
      _catalog(model, [_folder('纪念卡'), gallery, item(4)]);
      await t.pumpAndSettle();
      final cardName = find
          .descendant(of: find.byType(ActionRow), matching: find.text('春日列车'))
          .first;
      await t.tap(cardName);
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(model.selected, {1});
      await t.tap(cardName);
      await t.pump(const Duration(milliseconds: 90));
      await t.tap(cardName);
      await t.pumpAndSettle();
      expect(api.opened, [0]);
      expect(model.selected, {1});
      await key(t, LogicalKeyboardKey.escape);
      api.opened.clear();
      final row = find.byKey(const ValueKey(('preview-file', 1)));
      expect(
        find.descendant(of: row, matching: find.byType(f.HoverButton)),
        findsOneWidget,
      );
      final trailingIcon = find.descendant(
        of: row,
        matching: find.byIcon(f.WindowsIcons.open_in_new_window),
      );
      expect(trailingIcon, findsOneWidget);
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(trailingIcon));
      await t.pumpAndSettle();
      final fill = find.descendant(of: row, matching: find.byType(ControlFill));
      expect(
        t.widget<ControlFill>(fill).color,
        t.element(row).colors.subtleFillColorSecondary,
      );
      await mouse.moveTo(Offset.zero);
      await t.pumpAndSettle();
      expect(t.widget<ControlFill>(fill).color, isNull);
      final checkbox = find.byType(f.Checkbox).at(1);
      final outside = t.getCenter(checkbox);
      await t.tap(trailingIcon);
      await t.pumpAndSettle();
      final preview = find.byType(PreviewWindow);
      expect(api.opened, [1]);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(preview, findsOneWidget);
      expect(
        find.descendant(of: preview, matching: find.byType(InteractiveViewer)),
        findsOneWidget,
      );
      final pixels = t.widget<RawImage>(
        find.descendant(of: preview, matching: find.byType(RawImage)),
      );
      expect(pixels.image, isNotNull);
      final area = t.getRect(preview);
      expect(area.width, lessThan(1280 * .7));
      expect(area.height, lessThan(800 * .85));
      expect(area.center.dx, closeTo(640, 1));
      expect(area.contains(outside), isFalse);
      await capture(t, root, 'winui-review/preview');
      await t.tapAt(area.center);
      await t.pumpAndSettle();
      expect(preview, findsOneWidget);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.arrowLeft);
      expect(api.opened, [1, 2, 0, 2]);
      expect(find.text('3 / 3'), findsOneWidget);
      await t.tapAt(outside);
      await t.pumpAndSettle();
      expect(preview, findsNothing);
      expect(model.selected, {1});
      expect(model.current, 1);
      await t.tap(find.text('原图'));
      await t.pumpAndSettle();
      expect(api.opened.last, 1);
      await key(t, LogicalKeyboardKey.escape);
      expect(preview, findsNothing);
      expect(row.hitTestable(), findsOneWidget);
      await t.tap(find.text('原图'));
      await t.pumpAndSettle();
      t.platformDispatcher.textScaleFactorTestValue = 2.25;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.view.physicalSize = const Size(464, 510);
      await t.pumpAndSettle();
      for (final command in ['上一项', '下一项', '放大', '缩小', '适应窗口', '关闭预览']) {
        expect(
          find
              .byWidgetPredicate((w) => w is Command && w.label == command)
              .hitTestable(),
          findsOneWidget,
          reason: command,
        );
      }
      await capture(t, root, 'winui-review/preview-narrow');
      await t.tapAt(const Offset(12, 250));
      await t.pumpAndSettle();
      expect(preview, findsNothing);
      expect(find.byType(Inspector), findsNothing);
      expect(model.selected, {1});
      expect(find.text('全选').hitTestable(), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'Floating download tools stay put and leave the last group accessible',
    (t) async {
      final root = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: const Size(1280, 740),
        theme: 'dark',
        boundary: root,
        taskData: [
          for (int i = 0; i < 50; i++)
            TaskView(
              id: '$i',
              path: '',
              relative: '收藏集-$i/春日限定/纪念卡 $i.png',
              uri: '',
              state: i.isEven ? 'running' : 'done',
              error: '',
              speed: 60000,
              total: 100000,
              written: 80000,
              created: i,
              frame: 0,
              frames: 0,
              fraction: i.isEven ? .8 : 1,
            ),
        ],
      );
      m.navigate(1);
      await t.pumpAndSettle();
      final tools = find.byKey(const ValueKey('download-tools'));
      final page = find.byKey(const PageStorageKey('downloads'));
      final scroll = t.widget<CustomScrollView>(page).controller!;
      final initial = t.getRect(tools);
      expect(initial.bottom, lessThan(t.getRect(page).bottom));
      expect(initial.center.dx, closeTo(t.getRect(page).center.dx, 1));
      expect(find.byType(TransferGroupCard).evaluate().length, lessThan(50));
      await capture(t, root, 'winui-review/downloads');
      scroll.jumpTo(680);
      await t.pumpAndSettle();
      expect(t.getRect(tools), initial);
      final sort = find.byType(WindowsPicker<TransferSort>);
      await t.tap(sort);
      await t.pumpAndSettle();
      await t.tap(find.text('文件名'));
      await t.pumpAndSettle();
      expect(
        t.widget<WindowsPicker<TransferSort>>(sort).value,
        TransferSort.name,
      );
      for (final size in [const Size(1280, 740), const Size(480, 540)]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        for (int i = 0; i < 3; i++) {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await t.pumpAndSettle();
        }
        expect(sort.hitTestable(), findsOneWidget);
        final last = find.byType(TransferGroupCard).last;
        expect(t.getRect(last).bottom, lessThanOrEqualTo(t.getRect(tools).top));
        expect(
          t.getRect(tools).left,
          greaterThanOrEqualTo(t.getRect(page).left),
        );
        expect(
          t.getRect(tools).right,
          lessThanOrEqualTo(t.getRect(page).right),
        );
      }
      await capture(t, root, 'winui-review/downloads-narrow');
    },
    variant: windows,
  );

  testWidgets(
    'Scrolling and resizing inside a column breakpoint reuse visible search cards',
    (t) async {
      final m = await mount(t, desktop: true, size: const Size(1280, 720));
      m.hits = List.generate(
        600,
        (i) =>
            SearchHit(id: '$i', name: '春日列车第 $i 弹', suit: i.isOdd, cover: ''),
      );
      m.searched = true;
      m.navigate(0);
      await t.pumpAndSettle();
      final view = find.byKey(const PageStorageKey('search'));
      final scroll = t.widget<CustomScrollView>(view).controller!;
      scroll.jumpTo(1850);
      await t.pumpAndSettle();
      final covers = find.byType(Cover);
      final before = t.widgetList<Cover>(covers).toSet();
      expect(before.length, inInclusiveRange(5, 40));
      for (int i = 1; i <= 10; i++) {
        scroll.jumpTo(1850 + i * 5);
        await t.pump(const Duration(milliseconds: 16));
        t.view.physicalSize = Size(1280 + i * 3.0, 720 + i * 2.0);
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pumpAndSettle();
      final after = t.widgetList<Cover>(covers).toSet();
      // Rebuilding the delegate on every scroll replaces all of these widgets.
      expect(
        before.intersection(after).length,
        greaterThan(before.length ~/ 2),
      );
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(m.searchOffset, closeTo(scroll.offset, .1));
    },
    variant: windows,
  );

  testWidgets(
    'Large grouped grid only builds visible cards and keeps bulk commands reachable',
    (t) async {
      final m = await mount(t, desktop: true, size: const Size(1240, 820));
      _catalog(m, [
        for (int group = 0; group < 100; group++) ...[
          _folder('分类 $group'),
          for (int i = 0; i < 20; i++) item(1 + group * 20 + i),
        ],
      ]);
      await t.pumpAndSettle();
      final cards = find.byType(Cover);
      expect(cards.evaluate().length, inInclusiveRange(5, 40));
      final page = find
          .descendant(
            of: find.byType(WindowsDetail),
            matching: find.byType(CustomScrollView),
          )
          .first;
      final scroll = t.widget<CustomScrollView>(page).controller!;
      scroll.jumpTo(2200);
      await t.pumpAndSettle();
      expect(find.text('全选').hitTestable(), findsOneWidget);
      await t.tap(find.text('全选'));
      await t.pumpAndSettle();
      expect(m.selected, hasLength(2000));
      expect(cards.evaluate().length, lessThan(45));
      await t.tap(find.text('全部折叠'));
      await t.pumpAndSettle();
      expect(m.visible, hasLength(100));
      expect(m.selected, hasLength(2000));
      await t.tap(find.text('清空选择'));
      await t.pumpAndSettle();
      expect(m.selected, isEmpty);
    },
    variant: windows,
  );
}
