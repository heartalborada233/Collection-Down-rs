import 'dart:async';
import 'dart:ui' as ui;

import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/features/preview.dart';
import 'package:collection_down/platforms/windows/preview.dart';
import 'package:collection_down/platforms/windows/window_frame.dart';
import 'package:collection_down/platforms/windows/controls.dart';
import 'package:collection_down/platforms/windows/appearance.dart';
import 'package:collection_down/platforms/windows/detail.dart';
import 'package:collection_down/platforms/windows/settings_draft.dart';
import 'package:collection_down/platforms/windows/shell.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Fixture;
import 'ui_test.dart' show capture, export, fonts, mount, prefs, task;
import 'windows_layout_test.dart' show contrast, draw, showRecord;

class DesktopFixture extends Fixture {
  Preferences? saved;
  bool failSave = false;
  Completer<void>? hold;
  int writes = 0;
  final events = <(String, String?)>[];
  @override
  Future<void> crateApiSaveSettings({required Preferences settings}) async {
    writes++;
    if (hold != null) await hold!.future;
    if (failSave) throw Exception('无法写入配置文件');
    saved = settings;
  }

  @override
  Future<int> crateApiCacheSize({required bool clear}) async =>
      clear ? 0 : 12300000;

  @override
  Future<int> crateApiControl({required String action, String? id}) async {
    events.add((action, id));
    return 1;
  }
}

Future<void> key(
  WidgetTester t,
  LogicalKeyboardKey k, {
  bool ctrl = false,
  bool shift = false,
}) async {
  if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await draw(t);
}

bool focused(Finder target) {
  final focus = FocusManager.instance.primaryFocus;
  final element = focus?.context;
  if (element == null || focus!.skipTraversal || focus is FocusScopeNode) {
    return false;
  }
  bool contains(BuildContext parent, BuildContext child) {
    var found = parent == child;
    child.visitAncestorElements((e) {
      if (e == parent) found = true;
      return !found;
    });
    return found;
  }

  return target.evaluate().any(
    (e) => contains(e, element) || contains(element, e),
  );
}

Future<void> tabTo(WidgetTester t, Finder target, {int limit = 24}) async {
  for (int i = 0; i < limit && !focused(target); i++) {
    await key(t, LogicalKeyboardKey.tab);
  }
  expect(focused(target), isTrue, reason: 'Tab did not reach $target');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (export) setUpAll(fonts);
  final fixture = DesktopFixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  setUp(() {
    fixture.events.clear();
    fixture.saved = null;
    fixture.hold = null;
    fixture.writes = 0;
    fixture.failSave = false;
    fixture.requested = null;
  });
  const desktop = Size(1240, 816);

  Finder command(String name) =>
      find.byWidgetPredicate((w) => w is Command && w.label == name);

  testWidgets(
    'The only footer item is Settings and close confirms active downloads once',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
      await mount(
        t,
        desktop: true,
        size: desktop,
        taskData: [task(1, 'running')],
      );
      final shell = t.state<WindowsShellState>(find.byType(WindowsShell));
      final pane = t
          .widget<f.NavigationView>(find.byType(f.NavigationView))
          .pane!;
      expect(pane.footerItems, hasLength(1));
      expect((pane.footerItems.single as f.PaneItem).semanticLabel, '设置');

      final closing = shell.requestExit();
      await draw(t);
      await shell.requestExit();
      expect(find.text('退出 Collection Down？'), findsOneWidget);
      expect(find.text('下载将暂停，下次启动时可以继续。'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      await closing;
      expect(calls, isEmpty);
      expect(fixture.events, isEmpty);

      final confirmed = shell.requestExit();
      await draw(t);
      await t.tap(find.text('退出'));
      await draw(t);
      await confirmed;
      expect(calls, ['exitConfirmed']);
    },
  );

  testWidgets(
    'Closing flushes valid input and lets the user keep invalid edits',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
      final m = await mount(
        t,
        desktop: true,
        size: desktop,
        taskData: [task(2, 'paused')],
      );
      m.navigate(2);
      await draw(t);
      final shell = t.state<WindowsShellState>(find.byType(WindowsShell));
      final field = find.byType(EditableText).first;
      await t.enterText(field, '99');
      final closing = shell.requestExit();
      await t.pumpAndSettle();
      expect(find.text('离开后将丢失未保存的设置。'), findsOneWidget);
      await t.tap(find.text('返回'));
      await t.pumpAndSettle();
      await closing;
      expect(calls, isEmpty);
      expect(t.widget<EditableText>(field).controller.text, '99');
      await t.enterText(field, '8');
      await shell.requestExit();
      await t.pumpAndSettle();
      expect(fixture.saved?.concurrent, 8);
      expect(calls, ['exitConfirmed']);
      expect(find.byType(f.ContentDialog), findsNothing);
    },
  );

  testWidgets(
    'Caption menu toggles the pane at every width and preserves the query',
    (t) async {
      final boundary = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: desktop,
        boundary: boundary,
      );
      f.NavigationViewState navigation() =>
          t.state<f.NavigationViewState>(find.byType(f.NavigationView));
      m.query.text = '银色列车';
      await draw(t);
      expect(find.byType(WindowFrame), findsOneWidget);
      expect(find.bySemanticsLabel('最大化'), findsWidgets);
      expect(navigation().isPaneOpen, isTrue);
      Future<void> toggle() async {
        await t.tap(command('导航菜单'));
        await draw(t);
      }

      await toggle();
      expect(navigation().isPaneOpen, isFalse);
      await toggle();
      expect(navigation().isPaneOpen, isTrue);
      for (final width in [800.0, 480.0]) {
        t.view.physicalSize = Size(width, 720);
        await draw(t);
        expect(navigation().isPaneOpen, isFalse);
        await toggle();
        expect(navigation().isPaneOpen, isTrue);
        await capture(t, boundary, 'lob-pane-${width.round()}');
        await key(t, LogicalKeyboardKey.escape);
        expect(navigation().isPaneOpen, isFalse);
        await toggle();
        await t.tap(find.text('下载').hitTestable().first);
        await draw(t);
        expect(m.tab, 1);
        expect(navigation().isPaneOpen, isFalse);
        await t.tap(command('返回搜索'));
        await draw(t);
        expect(m.tab, 0);
        expect(m.query.text, '银色列车');
      }
    },
  );

  testWidgets(
    'Fallback system frame keeps navigation and a visible back command',
    (t) async {
      final m = await mount(
        t,
        desktop: true,
        size: const Size(480, 680),
        framed: false,
      );
      expect(find.byType(WindowFrame), findsNothing);
      expect(find.byType(f.PaneToggleButton).hitTestable(), findsOneWidget);
      showRecord(m);
      await draw(t);
      await t.tap(command('返回搜索'));
      await draw(t);
      expect(m.detail, isFalse);
    },
  );

  testWidgets(
    'Clear input stays reachable and returns focus with reduced motion',
    (t) async {
      final m = await mount(
        t,
        desktop: true,
        size: desktop,
        appearance: const WindowsAppearance(motion: false),
      );
      final field = find.byType(EditableText);
      final c = t.element(field);
      expect(MediaQuery.disableAnimationsOf(c), isTrue);
      expect(c.fluent.fastAnimationDuration, Duration.zero);
      await t.enterText(field, '日本語 / 中文');
      await draw(t);
      await t.tap(command('清空输入'));
      await draw(t);
      expect(m.query.text, isEmpty);
      expect(m.focus.hasFocus, isTrue);
      await t.tap(find.text('装扮 ID'));
      await draw(t);
      expect(m.mode, 2);
    },
  );

  testWidgets('Preview error and Escape return to the original task', (
    t,
  ) async {
    final m = await mount(t, desktop: true, size: desktop);
    m.navigate(1);
    await draw(t);
    final t1 = task(1, 'done');
    final file = TaskView(
      id: t1.id,
      path: 'missing.txt',
      relative: 'missing.txt',
      uri: '',
      state: t1.state,
      error: '',
      speed: 0,
      total: t1.total,
      written: t1.written,
      created: t1.created,
      frame: 0,
      frames: 0,
      fraction: 1,
    );
    final opened = showLocal(t.element(find.byType(WindowsShell)), file);
    await draw(t);
    expect(find.byType(PreviewWindow), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('关闭预览')), findsWidgets);
    expect(find.textContaining('暂不支持此格式的预览'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    await opened;
    expect(find.byType(PreviewWindow), findsNothing);
    expect(m.tab, 1);
  });

  testWidgets('Media slider has one keyboard stop with named, bounded steps', (
    t,
  ) async {
    final position = ValueNotifier<double>(53);
    addTearDown(position.dispose);
    await t.pumpWidget(
      f.FluentApp(
        home: Center(
          child: SizedBox(
            width: 250,
            child: ValueListenableBuilder<double>(
              valueListenable: position,
              builder: (context, value, _) => MediaSlider(
                name: '播放进度',
                value: value,
                max: 100,
                step: 5,
                format: (v) => '${v.toInt()} 秒',
                change: (v) => position.value = v,
              ),
            ),
          ),
        ),
      ),
    );
    await draw(t);
    final slider = find.byType(MediaSlider);
    await tabTo(t, slider);
    expect(find.bySemanticsLabel('播放进度'), findsOneWidget);
    await key(t, LogicalKeyboardKey.arrowLeft);
    expect(position.value, 48);
    await key(t, LogicalKeyboardKey.end);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(position.value, 100);
    await key(t, LogicalKeyboardKey.home);
    expect(position.value, 0);
    expect(t.getSemantics(slider).value, '0 秒');
    await t.tapAt(t.getCenter(slider));
    await draw(t);
    expect(position.value, closeTo(50, .1));
    await t.drag(slider, const Offset(200, 0));
    await draw(t);
    expect(position.value, 100);
  });

  testWidgets(
    'Keyboard only · search, record, selection, confirmation and downloads',
    (t) async {
      final boundary = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: desktop,
        boundary: boundary,
      );
      await key(t, LogicalKeyboardKey.keyL, ctrl: true);
      expect(m.focus.hasFocus, isTrue);
      await tabTo(t, find.text('BanG Dream!'), limit: 6);
      await capture(t, boundary, 'lob-keyboard');
      await key(t, LogicalKeyboardKey.enter);
      expect(m.hits.single.name, '测试收藏集');
      await tabTo(t, find.text('测试收藏集'));
      await key(t, LogicalKeyboardKey.enter);
      expect(m.catalog, isNotNull);
      await tabTo(t, find.byType(f.Checkbox).at(1));
      await key(t, LogicalKeyboardKey.space);
      expect(m.selected, {1});
      await key(t, LogicalKeyboardKey.keyD, ctrl: true);
      expect(find.byType(Confirmation), findsOneWidget);
      await capture(t, boundary, 'lob-confirm');
      await tabTo(t, find.text('下载 2 个文件'), limit: 6);
      await key(t, LogicalKeyboardKey.enter);
      expect(fixture.requested, [2, 3]);
      expect(m.tab, 1);
      await t.pump(const Duration(seconds: 6));
    },
  );

  testWidgets(
    'Appending and returning preserve position, new queries and Ctrl+L return to the top',
    (t) async {
      final m = await mount(t, desktop: true, size: desktop);
      m.searched = true;
      m.submitted = m.query.text = '限定';
      m.hits = List.generate(
        80,
        (i) => SearchHit(id: '$i', name: '搜索结果 $i', suit: false, cover: ''),
      );
      m.navigate(0);
      await draw(t);
      final search = find.byKey(const PageStorageKey('search'));
      ScrollController controller() =>
          t.widget<CustomScrollView>(search).controller!;
      controller().jumpTo(1200);
      await draw(t);
      expect(controller().offset, 1200);
      m.navigate(1);
      await draw(t);
      m.navigate(0);
      await draw(t);
      expect(controller().offset, 1200);
      await key(t, LogicalKeyboardKey.keyL, ctrl: true);
      await draw(t);
      expect(controller().offset, 0);
      expect(m.focus.hasFocus, isTrue);
      m.focus.unfocus();
      controller().jumpTo(1000);
      await draw(t);
      m.page++;
      m.navigate(0);
      await draw(t);
      expect(controller().offset, 1000);
      m.query.text = 'BanG Dream!';
      await m.run();
      await draw(t);
      expect(controller().offset, 0);
    },
  );

  testWidgets('Selector arrows, invalid ID focus, search error and recovery', (
    t,
  ) async {
    final m = await mount(t, desktop: true, size: desktop);
    await key(t, LogicalKeyboardKey.keyL, ctrl: true);
    await key(t, LogicalKeyboardKey.tab, shift: true);
    expect(focused(find.text('关键词')), isTrue);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(m.mode, 1);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(m.mode, 2);
    await key(t, LogicalKeyboardKey.tab);
    expect(m.focus.hasFocus, isTrue);
    await t.enterText(find.byType(EditableText), 'NaN');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await draw(t);
    expect(find.text('请输入有效的数字 ID'), findsOneWidget);
    expect(m.focus.hasFocus, isTrue);
    await key(t, LogicalKeyboardKey.tab, shift: true);
    expect(focused(find.text('装扮 ID')), isTrue);
    await key(t, LogicalKeyboardKey.home);
    expect(m.mode, 0);
    m.error = '网络连接失败';
    m.navigate(0);
    await draw(t);
    expect(find.byType(f.InfoBar), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets(
    'Resource menu and confirmation restore keyboard focus on Escape',
    (t) async {
      final m = await mount(t, desktop: true, size: desktop);
      showRecord(m);
      await draw(t);
      await tabTo(t, find.byType(f.Checkbox).at(1));
      final before = FocusManager.instance.primaryFocus;
      await key(t, LogicalKeyboardKey.f10, shift: true);
      expect(find.byType(f.MenuFlyout), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byType(f.MenuFlyout), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(before));
      await key(t, LogicalKeyboardKey.keyD, ctrl: true);
      expect(find.byType(Confirmation), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byType(Confirmation), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(before));
      expect(fixture.requested, isNull);
    },
  );

  test(
    'Autosave serializes writes and preserves the latest valid settings',
    () async {
      final m = AppModel(prefs());
      final d = SettingsDraft(m);
      addTearDown(m.dispose);
      addTearDown(d.dispose);
      fixture.hold = Completer<void>();
      d.update(theme: 'system');
      d.update(theme: 'dark');
      await Future<void>.delayed(Duration.zero);
      expect(fixture.writes, 1);
      expect(d.saving, isTrue);
      d.edit(TransferLimit.connections, '99', commit: true);
      d.edit(TransferLimit.concurrent, '20', commit: true);
      d.update(overwrite: true, theme: 'light');
      expect(fixture.writes, 1);
      fixture.hold!.complete();
      await d.flush();
      expect(fixture.writes, 2);
      expect(m.settings.theme, 'light');
      expect(m.settings.overwrite, isTrue);
      expect(m.settings.concurrent, 20);
      expect(m.settings.connections, 8);
      expect(d.hasError(TransferLimit.connections), isTrue);
      expect(d.dirty, isTrue);
      d.reset();
      expect(d.number(TransferLimit.connections), 8);
      expect(d.dirty, isFalse);
    },
  );

  testWidgets(
    'Autosave validates numbers, guards invalid edits and offers retry on write failure',
    (t) async {
      final boundary = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: desktop,
        boundary: boundary,
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(WindowsShell)),
        listen: false,
      );
      final d = container.read(draftProvider);
      await key(t, LogicalKeyboardKey.comma, ctrl: true);
      expect(m.tab, 2);
      expect(d.dirty, isFalse);
      expect(find.text('保存设置'), findsNothing);
      final input = find.descendant(
        of: find.byType(f.NumberBox<int>).first,
        matching: find.byType(EditableText),
      );
      await t.enterText(input, '70');
      await draw(t);
      expect(d.dirty, isTrue);
      expect(d.errorCount, 1);
      await key(t, LogicalKeyboardKey.tab);
      expect(find.text('请输入 1 到 32 之间的整数。'), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyS, ctrl: true);
      expect(focused(input), isTrue);
      expect(fixture.saved, isNull);
      await capture(t, boundary, 'lob-invalid');
      await key(t, LogicalKeyboardKey.keyJ, ctrl: true);
      expect(find.text('放弃未保存的设置？'), findsOneWidget);
      await capture(t, boundary, 'lob-dirty');
      await key(t, LogicalKeyboardKey.escape);
      expect(d.number(TransferLimit.concurrent), 70);
      expect(m.tab, 2);
      fixture.failSave = true;
      await t.enterText(input, '5');
      await draw(t);
      await draw(t);
      expect(d.dirty, isTrue);
      expect(find.text('无法写入配置文件'), findsOneWidget);
      fixture.failSave = false;
      await t.tap(find.text('重试'));
      await draw(t);
      expect(fixture.saved?.concurrent, 5);
      expect(m.settings.concurrent, 5);
      expect(d.dirty, isFalse);
      expect(find.text('设置已保存'), findsNothing);
      await t.tap(find.byType(f.ToggleSwitch));
      await draw(t);
      expect(d.dirty, isFalse);
      expect(fixture.saved?.overwrite, isTrue);
      await t.enterText(input, '12');
      await key(t, LogicalKeyboardKey.keyJ, ctrl: true);
      expect(m.tab, 1);
      expect(fixture.saved?.concurrent, 12);
      expect(d.dirty, isFalse);
    },
  );

  testWidgets('Keyboard names, headings, selection and live announcements', (
    t,
  ) async {
    final m = await mount(
      t,
      desktop: true,
      size: desktop,
      appearance: contrast,
    );
    expect(t.getSemantics(find.text('资源搜索')).headingLevel, 1);
    expect(t.getSemantics(find.text('搜索示例')).headingLevel, 2);
    expect(
      t
          .getSemantics(find.text('关键词'))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      ui.Tristate.isTrue,
    );
    showRecord(m);
    await draw(t);
    expect(find.bySemanticsLabel(RegExp('返回搜索')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('选择清晨的第一班列车')), findsWidgets);
    expect(
      t
          .getSemantics(find.text('已选 1 / 10 项'))
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
    expect(
      t
          .getSemantics(find.byType(f.Checkbox).at(1))
          .getSemanticsData()
          .flagsCollection
          .isChecked,
      ui.CheckedState.isTrue,
    );
    m.navigate(1);
    await draw(t);
    expect(find.bySemanticsLabel(RegExp('打开所在目录')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('移除记录')), findsWidgets);
  });

  testWidgets('Hover, pointer press, release and cancellation are distinct', (
    t,
  ) async {
    final boundary = GlobalKey();
    final m = await mount(t, desktop: true, size: desktop, boundary: boundary);
    final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final center = t.getCenter(find.text('BanG Dream!'));
    await mouse.moveTo(center);
    await draw(t);
    await capture(t, boundary, 'lob-hover');
    await mouse.down(center);
    await t.pump(const Duration(milliseconds: 100));
    await capture(t, boundary, 'lob-pressed');
    expect(m.searched, isFalse);
    await mouse.up();
    await draw(t);
    expect(m.searched, isTrue);
    m.navigate(1);
    await draw(t);
    final remove = find
        .byWidgetPredicate((w) => w is Command && w.label == '移除记录')
        .first;
    await t.tap(remove);
    await draw(t);
    expect(find.text('移除下载记录？'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(fixture.events, isEmpty);
    await t.tap(find.text('清除历史'));
    await draw(t);
    await t.tap(find.text('清除'));
    await draw(t);
    expect(fixture.events, [('clear', null)]);
  });

  testWidgets(
    'Maximum text size · narrow confirmation and queue failure dialog',
    (t) async {
      final boundary = GlobalKey();
      final m = await mount(
        t,
        desktop: true,
        size: const Size(464, 462),
        boundary: boundary,
        appearance: const WindowsAppearance(textScale: 2.25),
        taskData: [task(1, 'failed')],
      );
      showRecord(m);
      await draw(t);
      await t.tap(find.text('下载所选'));
      await draw(t);
      expect(find.byType(Confirmation), findsOneWidget);
      await capture(t, boundary, 'lob-narrow-confirm');
      await key(t, LogicalKeyboardKey.escape);
      m.navigate(1);
      await draw(t);
      await t.ensureVisible(find.text('下载失败'));
      await draw(t);
      await t.tap(find.text('下载失败'));
      await draw(t);
      expect(find.byType(f.ContentDialog), findsOneWidget);
      await capture(t, boundary, 'lob-narrow-failed');
    },
  );
}
