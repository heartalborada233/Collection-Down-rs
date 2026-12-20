import 'dart:async';

import 'package:collection_down/core/bridge/api.dart';
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/shared/components.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show catalog, capture, export, fonts, mount, prefs;

SearchHit hit(int i, {bool? suit}) => SearchHit(
  id: '$i',
  name: i.isEven ? '春日列车 $i' : '从山谷到海岸的特别纪念版 $i',
  suit: suit ?? i.isOdd,
  cover: '',
);

class _SearchApi extends Fake implements RustLibApi {
  final requests = <(String, int)>[];
  final archiveRequests = <(String, int)>[];
  int indexLoads = 0, cancellations = 0;
  late Future<List<SearchHit>> Function(String, int) search;

  @override
  Future<List<SearchHit>> crateApiSearch({
    required String keyword,
    required int page,
  }) {
    requests.add((keyword, page));
    return search(keyword, page);
  }

  @override
  Future<String> crateApiLoadArchive({required bool refresh}) async {
    indexLoads++;
    return 'CSV';
  }

  @override
  Future<ArchivePage> crateApiSearchArchive({
    required String keyword,
    required int page,
  }) async {
    archiveRequests.add((keyword, page));
    final total = keyword.isEmpty ? 123 : 1;
    return ArchivePage(
      total: total,
      source: 'CSV',
      results: [
        for (int i = (page - 1) * 60; i < page * 60 && i < total; i++)
          hit(i, suit: false),
      ],
    );
  }

  @override
  void crateApiCancelQuery() => cancellations++;

  @override
  Future<CatalogView> crateApiGetCatalog({
    required String id,
    required String name,
    required bool suit,
  }) async => catalog();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  final api = _SearchApi();
  setUpAll(() => RustLib.initMock(api: api));
  setUp(() {
    api.requests.clear();
    api.archiveRequests.clear();
    api.indexLoads = api.cancellations = 0;
    api.search = (word, page) async => [
      for (var i = 0; i < 24 && page <= 2; i++) hit(24 * (page - 1) + i),
    ];
  });

  test('Bounded requests use the submitted query, deduplicate type and ID, and stop on repeated pages', () async {
    final m = AppModel(prefs())..query.text = '春日';
    addTearDown(m.dispose);
    final second = Completer<List<SearchHit>>();
    api.search = (_, p) async =>
        p == 1 ? [hit(3), hit(3), hit(4)] : second.future;
    await m.run();
    expect(m.hits.length, 2);
    m.query.text = '尚未提交';
    final pending = m.loadMore();
    await m.loadMore();
    expect(m.loadingMore, isTrue);
    expect(m.busy, isFalse);
    second.complete([hit(4), hit(3, suit: false), hit(5)]);
    await pending;
    expect(m.hits.map((h) => (h.id, h.suit)), [
      ('3', true),
      ('4', false),
      ('3', false),
      ('5', true),
    ]);
    await m.loadMore();
    await m.loadMore();
    expect(m.hasNext, isFalse);
    expect(m.hits.length, 4);
    expect(api.requests, [('春日', 1), ('春日', 2), ('春日', 3)]);
    expect(m.recent, [(0, '春日')]);
  });

  for (final action in ['replace', 'mode', 'details', 'pause', 'dispose']) {
    test(
      'Late continuation cannot overwrite results or the catalog after $action',
      () async {
        final m = AppModel(prefs())..query.text = '春日';
        final pending = Completer<List<SearchHit>>();
        api.search = (word, page) async =>
            page > 1 ? pending.future : [hit(word == '春日' ? 3 : 8)];
        await m.run();
        final more = m.loadMore();
        switch (action) {
          case 'replace':
            m.query.text = '海岸';
            await m.run();
          case 'mode':
            m.changeMode(2, focusInput: false);
          case 'details':
            await m.open(m.hits.single);
          case 'pause':
            m.cancel();
          case 'dispose':
            m.dispose();
        }
        expect(api.cancellations, 1);
        pending.complete([hit(456)]);
        await more;
        if (action == 'dispose') return;
        addTearDown(m.dispose);
        if (action == 'mode') {
          expect(m.hits, isEmpty);
          m.changeMode(0, focusInput: false);
        }
        if (action == 'details') {
          expect(m.catalog, isNotNull);
          m.back();
        }
        expect(m.hits.single.id, action == 'replace' ? '8' : '3');
        expect(m.loadingMore, isFalse);
        if (action == 'pause') {
          await m.loadMore();
          expect(api.requests.length, 2);
          await m.loadMore(retry: true);
          expect(m.hits.last.id, '456');
        }
      },
    );
  }

  final results = find.byKey(const PageStorageKey('search'));
  ScrollController scroll(WidgetTester t) =>
      t.widget<CustomScrollView>(results).controller!;
  Future<void> nearEnd(WidgetTester t) async {
    final position = scroll(t).position;
    scroll(t).jumpTo(position.maxScrollExtent - 12);
    await t.pumpAndSettle();
  }

  for (final motion in [true, false]) {
    testWidgets(
      'Windows · discrete wheel steps accumulate and reverse in place (motion=$motion)',
      (t) async {
        final m = await mount(
          t,
          desktop: true,
          size: const Size(1280, 720),
          appearance: WindowsAppearance(motion: motion),
        );
        m.hits = List.generate(48, (i) => hit(i));
        m.searched = true;
        m.navigate(0);
        await t.pumpAndSettle();
        Future<void> wheel(double delta) async {
          await t.sendEventToBinding(
            PointerScrollEvent(
              position: t.getCenter(results),
              scrollDelta: Offset(0, delta),
            ),
          );
          await t.pump();
        }

        final s = scroll(t);
        await wheel(100);
        await t.pump(const Duration(milliseconds: 75));
        if (motion) {
          expect(s.offset, inExclusiveRange(60, 95));
        } else {
          expect(s.offset, 100);
        }
        await wheel(100);
        await wheel(100);
        await t.pumpAndSettle();
        expect(s.offset, closeTo(300, .01));
        await wheel(150);
        await t.pump(const Duration(milliseconds: 50));
        final pivot = s.offset;
        await wheel(-60);
        await t.pumpAndSettle();
        expect(s.offset, closeTo(pivot - 60, .01));
        final before = s.offset;
        await wheel(5);
        expect(s.offset, closeTo(before + 5, .01));
        await wheel(100);
        s.jumpTo(0);
        await wheel(100);
        await t.pumpAndSettle();
        expect(s.offset, closeTo(100, .01));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  testWidgets(
    'Window resizing near the scrollbar threshold settles without oscillation',
    (t) async {
      final m = await mount(t, desktop: true, size: const Size(1280, 520));
      m.hits = List.generate(4, (i) => hit(i, suit: false));
      m.submitted = m.query.text = '列车';
      m.searched = true;
      m.navigate(0);
      await t.pumpAndSettle();
      final height = 520 + scroll(t).position.maxScrollExtent;
      expect(height, greaterThan(525));
      for (final delta in [-2, 0, 2, -2, 5]) {
        t.view.physicalSize = Size(1280, height + delta);
        final frames = await t.pumpAndSettle(
          const Duration(milliseconds: 50),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 2),
        );
        expect(frames, lessThan(16));
      }
      expect(scroll(t).position.maxScrollExtent, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  for (final desktop in [true, false]) {
    final os = desktop ? 'Windows' : 'Android';
    final size = desktop ? const Size(1280, 720) : const Size(360, 780);
    final variant = TargetPlatformVariant.only(
      desktop ? TargetPlatform.windows : TargetPlatform.android,
    );

    testWidgets(
      '$os · masonry appends in place, ends and restores position from details',
      (t) async {
        final key = GlobalKey();
        final m = await mount(
          t,
          desktop: desktop,
          size: size,
          theme: desktop ? 'dark' : 'light',
          boundary: key,
        );
        m.query.text = '列车';
        await m.run();
        await t.pumpAndSettle();
        expect(find.byType(SliverMasonryGrid), findsOneWidget);
        expect(find.text('上一页'), findsNothing);
        expect(find.text('下一页'), findsNothing);
        expect(api.requests, [('列车', 1)]);
        final tiles = find.byType(Cover);
        expect(
          t.getSize(tiles.first).height,
          greaterThan(t.getSize(tiles.at(1)).height),
        );
        expect(tiles.evaluate().length, lessThan(24));
        final ds = t
            .widget<SliverMasonryGrid>(find.byType(SliverMasonryGrid))
            .gridDelegate;
        final n = (ds as SliverSimpleGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
        expect(n, greaterThan(1));
        expect(
          t.getCenter(tiles.at(n)).dx,
          closeTo(t.getCenter(tiles.at(1)).dx, 1),
        );
        await capture(t, key, 'waterfall-$os');
        final before = scroll(t).position.maxScrollExtent - 12;
        await nearEnd(t);
        expect(m.hits, hasLength(48));
        expect(m.page, 2);
        expect(scroll(t).offset, greaterThan(before * .7));
        expect(
          desktop ? find.bySemanticsLabel('回到顶部') : find.byTooltip('回到顶部'),
          findsOneWidget,
        );
        final y = scroll(t).offset;
        final target = t.widget<Cover>(tiles.hitTestable().first).result!;
        await t.tap(tiles.hitTestable().first);
        await t.pumpAndSettle();
        expect(m.target, target);
        m.back();
        await t.pumpAndSettle();
        expect(scroll(t).offset, closeTo(y, .5));
        expect(
          tiles.hitTestable().evaluate().map((e) => (e.widget as Cover).result),
          contains(target),
        );
        await nearEnd(t);
        expect(m.hasNext, isFalse);
        expect(find.text('已显示全部 48 项'), findsOneWidget);
        await nearEnd(t);
        expect(api.requests, [('列车', 1), ('列车', 2), ('列车', 3)]);
        await t.tap(
          desktop ? find.bySemanticsLabel('回到顶部') : find.byTooltip('回到顶部'),
        );
        await t.pumpAndSettle();
        expect(scroll(t).offset, 0);
        expect(t.takeException(), isNull);
      },
      variant: variant,
    );

    testWidgets('$os · failure is local, no auto-retry, retry the same batch', (
      t,
    ) async {
      var fail = true;
      api.search = (_, p) async {
        if (p == 2 && fail) throw Exception('连接中断');
        return p == 1
            ? [hit(1)]
            : p == 2
            ? [hit(1), hit(7)]
            : [];
      };
      final m = await mount(t, desktop: desktop, size: size);
      m.query.text = '短';
      await m.run();
      await t.pumpAndSettle();
      expect(m.hits, hasLength(1));
      expect(m.error, isEmpty);
      expect(m.moreError, '连接中断');
      expect(api.requests, [('短', 1), ('短', 2)]);
      await t.ensureVisible(find.text('重试'));
      await t.pumpAndSettle();
      expect(api.requests.length, 2);
      fail = false;
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(m.hits.map((hit) => hit.id), ['1', '7']);
      expect(m.moreError, isEmpty);
      expect(api.requests.where((e) => e.$2 == 2), hasLength(2));
    }, variant: variant);

    testWidgets(
      '$os · 12 batches of mixed lengths, resizing at depth and query reset',
      (t) async {
        api.search = (keyword, page) async =>
            page > 12 ? [] : List.generate(20, (i) => hit(20 * (page - 1) + i));
        final m = await mount(t, desktop: desktop, size: size);
        m.query.text = '列车';
        await m.run();
        await t.pumpAndSettle();
        for (var i = 1; i <= 12; i++) {
          await nearEnd(t);
          expect(m.hits.length, i == 12 ? 240 : 20 * (i + 1));
          expect(m.searchOffset, isPositive);
        }
        expect(api.requests.length, 13);
        expect(m.hasNext, isFalse);
        expect(find.byType(Cover).evaluate().length, lessThan(40));
        final middle = scroll(t).position.maxScrollExtent / 2;
        scroll(t).jumpTo(middle);
        await t.pumpAndSettle();
        t.view.physicalSize = desktop
            ? const Size(640, 820)
            : const Size(800, 440);
        await t.pumpAndSettle();
        expect(find.byType(Cover).hitTestable(), findsWidgets);
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(find.byType(Cover).hitTestable(), findsWidgets);
        m.query.text = '重置';
        await m.run();
        await t.pumpAndSettle();
        expect(m.page, 1);
        expect(m.hits.length, 20);
        expect(scroll(t).offset, 0);
        expect(api.requests.last, ('重置', 1));
        expect(t.takeException(), isNull);
      },
      variant: variant,
    );

    testWidgets('$os · CSV scrolls through one index and resets on filter', (
      t,
    ) async {
      final m = await mount(t, desktop: desktop, size: size);
      m.changeMode(3, focusInput: false);
      await t.pumpAndSettle();
      expect(m.hits.length, 60);
      expect(find.byType(SliverMasonryGrid), findsNothing);
      await nearEnd(t);
      expect(m.hits.length, 120);
      await nearEnd(t);
      expect(m.hits.length, 123);
      expect(m.hasNext, isFalse);
      expect(api.indexLoads, 1);
      expect(api.archiveRequests, [('', 1), ('', 2), ('', 3)]);
      m.query.text = '筛选';
      m.changed('筛选');
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(m.hits.length, 1);
      expect(m.page, 1);
      expect(m.total, 1);
      expect(scroll(t).offset, 0);
      expect(api.archiveRequests.last, ('筛选', 1));
    }, variant: variant);
  }
}
