import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme, TargetPlatform;

/// Calculates an optically balanced inner corner radius inside a rounded parent.
double concentricRadius(double outer, double padding) =>
    math.max(0.0, outer - padding);

const List<String> appleFontFallback = [
  '.AppleSystemUIFont',
  'SF Pro Text',
  'PingFang SC',
  'Helvetica Neue',
  'Microsoft YaHei UI',
];

abstract final class AppleRadii {
  static const double macSidebar = 16;
  static const double macCard = 14;
  static const double macSheet = 20;
  static const double macRow = 10;
  static const double macThumb = 8;

  static const double iosCard = 18;
  static const double iosSheet = 28;
  static const double iosTabBar = 31;
  static const double iosThumb = 10;

  static const double capsule = 999;
}

abstract final class AppleSpacing {
  static const double macToolbarHeight = 54;
  static const double macContentInset = 10;
  static const double macSidebarExpanded = 220;
  static const double macSidebarCollapsed = 60;
  static const double macSidebarMargin = 10;

  static const double iosNavRowHeight = 54;
  static const double iosLargeTitleHeight = 68;
  static const double iosTabBarHeight = 62;
  static const double iosTabBarBottomGap = 10;
  static const double iosTabBarHorizontalMargin = 20;
  static const double iosTabBarClearance =
      iosTabBarHeight + iosTabBarBottomGap + 8;
  static const double ipadSidebarWidth = 232;
  static const double ipadResultsWidth = 280;
}

@immutable
class ApplePalette {
  const ApplePalette({
    required this.dark,
    required this.highContrast,
    required this.desktop,
    required this.accent,
    required this.accentFill,
    required this.destructive,
    required this.success,
    required this.warning,
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.fillSecondary,
    required this.fillTertiary,
    required this.hover,
    required this.selectionPill,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.glassRegular,
    required this.glassHairline,
    required this.glassTopHighlight,
    required this.glassClear,
    required this.glassClearHairline,
  });

  final bool dark;
  final bool highContrast;
  final bool desktop;

  final Color accent;
  final Color accentFill;
  final Color destructive;
  final Color success;
  final Color warning;

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color fillSecondary;
  final Color fillTertiary;
  final Color hover;
  final Color selectionPill;

  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color separator;

  final Color glassRegular;
  final Color glassHairline;
  final Color glassTopHighlight;
  final Color glassClear;
  final Color glassClearHairline;

  /// macOS Tahoe rule: default sidebar icons stay monochrome label color.
  Color get sidebarIcon => label;

  static ApplePalette of(BuildContext context, {bool? desktop}) {
    final theme = Theme.of(context);
    final isDesktop = desktop ?? theme.platform == TargetPlatform.macOS;
    final dark = theme.brightness == Brightness.dark;
    final hc = MediaQuery.highContrastOf(context);

    if (dark) {
      final accent = hc ? const Color(0xFF409CFF) : const Color(0xFF0A84FF);
      return ApplePalette(
        dark: true,
        highContrast: hc,
        desktop: isDesktop,
        accent: accent,
        // White text and checks need a darker fill than a standalone blue icon.
        accentFill: hc && !isDesktop ? const Color(0xFF005BC5) : accent,
        destructive: hc ? const Color(0xFFFF6961) : const Color(0xFFFF453A),
        success: hc ? const Color(0xFF30DB5B) : const Color(0xFF30D158),
        warning: hc ? const Color(0xFFFFB340) : const Color(0xFFFF9F0A),
        canvas: isDesktop ? const Color(0xFF1C1C1E) : const Color(0xFF000000),
        surface: isDesktop ? const Color(0xFF262629) : const Color(0xFF1C1C1E),
        surfaceElevated: const Color(0xFF2C2C2E),
        fillSecondary: const Color(0x28787880),
        fillTertiary: const Color(0x1E767680),
        hover: const Color(0x12FFFFFF),
        selectionPill: hc ? const Color(0x33FFFFFF) : const Color(0x21FFFFFF),
        label: const Color(0xFFF5F5F7),
        secondaryLabel: hc ? const Color(0xFFD1D1D6) : const Color(0xFF98989D),
        tertiaryLabel: const Color(0xFF636366),
        separator: hc ? const Color(0x66FFFFFF) : const Color(0x38545458),
        glassRegular: hc ? const Color(0xFF242428) : const Color(0xC228282C),
        glassHairline: hc ? const Color(0x66FFFFFF) : const Color(0x24FFFFFF),
        glassTopHighlight: const Color(0x33FFFFFF),
        glassClear: hc ? const Color(0xE61C1C1E) : const Color(0x941C1C1E),
        glassClearHairline: const Color(0x30FFFFFF),
      );
    }

    final accent = hc ? const Color(0xFF0040DD) : const Color(0xFF007AFF);
    return ApplePalette(
      dark: false,
      highContrast: hc,
      desktop: isDesktop,
      accent: accent,
      accentFill: accent,
      destructive: hc ? const Color(0xFFD70015) : const Color(0xFFFF3B30),
      success: hc ? const Color(0xFF248A3D) : const Color(0xFF34C759),
      warning: hc ? const Color(0xFFC93400) : const Color(0xFFFF9500),
      canvas: isDesktop ? const Color(0xFFF5F5F7) : const Color(0xFFF2F2F7),
      surface: const Color(0xFFFFFFFF),
      surfaceElevated: const Color(0xFFFFFFFF),
      fillSecondary: const Color(0x14787880),
      fillTertiary: const Color(0x10767680),
      hover: const Color(0x0A000000),
      selectionPill: hc ? const Color(0x26000000) : const Color(0x14000000),
      label: const Color(0xFF1D1D1F),
      secondaryLabel: hc ? const Color(0xFF48484A) : const Color(0xFF6E6E73),
      tertiaryLabel: const Color(0xFF8E8E93),
      separator: hc ? const Color(0x4D000000) : const Color(0x243C3C43),
      glassRegular: hc ? const Color(0xFFF7F7FA) : const Color(0xCCF7F7FA),
      glassHairline: hc ? const Color(0x42000000) : const Color(0x1A000000),
      glassTopHighlight: const Color(0xC0FFFFFF),
      glassClear: hc ? const Color(0xE61C1C1E) : const Color(0x8C1C1C1E),
      glassClearHairline: const Color(0x2EFFFFFF),
    );
  }
}

@immutable
class AppleTypography {
  const AppleTypography({
    required this.largeTitle,
    required this.title,
    required this.headline,
    required this.body,
    required this.subheadline,
    required this.footnote,
    required this.caption,
  });

  final TextStyle largeTitle;
  final TextStyle title;
  final TextStyle headline;
  final TextStyle body;
  final TextStyle subheadline;
  final TextStyle footnote;
  final TextStyle caption;

  static TextStyle _base(
    double size,
    FontWeight weight,
    Color color, {
    double? height,
    double? letterSpacing,
  }) => TextStyle(
    fontFamilyFallback: appleFontFallback,
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    decoration: TextDecoration.none,
  );

  static AppleTypography of(BuildContext context, {bool? desktop}) {
    final p = ApplePalette.of(context, desktop: desktop);
    if (p.desktop) {
      return AppleTypography(
        largeTitle: _base(22, FontWeight.w600, p.label, height: 1.24),
        title: _base(15, FontWeight.w600, p.label, height: 1.28),
        headline: _base(13, FontWeight.w600, p.label, height: 1.32),
        body: _base(13, FontWeight.w400, p.label, height: 1.36),
        subheadline: _base(12, FontWeight.w400, p.secondaryLabel, height: 1.32),
        footnote: _base(11, FontWeight.w400, p.secondaryLabel, height: 1.3),
        caption: _base(11, FontWeight.w500, p.secondaryLabel, height: 1.25),
      );
    }
    return AppleTypography(
      largeTitle: _base(
        34,
        FontWeight.w700,
        p.label,
        height: 1.15,
        letterSpacing: -0.4,
      ),
      title: _base(20, FontWeight.w600, p.label, height: 1.25),
      headline: _base(17, FontWeight.w600, p.label, height: 1.3),
      body: _base(17, FontWeight.w400, p.label, height: 1.34),
      subheadline: _base(15, FontWeight.w400, p.label, height: 1.32),
      footnote: _base(13, FontWeight.w400, p.secondaryLabel, height: 1.3),
      caption: _base(12, FontWeight.w500, p.secondaryLabel, height: 1.25),
    );
  }
}
