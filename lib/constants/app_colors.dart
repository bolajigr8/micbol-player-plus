import 'dart:ui';

/// Brand colours — Sunrise orange (DECISIONS D-13). Widgets use them through
/// the theme (`Theme.of(context).colorScheme`), not directly.
abstract final class AppColors {
  /// Buttons, selected tab, waveform selection.
  static const Color accent = Color(0xFFF28C28);

  /// Text and icons placed ON the accent colour.
  static const Color onAccent = Color(0xFF1A1205);

  /// Accent-coloured text on light backgrounds (readable contrast).
  static const Color accentTextLight = Color(0xFFA35200);

  /// Accent-coloured text on dark backgrounds.
  static const Color accentTextDark = Color(0xFFF7A24A);

  static const Color errorLight = Color(0xFFC62828);
  static const Color errorDark = Color(0xFFFF8A80);
}

/// Background, card and text colours for one look (from the approved mock-up).
class SurfacePalette {
  const SurfacePalette({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.text,
    required this.mutedText,
    required this.line,
  });

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color text;
  final Color mutedText;
  final Color line;

  static const SurfacePalette light = SurfacePalette(
    background: Color(0xFFF6F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFECECF0),
    text: Color(0xFF141418),
    mutedText: Color(0xFF5B5B66),
    line: Color(0xFFDEDEE4),
  );

  static const SurfacePalette dark = SurfacePalette(
    background: Color(0xFF121215),
    surface: Color(0xFF1C1C21),
    surfaceHigh: Color(0xFF27272D),
    text: Color(0xFFF3F3F5),
    mutedText: Color(0xFFA4A4AF),
    line: Color(0xFF303037),
  );

  static const SurfacePalette pureBlack = SurfacePalette(
    background: Color(0xFF000000),
    surface: Color(0xFF101013),
    surfaceHigh: Color(0xFF1C1C20),
    text: Color(0xFFF3F3F5),
    mutedText: Color(0xFF9E9EA9),
    line: Color(0xFF26262B),
  );
}
