import 'package:material_ui/material_ui.dart';

import '../desktop.dart';
import 'theme.dart';

class BreezeShell extends StatelessWidget {
  const BreezeShell({super.key});
  @override
  Widget build(BuildContext context) => const DesktopWorkspace();
}

// Install above the Navigator so that open dialogs also follow system changes.
ThemeData breezeTheme(ThemeData base) {
  final pal = BreezePalette.forBrightness(base.brightness);
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(BreezePalette.controlRadius),
  );
  final dialogShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(BreezePalette.dialogRadius),
    side: BorderSide(color: pal.border, width: 1),
  );
  return base.copyWith(
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textTheme: base.textTheme.apply(
      bodyColor: pal.text,
      displayColor: pal.text,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    scaffoldBackgroundColor: pal.view,
    colorScheme: base.colorScheme.copyWith(
      primary: pal.accentButton,
      onPrimary: pal.dark ? pal.view : Colors.white,
      primaryContainer: pal.selectionFill,
      secondary: pal.accentButton,
      surfaceContainer: pal.window,
      surfaceContainerHighest: pal.alternateView,
      surface: pal.view,
      surfaceContainerLow: pal.window,
      surfaceContainerHigh: pal.header,
      onSurface: pal.text,
      onSurfaceVariant: pal.secondaryText,
      outline: pal.border,
      outlineVariant: pal.border,
      error: pal.negative,
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: pal.accentButton,
      inactiveTrackColor: pal.border,
      thumbColor: pal.accentButton,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      tickMarkShape: SliderTickMarkShape.noTickMark,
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
      style: FilledButton.styleFrom(shape: controlShape, elevation: 0),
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
  );
}
