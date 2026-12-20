import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';

import '../../core/model.dart';
import 'motion.dart';

/// Windows sends an updated snapshot on system palette and text size changes.
/// An absent palette means that the user's normal light/dark choice applies.
class WindowsAppearance {
  const WindowsAppearance({
    this.colors,
    this.textScale = 1,
    this.motion = true,
    this.transparency = false,
  });
  final bool motion, transparency;
  bool get mica => transparency && !contrast;
  final Map<String, int>? colors;
  final double textScale;
  bool get contrast => colors != null;

  // Used by previews and when the OS cannot supply an accent ramp.
  static final defaultAccent = f.AccentColor.swatch(const {
    'darkest': Color(0xff002a68),
    'darker': Color(0xff003e92),
    'dark': Color(0xff005fb8),
    'normal': Color(0xff0078d4),
    'light': Color(0xff00a0ef),
    'lighter': Color(0xff60cdff),
    'lightest': Color(0xff99ebff),
  });

  static Future<WindowsAppearance> read() async {
    final values = await platform.invokeMapMethod<String, int>('appearance');
    return WindowsAppearance(
      textScale: (values?['scale'] ?? 100) / 100,
      motion: values?['motion'] != 0,
      transparency: values?['transparency'] == 1,
      colors: values?.containsKey('window') == true ? values : null,
    );
  }

  Color color(String name) => Color(colors![name]!);

  Brightness get brightness => color('window').computeLuminance() > 0.5
      ? Brightness.light
      : Brightness.dark;

  f.FluentThemeData theme(Brightness brightness, f.AccentColor accent) {
    final r = contrast
        ? _contrastResources()
        : brightness == Brightness.dark
        ? const f.ResourceDictionary.dark(
            controlFillColorInputActive: Color(0xff242425),
            surfaceStrokeColorFlyout: Color(0x14ffffff),
          )
        : const f.ResourceDictionary.light(
            textFillColorPrimary: Color(0xff1b1b1b),
            surfaceStrokeColorFlyout: Color(0x14000000),
          );
    if (contrast) {
      accent = f.AccentColor.swatch({
        for (final key in [
          'darkest',
          'darker',
          'dark',
          'normal',
          'light',
          'lighter',
          'lightest',
        ])
          key: color('highlight'),
      });
    }
    final typography = _type(r.textFillColorPrimary);
    final base = f.FluentThemeData(
      brightness: brightness,
      // The package's automatic desktop density subtracts eight pixels from
      // a 32 px picker and from each navigation row.
      visualDensity: f.VisualDensity.standard,
      typography: typography,
      fasterAnimationDuration: motion ? WindowsMotion.hover : Duration.zero,
      fastAnimationDuration: motion ? WindowsMotion.feedback : Duration.zero,
      mediumAnimationDuration: motion ? WindowsMotion.entrance : Duration.zero,
      slowAnimationDuration: motion ? null : Duration.zero,
      animationCurve: WindowsMotion.control,
      toggleSwitchTheme: f.ToggleSwitchThemeData(
        animationDuration: motion ? WindowsMotion.feedback : Duration.zero,
        animationCurve: WindowsMotion.reposition,
      ),
      micaBackgroundColor: mica
          ? const Color(0x00000000)
          : r.solidBackgroundFillColorBase,
      navigationPaneTheme: const f.NavigationPaneThemeData(
        backgroundColor: Color(0x00000000),
        paneNavigationButtonIcon: f.WindowsIcons.global_nav_button,
      ),
      buttonTheme: f.ButtonThemeData(
        defaultButtonStyle: _button(
          r,
          brightness,
          accent.defaultBrushFor(brightness),
          filled: false,
        ),
        filledButtonStyle: _button(
          r,
          brightness,
          accent.defaultBrushFor(brightness),
          filled: true,
        ),
        hyperlinkButtonStyle: f.ButtonStyle(
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          ),
          // Let HyperlinkButton resolve the accent for hover and press.
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontWeight: FontWeight.w400,
              fontSize: 14,
              height: 20 / 14,
            ),
          ),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(4)),
            ),
          ),
        ),
      ),
      infoBarTheme: f.InfoBarThemeData(
        closeIcon: f.WindowsIcons.chrome_close,
        closeIconSize: 10,
        icon: (severity) => switch (severity) {
          f.InfoBarSeverity.info => f.WindowsIcons.info_solid,
          f.InfoBarSeverity.success => f.WindowsIcons.completed_solid,
          f.InfoBarSeverity.warning => f.WindowsIcons.warning,
          f.InfoBarSeverity.error => f.WindowsIcons.status_error_full,
        },
      ),

      resources: r,
      scrollbarTheme: f.ScrollbarThemeData(
        thickness: 3,
        hoveringThickness: 6,
        scrollbarColor: contrast ? color('text') : null,
        backgroundColor: contrast ? color('window') : null,
        expandContractAnimationDuration: motion ? null : Duration.zero,
      ),
      accentColor: accent,
      activeColor: contrast ? color('highlightText') : null,
      inactiveColor: r.textFillColorPrimary,
      iconTheme: f.IconThemeData(color: r.textFillColorPrimary, size: 16),
      scaffoldBackgroundColor: Color.alphaBlend(
        r.layerFillColorDefault,
        r.solidBackgroundFillColorBase,
      ),
      menuColor: contrast ? color('window') : null,
      acrylicBackgroundColor: contrast ? color('window') : null,
      acrylicFallbackColor: contrast ? color('window') : null,
      acrylicTintOpacity: mica ? null : 1,
      dialogTheme: f.ContentDialogThemeData(
        padding: const EdgeInsets.all(24),
        titlePadding: const EdgeInsets.only(bottom: 12),
        bodyPadding: EdgeInsets.zero,
        actionsPadding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 20,
        ),
        actionsSpacing: 8,
        titleStyle: typography.subtitle,
        bodyStyle: typography.body,
        decoration: BoxDecoration(
          color: contrast
              ? color('window')
              : brightness == Brightness.dark
              ? const Color(0xff2b2b2b)
              : const Color(0xffffffff),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: r.surfaceStrokeColorFlyout,
            width: contrast ? 2 : 1,
          ),
          boxShadow: contrast
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x52000000),
                    blurRadius: 36,
                    offset: Offset(0, 14),
                  ),
                  BoxShadow(
                    color: Color(0x28000000),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
        ),
        actionsDecoration: BoxDecoration(
          color: r.solidBackgroundFillColorBase,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
          border: Border(top: BorderSide(color: r.dividerStrokeColorDefault)),
        ),
      ),
    );
    final checks = f.CheckboxThemeData.standard(base);
    WidgetStateProperty<Decoration?> rounded(
      WidgetStateProperty<Decoration?>? shape,
    ) => WidgetStateProperty.resolveWith(
      (states) => (shape?.resolve(states) as BoxDecoration?)?.copyWith(
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return base.copyWith(
      checkboxTheme: f.CheckboxThemeData(
        icon: f.WindowsIcons.check_mark,
        checkedDecoration: rounded(checks.checkedDecoration),
        uncheckedDecoration: rounded(checks.uncheckedDecoration),
        thirdstateDecoration: rounded(checks.thirdstateDecoration),
      ),
    );
  }

  f.ButtonStyle _button(
    f.ResourceDictionary r,
    Brightness brightness,
    Color accent, {
    required bool filled,
  }) {
    const radius = BorderRadius.all(Radius.circular(4));
    final dark = brightness == Brightness.dark;
    final top = filled
        ? const Color(0x14ffffff)
        : dark
        ? const Color(0x0dffffff)
        : const Color(0x0f000000);
    final bottom = filled
        ? (dark ? const Color(0x20000000) : const Color(0x55000000))
        : dark
        ? const Color(0x07ffffff)
        : const Color(0x22000000);
    final bevel = f.RoundedRectangleGradientBorder(
      borderRadius: radius,
      width: 1,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: filled
            ? const [0.0, 0.90, 1.0]
            : dark
            ? const [0.0, 0.11, 0.12]
            : const [0.0, 0.89, 1.0],
        colors: [top, top, bottom],
      ),
    );
    return f.ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      ),
      shape: WidgetStateProperty.resolveWith((states) {
        final disabled = states.contains(WidgetState.disabled);
        if (contrast) {
          return RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: disabled
                  ? r.textFillColorDisabled
                  : r.controlStrokeColorDefault,
            ),
          );
        }
        if (disabled || states.contains(WidgetState.pressed)) {
          return RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: filled
                  ? r.controlFillColorTransparent
                  : r.controlStrokeColorDefault,
            ),
          );
        }
        return bevel;
      }),
      backgroundColor: contrast
          ? null
          : WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return filled
                    ? r.accentFillColorDisabled
                    : r.controlFillColorDisabled;
              }
              if (states.contains(WidgetState.pressed)) {
                return filled
                    ? Color.alphaBlend(const Color(0x26000000), accent)
                    : r.controlFillColorTertiary;
              }
              if (states.contains(WidgetState.hovered)) {
                return filled
                    ? Color.alphaBlend(const Color(0x1affffff), accent)
                    : r.controlFillColorSecondary;
              }
              return filled ? accent : r.controlFillColorDefault;
            }),
      foregroundColor: !contrast
          ? WidgetStateProperty.resolveWith((states) {
              if (!filled) {
                if (states.contains(WidgetState.disabled)) {
                  return r.textFillColorDisabled;
                }
                return states.contains(WidgetState.pressed)
                    ? r.textFillColorSecondary
                    : r.textFillColorPrimary;
              }
              if (states.contains(WidgetState.disabled)) {
                return r.textOnAccentFillColorDisabled;
              }
              if (states.contains(WidgetState.pressed)) {
                return r.textOnAccentFillColorPrimary.withValues(alpha: .70);
              }
              return r.textOnAccentFillColorPrimary;
            })
          : null,
    );
  }

  // Use the Windows variable face with optical sizing and regular-weight
  // CJK fallback. Strong Latin runs are applied by the heading renderer.
  f.Typography _type(Color foreground) {
    TextStyle face(double size, double line) => TextStyle(
      fontFamily: 'Segoe UI Variable',
      fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI'],
      fontVariations: [FontVariation('opsz', size)],
      fontSize: size,
      height: line / size,
      fontWeight: FontWeight.w400,
      color: foreground,
    );
    return f.Typography.raw(
      display: face(68, 92),
      titleLarge: face(40, 52),
      title: face(28, 36),
      subtitle: face(20, 28),
      bodyLarge: face(18, 24),
      bodyStrong: face(14, 20),
      body: face(14, 20),
      caption: face(12, 16),
    );
  }

  f.ResourceDictionary _contrastResources() {
    final bg = color('window'), fg = color('text'), muted = color('disabled');
    final button = color('button'), onButton = color('buttonText');
    final selected = color('highlight'), onSelected = color('highlightText');
    return f.ResourceDictionary.light(
      textFillColorPrimary: fg,
      textFillColorSecondary: fg,
      textFillColorTertiary: fg,
      textFillColorDisabled: muted,
      textFillColorInverse: bg,
      accentTextFillColorDisabled: muted,
      textOnAccentFillColorSelectedText: onSelected,
      textOnAccentFillColorPrimary: onSelected,
      textOnAccentFillColorSecondary: onSelected,
      textOnAccentFillColorDisabled: bg,
      controlFillColorDefault: button,
      controlFillColorSecondary: button,
      controlFillColorTertiary: button,
      controlFillColorQuarternary: button,
      controlFillColorDisabled: bg,
      controlFillColorInputActive: bg,
      controlStrongFillColorDefault: onButton,
      controlStrongFillColorDisabled: muted,
      controlSolidFillColorDefault: bg,
      subtleFillColorSecondary: Color.alphaBlend(fg.withValues(alpha: .12), bg),
      subtleFillColorTertiary: Color.alphaBlend(fg.withValues(alpha: .20), bg),
      controlAltFillColorSecondary: bg,
      controlAltFillColorTertiary: bg,
      controlAltFillColorQuarternary: bg,
      controlAltFillColorDisabled: bg,
      controlOnImageFillColorDefault: button,
      controlOnImageFillColorSecondary: button,
      controlOnImageFillColorTertiary: button,
      controlOnImageFillColorDisabled: bg,
      accentFillColorDisabled: muted,
      controlStrokeColorDefault: onButton,
      controlStrokeColorSecondary: onButton,
      controlStrokeColorOnAccentDefault: onSelected,
      controlStrokeColorOnAccentSecondary: onSelected,
      controlStrokeColorOnAccentTertiary: onSelected,
      controlStrokeColorOnAccentDisabled: muted,
      controlStrokeColorForStrongFillWhenOnImage: fg,
      cardStrokeColorDefault: fg,
      cardStrokeColorDefaultSolid: fg,
      controlStrongStrokeColorDefault: onButton,
      controlStrongStrokeColorDisabled: muted,
      surfaceStrokeColorDefault: fg,
      surfaceStrokeColorFlyout: fg,
      surfaceStrokeColorInverse: bg,
      dividerStrokeColorDefault: fg,
      focusStrokeColorOuter: fg,
      focusStrokeColorInner: bg,
      cardBackgroundFillColorDefault: bg,
      cardBackgroundFillColorSecondary: bg,
      cardBackgroundFillColorTertiary: bg,
      layerFillColorDefault: bg,
      layerFillColorAlt: bg,
      layerOnAcrylicFillColorDefault: bg,
      layerOnAccentAcrylicFillColorDefault: selected,
      layerOnMicaBaseAltFillColorDefault: bg,
      layerOnMicaBaseAltFillColorSecondary: bg,
      layerOnMicaBaseAltFillColorTertiary: bg,
      solidBackgroundFillColorBase: bg,
      solidBackgroundFillColorSecondary: bg,
      solidBackgroundFillColorTertiary: bg,
      solidBackgroundFillColorQuarternary: bg,
      solidBackgroundFillColorQuinary: bg,
      solidBackgroundFillColorSenary: bg,
      solidBackgroundFillColorBaseAlt: bg,
      systemFillColorSuccess: fg,
      systemFillColorCaution: fg,
      systemFillColorCritical: fg,
      systemFillColorNeutral: fg,
      systemFillColorSolidNeutral: fg,
      systemFillColorAttentionBackground: bg,
      systemFillColorSuccessBackground: bg,
      systemFillColorCautionBackground: bg,
      systemFillColorCriticalBackground: bg,
      systemFillColorNeutralBackground: bg,
      systemFillColorSolidAttentionBackground: bg,
      systemFillColorSolidNeutralBackground: bg,
    );
  }
}
