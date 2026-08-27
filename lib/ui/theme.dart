import 'package:flutter/material.dart';

/// Charte WORLD KONNEKT DIGITAL : navy + or.
class WkdColors {
  static const navy = Color(0xFF081B3A);
  static const navyDeep = Color(0xFF060F22);
  static const navySurface = Color(0xFF0C2044);
  static const navyCard = Color(0xFF13284C);
  static const gold = Color(0xFFD6AA48);
  static const goldLight = Color(0xFFF0D080);
  static const goldDark = Color(0xFF9C7A2E);
  static const ink = Color(0xFFE8ECF6);
  static const inkDim = Color(0xFF9BA9C4);
  static const danger = Color(0xFFE5646A);
}

ThemeData buildTheme(Brightness brightness) {
  // Marque sombre : on rend l'app en navy quel que soit le réglage système.
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: WkdColors.gold,
    onPrimary: WkdColors.navy,
    primaryContainer: WkdColors.goldDark,
    onPrimaryContainer: WkdColors.goldLight,
    secondary: WkdColors.goldLight,
    onSecondary: WkdColors.navy,
    secondaryContainer: Color(0xFF243B62),
    onSecondaryContainer: WkdColors.goldLight,
    tertiary: WkdColors.goldLight,
    onTertiary: WkdColors.navy,
    error: WkdColors.danger,
    onError: WkdColors.navyDeep,
    surface: WkdColors.navySurface,
    onSurface: WkdColors.ink,
    onSurfaceVariant: WkdColors.inkDim,
    surfaceContainerLowest: WkdColors.navyDeep,
    surfaceContainerLow: WkdColors.navy,
    surfaceContainer: WkdColors.navySurface,
    surfaceContainerHigh: WkdColors.navyCard,
    surfaceContainerHighest: Color(0xFF1A315A),
    outline: Color(0xFF3C517A),
    outlineVariant: Color(0xFF2A3F63),
    inverseSurface: WkdColors.ink,
    onInverseSurface: WkdColors.navy,
    inversePrimary: WkdColors.goldDark,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: WkdColors.gold,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: WkdColors.navy,
    canvasColor: WkdColors.navy,
    appBarTheme: const AppBarTheme(
      backgroundColor: WkdColors.navy,
      foregroundColor: WkdColors.ink,
      elevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: WkdColors.navyDeep,
      indicatorColor: WkdColors.gold.withValues(alpha: 0.22),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 11, color: WkdColors.inkDim),
      ),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? WkdColors.gold
                : WkdColors.inkDim,
          )),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: WkdColors.navyCard,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? WkdColors.gold : WkdColors.inkDim),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected)
          ? WkdColors.goldDark.withValues(alpha: 0.6)
          : WkdColors.navyDeep),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: WkdColors.gold,
      linearTrackColor: WkdColors.navyDeep,
    ),
    listTileTheme: const ListTileThemeData(iconColor: WkdColors.goldLight),
    dialogTheme: const DialogThemeData(backgroundColor: WkdColors.navyCard),
    textTheme: Typography.whiteMountainView.apply(
      bodyColor: WkdColors.ink,
      displayColor: WkdColors.ink,
    ),
  );
}
