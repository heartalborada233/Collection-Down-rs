import 'dart:async';
import 'dart:typed_data';

import 'package:collection_down/core/bridge/api.dart';
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/features/downloads.dart';
import 'package:collection_down/features/search.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show mount, catalog, redraw;

class Fixture extends Fake implements RustLibApi {
  int cancelled = 0;
  List<int>? requested;
  Completer<List<SearchHit>>? pending;

  @override
  void crateApiCancelQuery() => cancelled++;

  @override
  Future<List<SearchHit>> crateApiSearch({
    required String keyword,
    required int page,
  }) async {
    if (pending != null) return pending!.future;
    expect(keyword, 'BanG Dream!');
    return const [
      SearchHit(id: '110542', name: '测试收藏集', suit: false, cover: ''),
    ];
  }

  @override
  Future<CatalogView> crateApiGetCatalog({
    required String id,
    required String name,
    required bool suit,
  }) async {
    expect(id, '110542');
    return catalog();
  }

  @override
  Future<DownloadPlan> crateApiPrepareDownload({
    required int version,
    required List<int> indices,
  }) async {
    expect(version, 1);
    expect(indices, [2, 3]);
    return DownloadPlan(
      counts: Uint32List.fromList([1, 1, 0, 0, 0]),
      directory: 'Collection Down/收藏集-110542',
    );
  }

  @override
  Future<int> crateApiEnqueueDownloads({
    required int version,
    required List<int> indices,
  }) async {
    requested = indices;
    return indices.length;
  }
}

void main() {
  final fixture = Fixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  setUp(() {
    fixture.requested = null;
    fixture.pending = null;
    fixture.cancelled = 0;
  });

  for (final desktop in [true, false]) {
    testWidgets(
      '${desktop ? 'Fluent' : 'Material'} search, select, confirm type and return to details',
      (tester) async {
        final m = await mount(
          tester,
          desktop: desktop,
          size: desktop ? const Size(1240, 820) : const Size(360, 780),
        );
        Future<void> tap(Finder target) async {
          await tester.tap(target);
          await redraw(tester);
        }

        await tap(find.text('BanG Dream!'));
        await tap(find.text('测试收藏集'));
        expect(m.detail, isTrue);
        await tap(find.byType(desktop ? f.Checkbox : Checkbox).at(1));
        expect(m.selected, {1});
        await tap(find.text('下载所选'));
        expect(find.text('确认下载'), findsOneWidget);
        expect(find.text('下载 2 个文件'), findsOneWidget);
        await tap(find.text('视频').last);
        await tap(find.text('下载 1 个文件'));
        expect(fixture.requested, [2]);
        expect(find.byType(DownloadsPage), findsOneWidget);
        await tap(find.text('搜索').first);
        expect(m.detail, isTrue);
        expect(m.selected, {1});
        m.back();
        await redraw(tester);
        expect(find.byType(SearchPage), findsOneWidget);
        expect(find.text('测试收藏集'), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
      },
    );
  }

  testWidgets(
    'A late search result after cancellation cannot replace a new mode',
    (tester) async {
      final m = await mount(tester, desktop: false, size: const Size(360, 780));
      fixture.pending = Completer<List<SearchHit>>();
      await tester.tap(find.text('BanG Dream!'));
      await redraw(tester);
      expect(m.busy, isTrue);
      await tester.tap(find.text('装扮 ID'));
      await redraw(tester);
      expect(fixture.cancelled, 1);
      fixture.pending!.complete(const [
        SearchHit(id: '1', name: '旧结果', suit: false, cover: ''),
      ]);
      await redraw(tester);
      expect(m.mode, 2);
      expect(m.hits, isEmpty);
      expect(m.busy, isFalse);
    },
  );
}
