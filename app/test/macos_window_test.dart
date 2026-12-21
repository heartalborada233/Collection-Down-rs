import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/platforms/macos/native_window.dart';
import 'package:collection_down/platforms/macos/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macos_ui/macos_ui.dart' as mac;
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show prefs, redraw, tasks;
import 'windows_interaction_test.dart' show DesktopFixture;

void main() {
  setUpAll(() => RustLib.initMock(api: DesktopFixture()));
  final states = <Map<Object?, Object?>>[];
  const channel = NativeMacWindow.channel;

  Future<AppModel> mount(WidgetTester tester, {bool empty = false}) async {
    tester.view.physicalSize = const Size(804, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    states.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'sync') states.add(call.arguments as Map);
      return null;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialProvider.overrideWithValue(prefs('dark')),
          tasksProvider.overrideWith((ref) => Stream.value(empty ? [] : tasks)),
        ],
        child: MaterialApp(
          theme: ThemeData(
            platform: TargetPlatform.macOS,
            brightness: Brightness.dark,
          ),
          home: const MacShell(nativeWindow: true),
        ),
      ),
    );
    await redraw(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(MacShell)),
      listen: false,
    ).read(appProvider);
  }

  Future<void> send(
    WidgetTester tester,
    String name, [
    Object? argument,
    MethodChannel source = channel,
  ]) async {
    final response = await tester.binding.defaultBinaryMessenger
        .handlePlatformMessage(
          source.name,
          source.codec.encodeMethodCall(MethodCall(name, argument)),
          null,
        );
    source.codec.decodeEnvelope(response!);
    await redraw(tester);
  }

  testWidgets(
    'native navigation preserves drafts and ignores late search events',
    (tester) async {
      final model = await mount(tester);
      expect(find.byType(mac.MacosTextField), findsNothing);
      expect(find.text('Collection Down'), findsNothing);
      expect(states.last['active'], 3);
      expect(states.last['theme'], 'dark');
      expect(states.last['placeholder'], hints[0]);

      await send(tester, 'edit', '列车');
      await send(tester, 'mode', 1);
      expect(states.last['query'], '');
      expect(states.last['placeholder'], hints[1]);
      await send(tester, 'submit', '110542');
      expect(states.last['detail'], isTrue);
      expect(states.last['title'], model.catalog!.title);
      await send(tester, 'submit', '');
      expect(model.query.text, '110542');
      expect(model.detail, isTrue);

      final list = find.byType(ListView);
      final footer = tester.getRect(find.text('下载所选'));
      expect(list, findsNWidgets(2));
      for (final view in list.evaluate()) {
        expect(
          tester.getBottomLeft(find.byWidget(view.widget)).dy,
          lessThan(footer.top),
        );
      }
      await send(tester, 'back');
      expect(states.last['query'], '110542');
      await send(tester, 'mode', 0);
      expect(states.last['query'], '列车');
      await send(tester, 'edit', '');
      expect(states.last['query'], '');
      await send(tester, 'tab', 1);
      expect(find.byType(mac.MacosSegmentedControl), findsOneWidget);
      await send(tester, 'tab', 2);
      expect(find.byType(mac.MacosPopupButton<String>), findsOneWidget);
      await send(tester, 'focusSearch');
      expect(states.last['tab'], 0);
      expect(states.last['detail'], isFalse);
    },
  );

  testWidgets('a narrow Mac pane and an open sheet keep their own navigation', (
    tester,
  ) async {
    final model = await mount(tester);
    tester.view.physicalSize = const Size(420, 368);
    await send(tester, 'mode', 1);
    await send(tester, 'submit', '110542');
    expect(find.byType(ListView), findsOneWidget);
    model.check(1);
    await redraw(tester);
    await tester.tap(find.text('下载所选'));
    await redraw(tester);
    expect(find.text('确认下载'), findsOneWidget);
    expect(states.last['enabled'], isFalse);
    await send(tester, 'tab', 1);
    expect(model.tab, 0);
    await tester.tap(find.text('取消'));
    await redraw(tester);
    expect(states.last['enabled'], isTrue);
    expect(model.selected, {1});
    await send(tester, 'tab', 1);
    await send(tester, 'tab', 2);
    await send(tester, 'focusSearch');
    expect(model.detail, isFalse);
  });

  testWidgets(
    'empty downloads mounts a native Browse button and handles its press',
    (tester) async {
      late int id;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (call) async {
          if (call.method == 'create') {
            expect(call.arguments['viewType'], 'collection/button');
            id = call.arguments['id'] as int;
          }
          return null;
        },
      );
      final model = await mount(tester, empty: true);
      await send(tester, 'tab', 1);
      final action = find.byType(AppKitView);
      expect(tester.widget<AppKitView>(action).creationParams, {
        'title': '浏览资源',
        'symbol': 'magnifyingglass',
      });
      expect(tester.getSize(action).height, greaterThanOrEqualTo(36));
      expect(find.bySemanticsLabel('浏览资源'), findsOneWidget);
      await send(tester, 'press', null, MethodChannel('collection/button/$id'));
      expect(model.tab, 0);
      expect(find.byType(AppKitView), findsNothing);
    },
  );
}
