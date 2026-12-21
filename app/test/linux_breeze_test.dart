import 'dart:io';
import 'dart:typed_data';

import 'package:collection_down/core/bridge/api.dart';
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/features/detail.dart';
import 'package:collection_down/features/preview.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/linux/preview.dart';
import 'package:collection_down/platforms/linux/theme.dart';
import 'package:collection_down/shared/search_feed.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'ui_test.dart' show capture, export, fonts, redraw, tasks;

const _names = [
  '星夜航行',
  '暮色群山',
  '极光之境',
  '落日海岸',
  '月下松林',
  '晨曦雪峰',
  '云端来信',
  '灯塔守望',
  '浮空群岛',
  '风的轨迹',
  '粉色潮汐',
  '静谧星河',
];
const _prefs = Preferences(
  directory: '/home/lin/Downloads/Collection Down',
  tree: '',
  concurrent: 4,
  connections: 8,
  retries: 3,
  overwrite: false,
  theme: 'dark',
  warning: '',
);
const _art = String.fromEnvironment('BREEZE_ART');
String _cover(int i) => _art.isEmpty ? '' : '$_art/${i % 12}-0.png';
String _image(bool video) =>
    _art.isEmpty ? 'linux/collection_down.png' : '$_art/0-${video ? 1 : 0}.png';

class _Playback extends PlatformPlayer {
  _Playback() : super(configuration: const PlayerConfiguration()) {
    state = const PlayerState(
      duration: Duration(seconds: 45),
      position: Duration(seconds: 18),
      playing: true,
      volume: 65,
    );
  }

  @override
  Future<void> playOrPause() async {
    state = state.copyWith(playing: !state.playing);
    playingController.add(state.playing);
  }

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }
}

class _Api extends Fake implements RustLibApi {
  int opens = 0;
  final commands = <(String, String?)>[];
  List<int> submitted = [];
  @override
  Future<List<SearchHit>> crateApiSearch({
    required String keyword,
    required int page,
  }) async => [
    for (int i = 0; i < 12 && page <= 2; i++)
      SearchHit(
        id: '${86201 + i + 12 * (page - 1)}',
        name: _names[i] + (page == 1 ? '' : ' II'),
        suit: i == 4,
        cover: _cover(i),
      ),
  ];
  @override
  void crateApiCancelQuery() {}
  @override
  Future<String> crateApiThumbnail({
    required String url,
    required int width,
  }) async => url;
  @override
  Future<int> crateApiCacheSize({required bool clear}) async => 131072;
  @override
  Future<PreviewView> crateApiGetPreview({
    required int version,
    required int index,
    required bool refresh,
  }) async =>
      PreviewView(location: _image(false), mirrors: const [], agent: '');
  @override
  Future<bool> crateApiOpenAnimation({
    required String path,
    required int token,
  }) async => false;
  @override
  Future<CatalogView> crateApiGetCatalog({
    required String id,
    required String name,
    required bool suit,
  }) async {
    opens++;
    return CatalogView(
      version: opens,
      title: name,
      warnings: const [],
      rows: [
        for (final (i, label) in [
          '典藏卡池',
          '星夜航行 · 启程',
          '星夜航行 · 归港',
          '林间月色',
          '流星之约',
          '收藏奖励',
          '限定纪念海报',
        ].indexed)
          ResourceView(
            name: label,
            key: '$i',
            depth: i == 0 || i == 5 ? 0 : 1,
            width: 1920,
            height: 1080,
            assets: i == 0 || i == 5
                ? []
                : [
                    for (final k in [0, 1, 3, 4])
                      AssetView(
                        index: i * 10 + k,
                        kind: k,
                        label: types[k],
                        format: k.isEven ? 'PNG · 图片' : 'MP4 · 视频',
                        relative:
                            '$name/$label-$k.${k == 0 || k == 3 ? 'png' : 'mp4'}',
                        thumbnail: _cover(i - 1),
                      ),
                  ],
          ),
      ],
    );
  }

  @override
  Future<DownloadPlan> crateApiPrepareDownload({
    required int version,
    required List<int> indices,
  }) async {
    final counts = Uint32List(5);
    for (final i in indices) {
      counts[i % 10]++;
    }
    return DownloadPlan(counts: counts, directory: _prefs.directory);
  }

  @override
  Future<int> crateApiEnqueueDownloads({
    required int version,
    required List<int> indices,
  }) async {
    submitted = indices;
    return indices.length;
  }

  @override
  Future<int> crateApiControl({required String action, String? id}) async {
    commands.add((action, id));
    return 1;
  }
}

Future<AppModel> mount(WidgetTester t, GlobalKey boundary) async {
  t.view.physicalSize = const Size(1280, 720);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialProvider.overrideWithValue(_prefs),
        tasksProvider.overrideWith((ref) => Stream.value(tasks)),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: const CollectionApp(
          desktop: false,
          uiTarget: TargetPlatform.linux,
        ),
      ),
    ),
  );
  await redraw(t);
  final m = ProviderScope.containerOf(
    t.element(find.byType(CollectionApp)),
    listen: false,
  ).read(appProvider);
  await t.enterText(find.byType(TextField), '星空');
  await t.testTextInput.receiveAction(TextInputAction.search);
  await redraw(t);
  return m;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = _Api();
  setUpAll(() => RustLib.initMock(api: api));
  if (export) {
    setUpAll(() async {
      await fonts();
      final file = File(const String.fromEnvironment('BREEZE_FONT'));
      if (file.existsSync()) {
        await (FontLoader('Roboto')..addFont(
              Future.value(ByteData.sublistView(file.readAsBytesSync())),
            ))
            .load();
      }
    });
  }
  testWidgets(
    'Linux keeps the grid mounted, switches targets and clears only on change',
    (t) async {
      final m = await mount(t, GlobalKey());
      expect(find.text('尚未选择资源'), findsOneWidget);
      final feed = t.state(find.byType(SearchFeed));
      await t.tap(find.text(_names.first));
      await redraw(t);
      expect(find.byType(DetailPage), findsOneWidget);
      expect(t.state(find.byType(SearchFeed)), same(feed));
      expect(t.getTopLeft(find.byType(DetailPage)).dx, greaterThan(880));
      m.check(1);
      await redraw(t);
      final opens = api.opens;
      await t.tap(find.text(_names.first).first);
      await redraw(t);
      expect(api.opens, opens);
      expect(m.selected, {1});
      await t.tap(find.text(_names[1]));
      await redraw(t);
      expect(m.target?.id, '86202');
      expect(m.selected, isEmpty);
      await t.tap(find.text(_names.first).first);
      await redraw(t);
      expect(m.selected, isEmpty);
      m.check(2);
      await m.loadMore(alongsideDetail: true);
      await redraw(t);
      expect(m.hits.length, 24);
      expect(m.selected, {2});
      await t.tap(find.byTooltip('列表视图'));
      await redraw(t);
      expect(m.selected, {2});
      await t.tap(find.byTooltip('关闭详情栏'));
      await redraw(t);
      expect(m.detail, isFalse);
      await t.tap(find.text('详情栏'));
      await redraw(t);
      expect(find.text('尚未选择资源'), findsOneWidget);
    },
  );
  testWidgets(
    'System brightness overrides stored theme, including an open confirmation',
    (t) async {
      final m = await mount(t, GlobalKey());
      bool dark() => BreezePalette.of(t.element(find.byType(TextField))).dark;
      expect(dark(), isFalse);
      await m.open(m.hits.first);
      m.check(1);
      m.check(2);
      await redraw(t);
      await t.tap(find.text('下载所选'));
      await redraw(t);
      expect(find.text('下载 4 个文件'), findsOneWidget);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await redraw(t);
      expect(dark(), isTrue);
      expect(
        Theme.of(t.element(find.text('确认下载'))).brightness,
        Brightness.dark,
      );
      expect(
        t.widget<Dialog>(find.byType(Dialog)).backgroundColor,
        BreezePalette.forBrightness(Brightness.dark).window,
      );
      expect(m.selected, {1, 2});
      await t.tap(find.text('下载 4 个文件'));
      await redraw(t);
      expect(api.submitted, [10, 11, 20, 21]);
      expect(m.tab, 1);
      expect(find.text('收藏集-12345'), findsOneWidget);
      expect(find.text('列车纪念卡 1.mp4'), findsNothing);
      api.commands.clear();
      await t.tap(find.byTooltip('暂停').first);
      await redraw(t);
      // Running and rendering files pause together, but not exporting files.
      expect(api.commands, [('pause', '1'), ('pause', '5')]);
      await t.tap(find.text('收藏集-12345'));
      await redraw(t);
      expect(find.text('列车纪念卡 1.mp4'), findsOneWidget);
      await t.tap(find.text('已暂停 1'));
      await redraw(t);
      expect(find.text('列车纪念卡 4.mp4'), findsOneWidget);
      expect(find.text('列车纪念卡 1.mp4'), findsNothing);
      await t.tap(find.byTooltip('继续'));
      await redraw(t);
      expect(api.commands.last, ('resume', '4'));
      m.navigate(2);
      await redraw(t);
      expect(find.text('跟随系统'), findsOneWidget);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await redraw(t);
      expect(
        Theme.of(t.element(find.text('跟随系统'))).brightness,
        Brightness.light,
      );
      expect(m.settings.theme, 'dark');
    },
  );
  testWidgets(
    'Narrow and enlarged layouts retain details and allow new searches',
    (t) async {
      final m = await mount(t, GlobalKey());
      await m.open(m.hits.first);
      m.check(1);
      for (final width in [
        1280,
        880,
        879,
        700,
        500,
        400,
        360,
        320,
        960,
        1280,
      ]) {
        t.view.physicalSize = Size(width.toDouble(), 620);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        await redraw(t);
        expect(
          find.byType(SearchFeed),
          width >= 880 ? findsOneWidget : findsNothing,
        );
        expect(find.byType(DetailPage), findsOneWidget);
        expect(m.selected, {1});
      }
      await t.enterText(find.byType(TextField), '海岸');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await redraw(t);
      expect(m.detail, isFalse);
      expect(m.submitted, '海岸');
      m.changeMode(1, text: '1001', submit: true);
      await redraw(t);
      expect(find.byType(SearchFeed), findsNothing);
      expect(m.target?.id, '1001');
      expect(find.byType(DetailPage), findsOneWidget);
    },
  );
  testWidgets(
    'Preview opens above the workspace and Escape returns to selection',
    (t) async {
      final m = await mount(t, GlobalKey());
      await m.open(m.hits.first);
      m.check(1);
      await redraw(t);
      final row = m.rows[1];
      showPreview(
        t.element(find.byType(DetailPage)),
        m.catalog!.version,
        row.assets.first,
        resource: row,
      );
      await redraw(t);
      expect(find.byType(BreezePreview), findsOneWidget);
      expect(find.text('1 / 4'), findsOneWidget);
      await t.tap(find.byTooltip('放大'));
      await redraw(t);
      expect(find.text('125%'), findsOneWidget);
      await t.tap(find.text('适应窗口'));
      await redraw(t);
      expect(find.text('100%'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await redraw(t);
      expect(find.byType(BreezePreview), findsNothing);
      expect(m.selected, {1});
    },
  );

  testWidgets('Linux video keyboard, seek and volume stay local to preview', (
    t,
  ) async {
    final player = Player(platformPlayer: _Playback());
    final transform = TransformationController();
    var fullscreen = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BreezePreview(
            name: '归港.mp4',
            transform: transform,
            zoomable: false,
            playing: true,
            player: player,
            fullscreen: () => fullscreen = true,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await redraw(t);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await redraw(t);
    expect(player.state.playing, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await redraw(t);
    expect(player.state.position.inSeconds, 23);
    await t.tap(find.byTooltip('静音'));
    await redraw(t);
    expect(player.state.volume, 0);
    await t.tap(find.byTooltip('取消静音'));
    await redraw(t);
    expect(player.state.volume, 65);
    await t.tap(find.byTooltip('全屏'));
    expect(fullscreen, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
    transform.dispose();
    await player.dispose();
  });

  testWidgets(
    'Sorting does not mutate the result feed or discard the active selection',
    (t) async {
      final m = await mount(t, GlobalKey());
      await m.open(m.hits.first);
      m.check(1);
      await redraw(t);
      final last = m.hits.last;
      await t.tap(find.byTooltip('对已加载结果排序'));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.text('ID 降序')));
      await t.pumpAndSettle();
      expect(m.hits.first.id, '86201');
      expect(m.selected, {1});
      expect(t.getTopLeft(find.text(last.name)).dy, lessThan(270));
    },
  );

  if (export) {
    for (final brightness in Brightness.values) {
      testWidgets('Render Linux ${brightness.name} at 1280 x 720', (t) async {
        final key = GlobalKey();
        final m = await mount(t, key);
        t.platformDispatcher.platformBrightnessTestValue = brightness;
        Future<void> shot(String page) async {
          await redraw(t);
          // The thumbnail cache presents at most two frames per pump.
          for (var i = 0; i < 20; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)),
            );
            await t.pump(const Duration(milliseconds: 32));
          }
          await redraw(t);
          await capture(t, key, 'breeze-test/${brightness.name}-$page');
        }

        await shot('search');
        await m.open(m.hits.first);
        m.check(1);
        m.check(2);
        await shot('detail');
        final row = m.rows[1];
        showPreview(
          t.element(find.byType(DetailPage)),
          m.catalog!.version,
          row.assets.first,
          resource: row,
        );
        await shot('image');
        await t.tap(find.byTooltip('关闭预览'));
        await redraw(t);
        final transform = TransformationController();
        final player = Player(platformPlayer: _Playback());
        // Use a static frame and a test player: no native decoder in widget tests.
        showBreezeDialog<void>(
          context: t.element(find.byType(DetailPage)),
          maxWidth: 962,
          maxHeight: 626,
          builder: (_) => BreezePreview(
            name: '星夜航行 · 归港.mp4',
            transform: transform,
            zoomable: false,
            playing: true,
            player: player,
            fullscreen: () {},
            child: Image.file(File(_image(true)), fit: BoxFit.contain),
          ),
        );
        await shot('video');
        await t.tap(find.byTooltip('关闭预览'));
        await redraw(t);
        await t.pumpAndSettle();
        transform.dispose();
        await player.dispose();
        await t.tap(find.text('下载所选'));
        await shot('confirm');
        await t.tap(find.text('取消'));
        await redraw(t);
        m.navigate(1);
        await shot('downloads');
        await t.tap(find.text('收藏集-12345'));
        await shot('downloads-expanded');
        m.navigate(2);
        await shot('settings');
      });
    }
  }
}
