import 'package:material_ui/material_ui.dart';

import '../desktop.dart';
import 'theme.dart';

class BreezeShell extends StatelessWidget {
  const BreezeShell({super.key});
  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final pal = BreezePalette.of(context);
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
    );
    final dialogShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(BreezePalette.dialogRadius),
      side: BorderSide(color: pal.border, width: 1),
    );
    return Theme(
      data: base.copyWith(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        scaffoldBackgroundColor: pal.view,
        colorScheme: base.colorScheme.copyWith(
          primary: pal.accentButton,
          onPrimary: Colors.white,
          surface: pal.view,
          surfaceContainerLow: pal.window,
          surfaceContainerHigh: pal.header,
          onSurface: pal.text,
          onSurfaceVariant: pal.secondaryText,
          outline: pal.border,
          outlineVariant: pal.border,
          error: pal.negative,
        ),
        hoverColor: pal.hoverFill,
        focusColor: pal.selectionFill,
        dividerTheme: DividerThemeData(color: pal.border, thickness: 1),
        dialogTheme: DialogThemeData(
          backgroundColor: pal.window,
          surfaceTintColor: Colors.transparent,
          shape: dialogShape,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: controlShape,
            elevation: 0,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: controlShape,
            side: BorderSide(color: pal.border, width: 1),
            foregroundColor: pal.text,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            shape: controlShape,
            foregroundColor: pal.accentButton,
          ),
        ),
        searchBarTheme: SearchBarThemeData(
          shape: WidgetStatePropertyAll(controlShape),
          elevation: const WidgetStatePropertyAll(0),
        ),
        listTileTheme: ListTileThemeData(
          shape: controlShape,
          dense: true,
          selectedTileColor: pal.selectionFill,
        ),
      ),
      child: const DesktopWorkspace(),
    );
  }
}
