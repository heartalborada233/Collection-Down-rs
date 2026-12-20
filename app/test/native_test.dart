import 'dart:io';
import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/api.dart' as api;
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart' show AppModel;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const path = String.fromEnvironment('BRIDGE_DLL');
  const live = bool.fromEnvironment('LIVE_CATALOG');
  if (path.isEmpty) return;
  late Directory data;
  setUpAll(() async {
    data = await Directory('../target').absolute
        .createTemp('collection-bridge-test-');
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(File(path).absolute.path),
    );
    await api.initialize(data: data.path, downloads: data.path);
  });
  tearDownAll(() {
    RustLib.dispose();
    // The native runtime owns SQLite until process exit. The test directory
    // lives inside Cargo's target tree, isolated from the application store.
  });
  test('Native initialization, progress stream and input validation', () async {
    final settings = await api.getSettings();
    expect(settings.directory, isNotEmpty);
    expect(settings.concurrent, inInclusiveRange(1, 32));
    final tasks = await api.watchDownloads().first.timeout(
      const Duration(seconds: 3),
    );
    expect(tasks, isEmpty);
    expect(await api.control(action: 'clear'), 0);
    expect(await api.cacheSize(clear: false), 0);
    await expectLater(
      api.getCatalog(id: '0', name: '', suit: false),
      throwsA(anything),
    );
    await expectLater(
      api.prepareDownload(version: 12345, indices: [2]),
      throwsA(anything),
    );
    api.cancelQuery();
  });
  test('CSV source returns IDs as decimal strings', () async {
    await api.loadArchive(refresh: true);
    final page = await api.searchArchive(keyword: '106726', page: 1);
    expect(page.results.map((h) => h.id), contains('106726'));
    expect(page.source, isNotEmpty);
    final first = await api.searchArchive(keyword: '', page: 1);
    if (first.total > first.results.length) {
      final next = await api.searchArchive(keyword: '', page: 2);
      expect(next.total, first.total);
      expect(next.results, isNotEmpty);
      final ids = [...first.results, ...next.results].map((h) => h.id);
      expect(ids.toSet(), hasLength(ids.length));
    }
  }, skip: !live && !Platform.environment.containsKey('COLLECTION_DOWN_CSV'));
  test(
    'Live continuation keeps the first batch and stops on empty or repeated results',
    () async {
      final model = AppModel(await api.getSettings())
        ..query.text = 'BanG Dream!';
      addTearDown(model.dispose);
      await model.run();
      expect(model.error, isEmpty);
      expect(model.hits, isNotEmpty);
      final first = model.hits.toList();
      await model.loadMore();
      expect(model.moreError, isEmpty);
      expect(model.hits.take(first.length), orderedEquals(first));
      expect(
        model.hits.map((h) => (h.suit, h.id)).toSet(),
        hasLength(model.hits.length),
      );
      expect(model.hasNext, model.hits.length > first.length);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 1)),
  );
  test(
    'Live search, plan, preview and catalog expiration',
    () async {
      final hits = await api.search(keyword: 'BanG Dream!', page: 1);
      expect(hits, isNotEmpty);
      final catalog = await api.getCatalog(
        id: '110542',
        name: 'Roselia',
        suit: false,
      );
      final files = catalog.rows.expand((v) => v.assets).toList();
      expect(files, isNotEmpty);
      expect(
        catalog.rows.map((e) => e.key).toSet().length,
        catalog.rows.length,
      );
      final image = files.firstWhere(
        (v) => v.kind == 0 && v.thumbnail.isNotEmpty,
      );
      final video = files.firstWhere((v) => v.kind == 1);
      final plan = await api.prepareDownload(
        version: catalog.version,
        indices: [image.index, video.index],
      );
      expect(plan.counts, [1, 1, 0, 0, 0]);
      final thumb = await api.thumbnail(url: image.thumbnail, width: 96);
      expect(await api.thumbnail(url: image.thumbnail, width: 96), thumb);
      final larger = await api.thumbnail(url: image.thumbnail, width: 320);
      expect(larger, isNot(thumb));
      Future<(int, int)> dimensions(String path) async {
        final buffer = await ui.ImmutableBuffer.fromFilePath(path);
        final info = await ui.ImageDescriptor.encoded(buffer);
        final size = (info.width, info.height);
        info.dispose();
        buffer.dispose();
        return size;
      }

      final small = await dimensions(thumb);
      final large = await dimensions(larger);
      expect(small.$1, inInclusiveRange(1, 96));
      expect(small.$2, inInclusiveRange(1, 144));
      expect(large.$1, inInclusiveRange(small.$1 + 1, 320));
      expect(large.$2, inInclusiveRange(small.$2 + 1, 480));
      final full = await api.getPreview(
        version: catalog.version,
        index: image.index,
        refresh: false,
      );
      expect(full.location, isNot(thumb));
      expect(full.location, isNot(larger));
      final original = await dimensions(full.location);
      expect(original.$1, greaterThan(large.$1));
      expect(small.$1 / small.$2, closeTo(original.$1 / original.$2, .01));
      expect(File(thumb).lengthSync(), lessThan(File(larger).lengthSync()));
      expect(
        File(larger).lengthSync(),
        lessThan(File(full.location).lengthSync()),
      );
      for (final path in [thumb, larger, full.location]) {
        final (w, h) = await dimensions(path);
        debugPrint('Media ${w}x$h: ${File(path).lengthSync()} bytes');
      }
      final media = await api.getPreview(
        version: catalog.version,
        index: video.index,
        refresh: false,
      );
      expect(Uri.parse(media.location).hasAuthority, isTrue);
      expect(media.agent, isNotEmpty);
      final suit = await api.getCatalog(id: '67861', name: '装扮', suit: true);
      expect(suit.rows, isNotEmpty);
      await expectLater(
        api.prepareDownload(version: catalog.version, indices: [video.index]),
        throwsA(anything),
      );
      expect(await api.cacheSize(clear: true), 0);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
