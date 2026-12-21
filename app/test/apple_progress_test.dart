import 'package:collection_down/platforms/apple/dialogs.dart';
import 'package:collection_down/platforms/apple/motion.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Theme, ThemeData;

Widget _frame(
  Widget child, {
  bool reduced = false,
  TextDirection direction = TextDirection.ltr,
  TargetPlatform target = TargetPlatform.iOS,
}) => Directionality(
  textDirection: direction,
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Theme(
      data: ThemeData(platform: target),
      child: Center(child: SizedBox(width: 360, child: child)),
    ),
  ),
);

void main() {
  for (final target in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets('$target: compact ring keeps its full hit target', (t) async {
      final desktop = target == TargetPlatform.macOS;
      final hit = desktop ? 32.0 : 44.0;
      final diameter = desktop ? 22.0 : 26.0;
      var taps = 0;
      await t.pumpWidget(
        _frame(
          Row(
            children: [
              AppleDownloadControl(
                state: AppleDownloadState.active,
                fraction: .35,
                desktop: desktop,
                size: hit,
                onPressed: () => taps++,
                tooltip: '暂停',
              ),
            ],
          ),
          target: target,
        ),
      );
      final control = find.byType(AppleDownloadControl);
      expect(t.getSize(control), Size.square(hit));
      final ring = find.descendant(
        of: control,
        matching: find.byType(CustomPaint),
      );
      expect(t.getSize(ring), Size.square(diameter));
      expect(t.getCenter(ring), t.getCenter(control));
      await t.tapAt(t.getTopLeft(control) + const Offset(2, 2));
      await t.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets(
      '$target: download tracks fit the text column, search is unchanged',
      (t) async {
        final desktop = target == TargetPlatform.macOS;
        for (final width in [96.0, 360.0]) {
          for (final file in [false, true]) {
            await t.pumpWidget(
              _frame(
                Align(
                  child: SizedBox(
                    width: width,
                    child: AppleDownloadTrack(
                      state: AppleProgressState.active,
                      value: .5,
                      file: file,
                    ),
                  ),
                ),
                target: target,
              ),
            );
            final bar = find.byType(AppleProgressBar);
            final expected = width == 96
                ? width
                : desktop
                ? 224.0
                : 180.0;
            expect(t.getSize(bar), Size(expected, file || desktop ? 2 : 2.5));
            final fill = find
                .descendant(of: bar, matching: find.byType(DecoratedBox))
                .last;
            expect(t.getSize(fill).width, closeTo(expected / 2, .01));
          }
        }
        await t.pumpWidget(
          _frame(const AppleProgressBar(value: .5), target: target),
        );
        expect(t.getSize(find.byType(AppleProgressBar)), const Size(360, 4));
      },
    );

    testWidgets('$target: a loading pulse clears the edge before wrapping', (
      t,
    ) async {
      await t.pumpWidget(
        _frame(const AppleProgressBar(value: null), target: target),
      );
      final bar = t.getRect(find.byType(AppleProgressBar));
      Rect? previous;
      int wraps = 0;
      for (int i = 0; i < 175; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final fill = t.getRect(
          find
              .descendant(
                of: find.byType(AppleProgressBar),
                matching: find.byType(DecoratedBox),
              )
              .last,
        );
        if (previous != null && previous.left > fill.left + bar.width / 2) {
          wraps++;
          expect(previous.intersect(bar).width, lessThan(bar.width * .04));
          expect(fill.intersect(bar).width, lessThan(bar.width * .04));
        }
        previous = fill;
      }
      expect(wraps, greaterThanOrEqualTo(2));
    });
  }

  testWidgets(
    'Unknown and known totals can alternate without leaking tickers',
    (t) async {
      for (final value in <double?>[null, .2, null, .8, 1]) {
        await t.pumpWidget(_frame(AppleProgressBar(value: value)));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
      }
      expect(t.binding.hasScheduledFrame, isFalse);
      for (final value in <double?>[null, .2, null, .75]) {
        await t.pumpWidget(
          _frame(
            AppleDownloadControl(
              state: AppleDownloadState.active,
              fraction: value,
              onPressed: () {},
              tooltip: '暂停',
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
      }
      expect(t.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets('Reduce Motion, paused and error states stop requesting frames', (
    t,
  ) async {
    for (final state in AppleProgressState.values) {
      await t.pumpWidget(
        _frame(
          AppleProgressBar(value: null, state: state),
          reduced: state == AppleProgressState.active,
        ),
      );
      await t.pump(const Duration(milliseconds: 450));
      expect(t.binding.hasScheduledFrame, isFalse, reason: state.name);
    }
    await t.pumpWidget(
      _frame(
        const AppleDownloadControl(
          state: AppleDownloadState.exporting,
          fraction: null,
          onPressed: null,
          tooltip: '导出中',
        ),
        reduced: true,
      ),
    );
    await t.pump(const Duration(milliseconds: 450));
    expect(t.binding.hasScheduledFrame, isFalse);
    await t.pumpWidget(_frame(const AppleProgressBar(value: null)));
    await t.pump();
    expect(t.binding.hasScheduledFrame, isTrue);
    await t.pumpWidget(
      _frame(const AppleProgressBar(value: null), reduced: true),
    );
    await t.pump();
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('Known progress retargets from the current width, then stops', (
    t,
  ) async {
    Future<void> show(double value) =>
        t.pumpWidget(_frame(AppleProgressBar(value: value)));
    double width() => t
        .getSize(
          find
              .descendant(
                of: find.byType(AppleProgressBar),
                matching: find.byType(DecoratedBox),
              )
              .last,
        )
        .width;
    await show(.2);
    expect(width(), closeTo(72, .5));
    await show(.8);
    await t.pump(const Duration(milliseconds: 70));
    final moving = width();
    expect(moving, inExclusiveRange(72, 288));
    await show(.95);
    expect(width(), closeTo(moving, .5));
    await t.pump(const Duration(milliseconds: 300));
    expect(width(), closeTo(342, .5));
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
