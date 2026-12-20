import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSearchTextField;
import 'package:macos_ui/macos_ui.dart' show MacosTextField;
import 'package:collection_down/core/model.dart';
import 'package:collection_down/main.dart' show windowsUiTarget;
import 'package:collection_down/platforms/ios/shell.dart';
import 'package:collection_down/platforms/macos/shell.dart';
import 'package:collection_down/platforms/linux/shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Windows launcher selects the requested interface', () {
    for (final entry in {
      'windows': TargetPlatform.windows,
      'macos': TargetPlatform.macOS,
      'ios': TargetPlatform.iOS,
      'ipados': TargetPlatform.iOS,
      'linux': TargetPlatform.linux,
      'android': TargetPlatform.android,
    }.entries) {
      expect(windowsUiTarget(['--ui=${entry.key}']), entry.value);
    }
    expect(() => windowsUiTarget(['--ui=unknown']), throwsArgumentError);
  });
  test('Apple layout follows the window width', () {
    expect(
      [390, 699, 700, 1099, 1100, 1366].map((w) => paneCount(w.toDouble())),
      [1, 1, 2, 2, 3, 3],
    );
  });
  for (final shell in [
    const MacShell(),
    const BreezeShell(),
    const AppleMobileShell(),
  ]) {
    testWidgets('${shell.runtimeType} retains navigation on resize', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialProvider.overrideWithValue(
              const Preferences(
                directory: '/tmp',
                tree: '',
                concurrent: 3,
                connections: 8,
                retries: 2,
                overwrite: false,
                theme: 'system',
                warning: '',
              ),
            ),
            tasksProvider.overrideWith((ref) => Stream.value(<TaskView>[])),
          ],
          child: MaterialApp(
            theme: ThemeData(
              platform: shell is MacShell
                  ? TargetPlatform.macOS
                  : shell is BreezeShell
                  ? TargetPlatform.linux
                  : TargetPlatform.iOS,
            ),
            home: shell,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SearchBar), findsNothing);
      expect(
        find.byType(
          shell is MacShell
              ? MacosTextField
              : shell is BreezeShell
              ? TextField
              : CupertinoSearchTextField,
        ),
        findsOneWidget,
      );
      await tester.binding.setSurfaceSize(
        Size(shell is AppleMobileShell ? 390 : 500, 700),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final state = ProviderScope.containerOf(
        tester.element(find.byType(shell.runtimeType)),
      ).read(appProvider);
      state.navigate(1);
      await tester.pump();
      await tester.binding.setSurfaceSize(
        Size(shell is AppleMobileShell ? 390 : 700, 710),
      );
      await tester.pump();
      expect(state.tab, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
