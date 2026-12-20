import 'dart:async';

import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:collection_down/platforms/windows/scrolling.dart';
import 'package:collection_down/platforms/windows/detail.dart';
import 'package:collection_down/platforms/windows/transfer_row.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show capture, catalog, export, fonts, mount, task;

const contrast = WindowsAppearance(
  colors: {
    'window': 0xff101820,
    'text': 0xfffff9e6,
    'disabled': 0xffb9bcbd,
    'button': 0xff101820,
    'buttonText': 0xfffff9e6,
    'highlight': 0xffffdf38,
    'highlightText': 0xff101820,
  },
);

const longName = '绚烂舞台上的收藏集与装扮 · 生日特别版「走过无数晴天与雨天的星光纪念册」第 1234567890 弹';

Future<void> draw(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
}

void showRecord(AppModel m) {
  final data = catalog();
  m.target = const SearchHit(
    id: '18446744073709551615',
    name: longName,
    suit: false,
    cover: '',
  );
  m.catalog = CatalogView(
    version: data.version,
    title: longName,
    rows: data.rows,
    warnings: const [],
  );
  m.detail = true;
  m.current = 1;
  m.check(1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  for (final (id, width, height, dpi, text, high)
      in <(String, double, double, double, double, bool)>[
        ('default', 1280, 720, 1, 1, false),
        ('dpi150', 1280, 720, 1.5, 1, false),
        ('dpi200', 1280, 720, 2, 1, false),
        ('dpi250', 1280, 720, 2.5, 1, false),
        ('text150', 1280, 720, 1, 1.5, false),
        ('text225', 1280, 720, 1, 2.25, false),
        ('tall', 520, 960, 1, 1.5, false),
        ('narrow', 464, 462, 1, 2.25, false),
        ('contrast', 1280, 720, 1, 1, true),
        ('contrast225', 480, 740, 1, 2.25, true),
      ]) {
    testWidgets('Windows $id · $width x $height, DPR $dpi, text $text', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final boundary = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: Size(width, height),
        dpi: dpi,
        boundary: boundary,
        appearance: high ? contrast : const WindowsAppearance(),
      );
      final c = t.element(find.byType(ViewSelector).first);
      expect(MediaQuery.sizeOf(c), Size(width, height));
      expect(MediaQuery.devicePixelRatioOf(c), dpi);
      expect(MediaQuery.textScalerOf(c).scale(16), 16 * text);
      expect(c.contrast, high);
      if (high) {
        expect(c.cardBorder.width, 2);
        expect(c.colors.textFillColorPrimary, const Color(0xfffff9e6));
        expect(c.colors.solidBackgroundFillColorBase, const Color(0xff101820));
      }
      Future<void> shot(String page) async {
        if (dpi == 1) await capture(t, boundary, 'lob-$id-$page');
      }

      await shot('search');
      m.hits = List.generate(
        90,
        (i) => SearchHit(
          id: '18446744073709551615',
          name: '$longName $i',
          suit: i.isOdd,
          cover: '',
        ),
      );
      m.submitted = m.query.text = '生日';
      m.searched = true;
      m.navigate(0);
      await draw(t);
      await shot('results');
      showRecord(m);
      await draw(t);
      await shot('detail');
      m.navigate(1);
      await draw(t);
      await shot('downloads');
      m.navigate(2);
      await draw(t);
      await shot('settings');
      await t.ensureVisible(find.text('清理缓存'));
      await draw(t);
      expect(find.text('清理缓存').hitTestable(), findsOneWidget);
      expect(find.text('保存设置'), findsNothing);
    });
  }

  testWidgets('Both sides of navigation, record and queue layout transitions', (
    t,
  ) async {
    final m = await mount(t, desktop: true, size: const Size(1280, 720));
    Future<void> resize(double w) async {
      t.view.physicalSize = Size(w, 780);
      await draw(t);
    }

    for (final width in [640.0, 641.0, 1007.0, 1008.0]) {
      await resize(width);
      final nav = t.widget<f.NavigationView>(find.byType(f.NavigationView));
      expect(
        nav.pane!.displayMode,
        width <= 640
            ? f.PaneDisplayMode.minimal
            : width < 1008
            ? f.PaneDisplayMode.compact
            : f.PaneDisplayMode.expanded,
      );
    }
    showRecord(m);
    await draw(t);
    for (final width in [797.0, 798.0]) {
      await resize(width);
      expect(
        find.byType(Inspector),
        width == 797 ? findsNothing : findsOneWidget,
      );
    }
    m.navigate(1);
    await draw(t);
    for (final width in [1054.0, 1060.0]) {
      await resize(width);
      // Wide layout places group actions inline beside the header ActionRow;
      // narrow layout stacks them beneath it.
      expect(find.byType(TransferGroupCard), findsOneWidget);
      final headerRect = t.getRect(
        find.descendant(
          of: find.byType(TransferGroupCard),
          matching: find.byType(ActionRow),
        ).first,
      );
      final removeRect = t.getRect(
        find.bySemanticsLabel(RegExp('移除记录')).first,
      );
      if (width == 1054) {
        expect(removeRect.top, greaterThanOrEqualTo(headerRect.bottom));
      } else {
        expect(removeRect.center.dy, lessThan(headerRect.bottom));
      }
    }
    await t.tap(find.textContaining('已完成').first);
    await draw(t);
    expect(
      t.getRect(find.byType(TransferGroupCard)).height,
      lessThanOrEqualTo(60),
    );
  });

  testWidgets(
    'A vertical scrollbar has a gutter only for overflowing content',
    (t) async {
      final m = await mount(t, desktop: true, size: const Size(1280, 875));
      double inset() =>
          WindowsScrollBehavior.insetOf(t.element(find.byType(ViewSelector)));
      expect(inset(), 0);
      m.hits = List.generate(
        80,
        (i) => SearchHit(id: '$i', name: '集合 $i', suit: true, cover: ''),
      );
      m.searched = true;
      m.navigate(0);
      await draw(t);
      expect(inset(), 10);
      m.clearSearch();
      await draw(t);
      expect(inset(), 0);
    },
  );

  testWidgets(
    'Windows empty, loading, failed and filtered queue are distinct',
    (t) async {
      final stream = StreamController<List<TaskView>>();
      addTearDown(stream.close);
      final key = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: const Size(1200, 780),
        stream: stream.stream,
        boundary: key,
      );
      m.navigate(1);
      await draw(t);
      expect(find.byType(f.ProgressRing), findsOneWidget);
      await capture(t, key, 'lob-wait');
      stream.add([]);
      await draw(t);
      expect(find.text('还没有下载任务'), findsOneWidget);
      await capture(t, key, 'lob-empty');
      stream.add([task(1, 'running')]);
      await draw(t);
      await t.tap(find.text('失败  0'));
      await draw(t);
      expect(find.text('没有失败的下载'), findsOneWidget);
      await capture(t, key, 'lob-filtered');
      await t.tap(find.text('清除筛选'));
      await draw(t);
      expect(find.text('下载中'), findsOneWidget);
      stream.addError(Exception('无法读取任务记录'));
      await draw(t);
      expect(find.byType(f.InfoBar), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      await capture(t, key, 'lob-error');
    },
  );
}
