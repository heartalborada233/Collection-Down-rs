import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/api.dart' show PreviewView;
import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:collection_down/platforms/windows/detail.dart';
import 'package:collection_down/platforms/windows/motion.dart';
import 'package:collection_down/platforms/windows/preview.dart';
import 'package:collection_down/shared/thumbnail.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' show folder, mount;
import 'windows_interaction_test.dart' show DesktopFixture, key, tabTo;

class _MediaFixture extends DesktopFixture {
  final requests = <(String, int)>[];
  final opened = <(int, int)>[];

  @override
  Future<String> crateApiThumbnail({
    required String url,
    required int width,
  }) async {
    requests.add((url, width));
    throw StateError('The test endpoint is offline');
  }

  @override
  Future<PreviewView> crateApiGetPreview({
    required int version,
    required int index,
    required bool refresh,
  }) async {
    opened.add((version, index));
    throw StateError('The test endpoint is offline');
  }
}

const url = 'https://i0.hdslb.com/bfs/garb/test.png';

ResourceView _row(int width, int height) => ResourceView(
  key: '$width-$height',
  depth: 1,
  width: width,
  height: height,
  name: '清晨的列车',
  assets: const [
    AssetView(
      index: 3,
      kind: 0,
      thumbnail: url,
      relative: 'demo.png',
      label: '原图',
      format: 'PNG',
    ),
    AssetView(
      index: 4,
      kind: 1,
      thumbnail: '',
      relative: 'demo.mp4',
      label: '视频',
      format: 'MP4',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final fixture = _MediaFixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  setUp(() {
    fixture.requests.clear();
    fixture.opened.clear();
  });

  test('Physical pixels are quantized and capped across all supported display scales', () {
    expect(
      [
        for (final d in [1.0, 1.25, 1.5, 2.0, 2.5, 3.0]) thumbnailWidth(44, d),
      ],
      [64, 64, 96, 96, 128, 160],
    );
    expect(thumbnailWidth(204, 1.5), 320);
    expect(thumbnailWidth(208, 1.5), 320);
    expect(thumbnailWidth(500, 3), 960);
  });

  testWidgets(
    'Resize requests only the settled upgrade, keeping a cached frame on failure',
    (t) async {
      final image = (await t.runAsync(
        () => createTestImage(width: 96, height: 144, cache: false),
      ))!;
      addTearDown(image.dispose);
      const key = ThumbnailImage(url, 96);
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image.clone())),
        ),
      );
      addTearDown(() => cache.evict(key));
      Future<void> resize(String src, int width) async {
        await t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CoverThumbnail(
              provider: ThumbnailImage(src, width),
              fit: BoxFit.contain,
              placeholder: const Text('占位'),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 16));
      }

      await resize(url, 96);
      expect(find.byType(RawImage), findsOneWidget);
      for (final w in [64, 128, 192, 256, 320]) {
        await resize(url, w);
        expect(fixture.requests, isEmpty);
        expect(find.byType(RawImage), findsOneWidget);
      }
      await t.pump(const Duration(milliseconds: 270));
      await t.pump();
      expect(fixture.requests, [(url, 320)]);
      expect(find.byType(RawImage), findsOneWidget);
      await resize('different.png', 128);
      await t.pump();
      expect(find.text('占位'), findsOneWidget);
      expect(fixture.requests.last, ('different.png', 128));
      await resize('different.png', 256);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 360));
      expect(fixture.requests, hasLength(2));
    },
    variant: windows,
  );

  for (final (w, h) in [(1242, 1863), (1920, 1080), (0, 0)]) {
    testWidgets(
      'Inspector ${w}x$h · bounds, hover, keyboard and original preview',
      (t) async {
        final model = await mount(
          t,
          desktop: true,
          size: const Size(1268, 714),
          dpi: 1.5,
        );
        final ratio = w == 0 ? .75 : w / h;
        final frame = (await t.runAsync(
          () => createTestImage(
            width: (ratio * 144).round(),
            height: 144,
            cache: false,
          ),
        ))!;
        addTearDown(frame.dispose);
        final cache = PaintingBinding.instance.imageCache;
        for (final width in [96, 128, 160, 192, 256, 320, 384, 480, 640, 768]) {
          final key = ThumbnailImage(url, width);
          cache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(
              SynchronousFuture(ImageInfo(image: frame.clone())),
            ),
          );
          addTearDown(() => cache.evict(key));
        }
        model.target = const SearchHit(
          id: '1',
          name: '收藏集',
          suit: false,
          cover: '',
        );
        model.catalog = CatalogView(
          version: 7,
          title: '收藏集',
          rows: [folder, _row(w, h)],
          warnings: const [],
        );
        model.detail = true;
        model.selectRow(1);
        await t.pumpAndSettle();
        final target = find.byKey(const ValueKey('inspector-artwork'));
        final inspector = find.byType(Inspector);
        expect(target, findsOneWidget);
        final bounds = t.getRect(target);
        expect(bounds.width / bounds.height, closeTo(ratio, .01));
        expect(t.getRect(inspector).contains(bounds.center), isTrue);
        expect(fixture.requests, isEmpty);
        expect(
          find.descendant(of: target, matching: find.byType(RawImage)),
          findsOneWidget,
        );
        final heading = find.descendant(
          of: inspector,
          matching: find.text('清晨的列车'),
        );
        if (ratio <= 1) {
          expect(bounds.right, lessThan(t.getTopLeft(heading).dx));
          expect(bounds.width, lessThan(t.getSize(inspector).width * .5));
        } else {
          expect(bounds.top, greaterThan(t.getBottomLeft(heading).dy));
        }
        final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.down(t.getCenter(heading));
        await mouse.up();
        await t.pumpAndSettle();
        expect(fixture.opened, isEmpty);
        expect(target.hitTestable(), findsOneWidget);
        await mouse.moveTo(bounds.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 16));
        expect(
          t
              .widget<AnimatedScale>(
                find.descendant(
                  of: target,
                  matching: find.byType(AnimatedScale),
                ),
              )
              .scale,
          1.015,
        );
        await t.pump(const Duration(milliseconds: 60));
        final scale = find.descendant(
          of: target,
          matching: find.byType(ScaleTransition),
        );
        expect(
          t.widget<ScaleTransition>(scale.first).scale.value,
          inExclusiveRange(1.0, 1.015),
        );
        await t.pumpAndSettle();
        expect(t.getRect(target), bounds);
        await mouse.moveTo(Offset.zero);
        await t.pumpAndSettle();
        await tabTo(t, target, limit: 40);
        await key(t, LogicalKeyboardKey.enter);
        expect(fixture.opened, [(7, 3)]);
        expect(find.byType(PreviewWindow), findsOneWidget);
        await key(t, LogicalKeyboardKey.escape);
        expect(find.byType(PreviewWindow), findsNothing);
        expect(t.getRect(target), bounds);
      },
      variant: windows,
    );
  }

  for (final motion in [true, false]) {
    testWidgets(
      'Zoom uses eased increments, accumulated repeats and gesture cancellation (motion=$motion)',
      (t) async {
        final transform = TransformationController();
        addTearDown(transform.dispose);
        final appearance = WindowsAppearance(motion: motion);
        await t.pumpWidget(
          f.FluentApp(
            theme: appearance.theme(
              Brightness.dark,
              WindowsAppearance.defaultAccent,
            ),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: !motion),
              child: PreviewWindow(
                name: 'Test.png',
                transform: transform,
                playing: false,
                toggle: null,
                zoomable: true,
                child: const ColoredBox(color: Color(0xff101010)),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        double current() => transform.value.entry(0, 0);
        Future<void> click(String name) async {
          await t.tap(
            find.byWidgetPredicate((w) => w is Command && w.label == name),
          );
          await t.pump();
        }

        await click('放大');
        await t.pump(const Duration(milliseconds: 80));
        if (motion) {
          expect(current(), inExclusiveRange(1.15, 1.25));
        } else {
          expect(current(), 1.25);
        }
        final before = current();
        await click('放大');
        if (motion) expect(current(), closeTo(before, .0001));
        await t.pumpAndSettle();
        expect(current(), closeTo(1.25 * 1.25, .0001));
        await click('适应窗口');
        await t.pumpAndSettle();
        for (int i = 0; i < 7; i++) {
          await click('缩小');
        }
        await t.pumpAndSettle();
        expect(current(), closeTo(.5, .0001));
        await click('适应窗口');
        await t.pump(const Duration(milliseconds: 40));
        final during = current();
        final gesture = await t.startGesture(
          t.getCenter(find.byType(PreviewWindow)),
        );
        await t.pump(const Duration(milliseconds: 230));
        expect(current(), closeTo(during, .0001));
        await gesture.up();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      },
      variant: windows,
    );
  }

  testWidgets(
    'Dialog reversal keeps the current opacity and scale on the first frame',
    (t) async {
      final controller = AnimationController(
        vsync: t,
        duration: WindowsMotion.dialog,
      );
      addTearDown(controller.dispose);
      const box = ValueKey('surface');
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: WindowsSurfaceTransition(
            animation: controller,
            dialog: true,
            child: const SizedBox(key: box),
          ),
        ),
      );
      controller.forward();
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      double alpha() => t.widget<Opacity>(find.byType(Opacity)).opacity;
      final opacity = alpha();
      final rect = t.getRect(find.byKey(box));
      expect(opacity, inExclusiveRange(.25, .8));
      controller.reverse();
      await t.pump();
      expect(alpha(), closeTo(opacity, .0001));
      expect(t.getRect(find.byKey(box)), rect);
      await t.pumpAndSettle();
      expect(alpha(), 0);
      controller.forward();
      await t.pumpAndSettle();
      controller.reverse();
      await t.pump();
      await t.pump(const Duration(milliseconds: 110));
      expect(alpha(), inExclusiveRange(.5, 1.0));
      await t.pumpAndSettle();
      expect(alpha(), 0);
    },
  );
}
