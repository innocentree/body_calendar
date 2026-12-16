import 'package:flutter/material.dart';

class AppColors {
  // Warm paper, ink, and restrained terracotta reflect the workout journal.
  // [primaryDark] stays light for labels and focus rings on charcoal, while
  // filled actions use the deeper colors below for white-text contrast.
  static const Color primaryLight = Color(0xFFA1422B);
  static const Color primaryDark = Color(0xFFF1B29C);
  static const Color actionLight = Color(0xFFA1422B);
  static const Color actionDark = Color(0xFF91412F);

  // Legacy alias kept for callers that do not have a BuildContext.
  static const Color primary = primaryLight;
  static const Color secondary = Color(0xFF765B3E);
  static const Color accent = Color(0xFFC26C4D);

  // Legacy aliases kept for compatibility while tone shifts quieter
  static const Color neonLime = primary;
  static const Color neonCyan = secondary;

  // Backgrounds
  static const Color backgroundLight = Color(0xFFF3EEE3);
  static const Color backgroundDark = Color(0xFF171815);

  // Semantic grouped surfaces.
  static const Color groupedBackgroundLight = backgroundLight;
  static const Color groupedBackgroundDark = backgroundDark;
  static const Color groupedSurfaceLight = Color(0xFFFFFCF5);
  static const Color groupedSurfaceDark = Color(0xFF20211D);
  static const Color elevatedSurfaceLight = Color(0xFFF8F1E5);
  static const Color elevatedSurfaceDark = Color(0xFF292B25);

  // Tinted surfaces make selection and pressed states visible without relying
  // on heavy shadows.
  static const Color primaryContainerLight = Color(0xFFF3DCD0);
  static const Color primaryContainerDark = Color(0xFF59392F);
  static const Color onPrimaryContainerLight = Color(0xFF713320);
  static const Color onPrimaryContainerDark = Color(0xFFFFE4D8);

  // Surfaces
  static const Color background = backgroundDark;
  static const Color surface = groupedSurfaceDark;
  static const Color surfaceLight = groupedSurfaceLight;
  static const Color surfaceDark = surface;

  static const Color customBackground = backgroundDark;
  static const Color customSurface = elevatedSurfaceDark;
  static const Color cardDark = groupedSurfaceDark;

  // Text
  static const Color textPrimaryLight = Color(0xFF272720);
  static const Color textSecondaryLight = Color(0xFF6E6A5F);
  static const Color textPrimaryDark = Color(0xFFF5F1E6);
  static const Color textSecondaryDark = Color(0xFFB9B5A9);

  static const Color separatorLight = Color(0xFFD7D0C2);
  static const Color separatorDark = Color(0xFF44463F);

  // States
  static const Color success = Color(0xFF34C759);
  static const Color error = Color(0xFFFF453A);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color info = Color(0xFF64D2FF);

  static const List<Color> chartColors = [
    Color(0xFFA1422B),
    Color(0xFF765B3E),
    Color(0xFFC26C4D),
    Color(0xFF3C6B64),
    Color(0xFFB07B3F),
  ];

  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFFA1422B), Color(0xFF8F3928)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient primaryGradientDark = LinearGradient(
    colors: [Color(0xFF91412F), Color(0xFF793426)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color primaryFor(Brightness brightness) =>
      brightness == Brightness.dark ? primaryDark : primaryLight;

  static Color actionFor(Brightness brightness) =>
      brightness == Brightness.dark ? actionDark : actionLight;

  static LinearGradient primaryGradientFor(Brightness brightness) =>
      brightness == Brightness.dark ? primaryGradientDark : primaryGradient;

  static Color primaryContainerFor(Brightness brightness) =>
      brightness == Brightness.dark
          ? primaryContainerDark
          : primaryContainerLight;

  static Color onPrimaryContainerFor(Brightness brightness) =>
      brightness == Brightness.dark
          ? onPrimaryContainerDark
          : onPrimaryContainerLight;

  static Color groupedBackgroundFor(Brightness brightness) =>
      brightness == Brightness.dark
          ? groupedBackgroundDark
          : groupedBackgroundLight;

  static Color groupedSurfaceFor(Brightness brightness) =>
      brightness == Brightness.dark ? groupedSurfaceDark : groupedSurfaceLight;

  static Color elevatedSurfaceFor(Brightness brightness) =>
      brightness == Brightness.dark
          ? elevatedSurfaceDark
          : elevatedSurfaceLight;

  static Color separatorFor(Brightness brightness) =>
      brightness == Brightness.dark ? separatorDark : separatorLight;

  static Color primaryTextFor(Brightness brightness) =>
      brightness == Brightness.dark ? textPrimaryDark : textPrimaryLight;

  static Color secondaryTextFor(Brightness brightness) =>
      brightness == Brightness.dark ? textSecondaryDark : textSecondaryLight;
}

extension AppColorContext on BuildContext {
  Brightness get appBrightness => Theme.of(this).brightness;
  Color get appPrimary => AppColors.primaryFor(appBrightness);
  Color get appAction => AppColors.actionFor(appBrightness);
  LinearGradient get appPrimaryGradient =>
      AppColors.primaryGradientFor(appBrightness);
  Color get appPrimaryContainer => AppColors.primaryContainerFor(appBrightness);
  Color get appOnPrimaryContainer =>
      AppColors.onPrimaryContainerFor(appBrightness);
  Color get appGroupedBackground =>
      AppColors.groupedBackgroundFor(appBrightness);
  Color get appGroupedSurface => AppColors.groupedSurfaceFor(appBrightness);
  Color get appElevatedSurface => AppColors.elevatedSurfaceFor(appBrightness);
  Color get appSeparator => AppColors.separatorFor(appBrightness);
  Color get appPrimaryText => AppColors.primaryTextFor(appBrightness);
  Color get appSecondaryText => AppColors.secondaryTextFor(appBrightness);
}
