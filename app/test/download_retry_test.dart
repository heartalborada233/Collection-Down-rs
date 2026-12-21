import 'dart:async';

import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/features/download_file_info.dart';
import 'package:collection_down/features/download_retry.dart';
import 'package:collection_down/main.dart';
import 'package:collection_down/platforms/apple/glass.dart';
import 'package:collection_down/platforms/apple/motion.dart';
import 'package:collection_down/platforms/linux/theme.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show prefs, redraw, task;

class _Api extends Fake implements RustLibApi {
  final calls = <(String, String?)>[];
  @override
  Future<int> crateApiControl({required String action, String? id}) async {
    calls.add((action, id));
    return 1;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = _Api();
  setUpAll(() => RustLib.initMock(api: api));
  for (final target in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  ]) {
    testWidgets('$target group retry is independent of pause and resume', (
      t,
    ) async {
      final mobile =
          target == TargetPlatform.android || target == TargetPlatform.iOS;
      t.view.physicalSize = Size(mobile ? 375 : 1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      api.calls.clear();
      final queue = StreamController<List<TaskView>>();
      addTearDown(queue.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            initialProvider.overrideWithValue(prefs()),
            tasksProvider.overrideWith((ref) => queue.stream),
          ],
          child: CollectionApp(
            desktop: target == TargetPlatform.windows,
            uiTarget: target,
          ),
        ),
      );
      await redraw(t);
      ProviderScope.containerOf(
        t.element(find.byType(CollectionApp)),
        listen: false,
      ).read(appProvider).navigate(1);
      final retry = find.byWidgetPredicate(
        (w) => switch (w) {
          Command() => w.label == '重试',
          BreezeToolButton() => w.tooltip == '重试',
          LiquidGlassIconButton() => w.tooltip == '重试',
          AppleDownloadControl() => w.tooltip == '重试',
          IconButton() => w.tooltip == '重试',
          _ => false,
        },
        description: 'group retry',
      );
      for (final state in ['running', 'paused', 'done']) {
        queue.add([task(1, state), task(2, 'failed'), task(3, 'failed')]);
        await redraw(t);
        await redraw(t);
        expect(retry, findsOneWidget, reason: state);
        await t.tap(retry);
        await redraw(t);
        expect(api.calls, [('retry', '2'), ('retry', '3')]);
        expect(find.byType(DownloadFileInfo), findsNothing);
        api.calls.clear();
      }
      // A failure in another root must not be retried by the first button.
      const other = TaskView(
        id: '99',
        path: '',
        uri: '',
        relative: '装扮-777/组件/头像.png',
        state: 'failed',
        error: '连接超时',
        speed: 0,
        total: 1024,
        written: 0,
        created: 12345679,
        frame: 0,
        frames: 0,
        fraction: 0,
      );
      queue.add([task(1, 'failed'), other]);
      await redraw(t);
      await redraw(t);
      expect(retry, findsNWidgets(2));
      final second = find.byWidgetPredicate(
        (w) => w is DownloadGroupRetry && w.group.key == '装扮-777',
      );
      await t.tap(second);
      await redraw(t);
      expect(api.calls, [('retry', '99')]);
      queue.add([task(1, 'done')]);
      await redraw(t);
      await redraw(t);
      expect(retry, findsNothing);
    });
  }
}
