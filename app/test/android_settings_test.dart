import 'dart:async';

import 'package:collection_down/core/bridge/frb_generated.dart';
import 'package:collection_down/core/model.dart';
import 'package:collection_down/features/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_test.dart' show mount, prefs, redraw;
import 'windows_interaction_test.dart' show DesktopFixture;

void main() {
  final fixture = DesktopFixture();
  setUpAll(() => RustLib.initMock(api: fixture));
  setUp(() {
    fixture.requested = null;
    fixture.writes = 0;
    fixture.saved = null;
    fixture.failSave = false;
    fixture.hold = null;
  });
  testWidgets(
    'Android applies theme before storage finishes and keeps edits across tabs',
    (tester) async {
      final m = await mount(
        tester,
        desktop: false,
        size: const Size(375, 816),
        theme: 'light',
      );
      m.navigate(2);
      await redraw(tester);
      fixture.hold = Completer<void>();
      await tester.tap(find.text('深色'));
      await redraw(tester);
      expect(m.settings.theme, 'dark');
      expect(
        Theme.of(tester.element(find.byType(Switch))).brightness,
        Brightness.dark,
      );
      await tester.tap(find.byType(Switch));
      await redraw(tester);
      expect(fixture.writes, 1);
      m.navigate(1);
      await redraw(tester);
      fixture.hold!.complete();
      await redraw(tester);
      m.navigate(2);
      await redraw(tester);
      expect(fixture.writes, 2);
      expect(fixture.saved, m.settings);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('保存设置'), findsNothing);
      expect(find.text('撤销更改'), findsNothing);
      expect(find.text('已保存'), findsNothing);
      expect(m.message, isEmpty);
    },
  );
  test('Repeated steps coalesce and keep the final settings', () async {
    final m = AppModel(prefs());
    final control = SettingsController(m);
    addTearDown(m.dispose);
    addTearDown(control.dispose);
    fixture.hold = Completer<void>();
    control.setConcurrent(5);
    await Future<void>.delayed(Duration.zero);
    for (var i = 6; i <= 18; i++) {
      control.setConcurrent(i);
    }
    control.setConnections(9);
    control.setRetries(0);
    expect(m.settings.concurrent, 18);
    expect(fixture.writes, 1);
    fixture.hold!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(fixture.writes, 2);
    expect(fixture.saved, m.settings);
    expect(m.settings.connections, 9);
    expect(m.settings.retries, 0);
  });
  test('Downloads wait for the last pending settings write', () async {
    final m = AppModel(prefs());
    final control = SettingsController(m);
    addTearDown(m.dispose);
    addTearDown(control.dispose);
    fixture.hold = Completer<void>();
    control.setOverwrite(true);
    await Future<void>.delayed(Duration.zero);
    control.setConnections(4);
    final queued = m.enqueue(1, [2]);
    await Future<void>.delayed(Duration.zero);
    expect(fixture.requested, isNull);
    fixture.hold!.complete();
    await queued;
    expect(fixture.saved, m.settings);
    expect(fixture.saved!.connections, 4);
    expect(fixture.requested, [2]);
  });
  testWidgets(
    'Failed write restores the last saved theme and reports the error',
    (tester) async {
      final m = await mount(
        tester,
        desktop: false,
        size: const Size(375, 816),
        theme: 'light',
      );
      m.navigate(2);
      await redraw(tester);
      await tester.tap(find.byType(Switch));
      await redraw(tester);
      final saved = m.settings;
      fixture.failSave = true;
      await tester.tap(find.text('深色'));
      await redraw(tester);
      expect(m.settings, saved);
      expect(m.messageError, isTrue);
      expect(m.message, contains('设置保存失败'));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    },
  );
}
