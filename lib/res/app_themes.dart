import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

enum AppThemeType {
  system,
  light,
  dark,
  amoled,
  glow,
}

class AppTheme {
  final String name;
  final Color backgroundColor;
  final Color surfaceColor; // Restored for Widget vs Background differentiation
  final Color accentColor;
  final Color variantColor;
  final Color textColor;
  final Color iconColor;
  final Color? shadowLightColor;
  final Color? shadowDarkColor;
  final Brightness brightness;
  final double depth;
  final double intensity;

  const AppTheme({
    required this.name,
    required this.backgroundColor,
    required this.surfaceColor,
    required this.accentColor,
    required this.variantColor,
    required this.textColor,
    required this.iconColor,
    this.shadowLightColor,
    this.shadowDarkColor,
    required this.brightness,
    this.depth = 4,
    this.intensity = 0.6,
  });
}

class AppThemes {
  // Saved "Glow" look as the new "Light" theme per user request
  static final lightTheme = AppTheme(
    name: 'theme.light',
    backgroundColor: const Color(0xFFE0E5EC),
    surfaceColor: const Color(0xFFE0E5EC), // Standard Neumorphic match
    accentColor: Colors.pinkAccent,
    variantColor: Colors.purpleAccent,
    textColor: Colors.black87,
    iconColor: Colors.black54,
    brightness: Brightness.light,
    // High Intensity Glow (from previous Glow theme)
    shadowLightColor: Colors.white,
    shadowDarkColor:
        Colors.pinkAccent.withValues(alpha: 0.8), // Strong Pink Shadow
    intensity: 1.0,
    depth: 20,
  );

  // New Dark Theme - Website Color Palette
  static final darkTheme = AppTheme(
    name: 'theme.dark',
    backgroundColor: const Color(0xFF1E2A3A), // Koyu lacivert (website)
    surfaceColor: const Color(0xFF2C3E50), // Koyu gri-mavi kart rengi
    accentColor: const Color(0xFF00D9FF), // Cyan/turkuaz accent
    variantColor: const Color(0xFF7C3AED), // Mor secondary
    textColor: Colors.white,
    iconColor: const Color(0xFF8B9DC3), // Soluk mavi ikonlar
    brightness: Brightness.dark,
    // Website-inspired shadows
    shadowLightColor: const Color(0xFF3D4F6F), // Parlak gölge
    shadowDarkColor: const Color(0xFF0F1A24), // Koyu gölge
    intensity: 0.7,
    depth: 4,
  );

  // Keeping explicit Glow for legacy or extra pop if needed
  static final glowTheme = AppTheme(
    name: 'Glow',
    backgroundColor: const Color(0xFFE0E5EC),
    surfaceColor: Colors.white, // White widgets for this specific look
    accentColor: Colors.pinkAccent,
    variantColor: Colors.purpleAccent,
    textColor: Colors.black87,
    iconColor: Colors.black54,
    brightness: Brightness.light,
    shadowLightColor: Colors.white,
    shadowDarkColor: Colors.pinkAccent.withValues(alpha: 1.0),
    intensity: 1.0,
    depth: 20,
  );

  // Pure Black AMOLED Theme - for OLED screens
  static final amoledTheme = AppTheme(
    name: 'theme.amoled',
    backgroundColor: const Color(0xFF000000), // Pure Black
    surfaceColor: const Color(0xFF1A1A1A), // Very dark grey for widgets
    accentColor: Colors.pinkAccent,
    variantColor: Colors.purpleAccent,
    textColor: Colors.white,
    iconColor: Colors.white70,
    brightness: Brightness.dark,
    // Subtle shadows for black background
    shadowLightColor: const Color(0xFF2A2A2A), // Lighter grey for top-left
    shadowDarkColor: const Color(0xFF000000), // Black for bottom-right
    intensity: 0.5,
    depth: 3,
  );

  static AppTheme getTheme(AppThemeType type) {
    switch (type) {
      case AppThemeType.light:
        return lightTheme;
      case AppThemeType.glow:
        return glowTheme;
      case AppThemeType.dark:
        return darkTheme;
      case AppThemeType.amoled:
        return amoledTheme;
      case AppThemeType.system:
        return SchedulerBinding
                    .instance.platformDispatcher.platformBrightness ==
                Brightness.dark
            ? darkTheme
            : lightTheme;
    }
  }
}
