import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_spacing.dart';

/// The three looks (D-09): Light, Dark and Pure black, all with Sunrise orange.
abstract final class AppTheme {
  static ThemeData light() => _build(Brightness.light, SurfacePalette.light);
  static ThemeData dark() => _build(Brightness.dark, SurfacePalette.dark);
  static ThemeData pureBlack() => _build(Brightness.dark, SurfacePalette.pureBlack);

  static ThemeData _build(Brightness brightness, SurfacePalette p) {
    final isDark = brightness == Brightness.dark;
    final accentText = isDark ? AppColors.accentTextDark : AppColors.accentTextLight;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: AppColors.accent,
      onPrimary: AppColors.onAccent,
      primaryContainer: Color.alphaBlend(AppColors.accent.withValues(alpha: 0.22), p.surface),
      onPrimaryContainer: p.text,
      secondary: accentText,
      onSecondary: isDark ? AppColors.onAccent : const Color(0xFFFFFFFF),
      error: isDark ? AppColors.errorDark : AppColors.errorLight,
      onError: isDark ? const Color(0xFF1A0505) : const Color(0xFFFFFFFF),
      surface: p.background,
      onSurface: p.text,
      onSurfaceVariant: p.mutedText,
      surfaceContainerLowest: p.background,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surfaceHigh,
      surfaceContainerHighest: p.surfaceHigh,
      outline: p.mutedText,
      outlineVariant: p.line,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      dividerColor: p.line,
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radius)),
      ),
      // The part still to come is pale, so a little progress doesn't look like a full line.
      progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: p.mutedText.withValues(alpha: 0.2)),
      listTileTheme: ListTileThemeData(iconColor: p.mutedText, textColor: p.text),
    );
  }
}
