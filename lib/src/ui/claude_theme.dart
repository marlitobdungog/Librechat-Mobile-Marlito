import 'package:material_ui/material_ui.dart';

/// Look taken from Claude's own mobile app: near-black canvas, soft grey
/// reply bubbles, rust-brown user bubbles, orange accent, 16 sp body text.
/// Colors were sampled from a screenshot of the Claude app (dark); the
/// light palette is inferred from Claude's warm paper tones.
class ClaudeTheme {
  static const _accentDark = Color(0xFFD97757);
  static const _accentLight = Color(0xFFC96442);

  static const dark = ColorScheme(
    brightness: Brightness.dark,
    primary: _accentDark,
    onPrimary: Color(0xFF1F0D06),
    primaryContainer: Color(0xFF5A2817), // user bubble
    onPrimaryContainer: Color(0xFFF6E7E0),
    secondary: Color(0xFFB8B8B8),
    onSecondary: Color(0xFF111111),
    error: Color(0xFFFF8A80),
    onError: Color(0xFF2B0A07),
    errorContainer: Color(0xFF4A1F1B),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF0F0F0F),
    onSurface: Color(0xFFF1F1F1),
    onSurfaceVariant: Color(0xFF9B9B9B),
    outline: Color(0xFF5A5A5A),
    outlineVariant: Color(0xFF2C2C2C),
    surfaceContainerLowest: Color(0xFF0A0A0A),
    surfaceContainerLow: Color(0xFF171717),
    surfaceContainer: Color(0xFF1E1E1E),
    surfaceContainerHigh: Color(0xFF262626), // reply bubble
    surfaceContainerHighest: Color(0xFF2E2E2E),
    inverseSurface: Color(0xFFF1F1F1),
    onInverseSurface: Color(0xFF111111),
  );

  static const light = ColorScheme(
    brightness: Brightness.light,
    primary: _accentLight,
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFF1DCD1), // user bubble
    onPrimaryContainer: Color(0xFF3A1F12),
    secondary: Color(0xFF5E5D59),
    onSecondary: Color(0xFFFFFFFF),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF9DEDC),
    onErrorContainer: Color(0xFF410E0B),
    surface: Color(0xFFFAF9F5),
    onSurface: Color(0xFF1F1E1D),
    onSurfaceVariant: Color(0xFF73726C),
    outline: Color(0xFF9C9A92),
    outlineVariant: Color(0xFFE3E0D6),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF5F4EE),
    surfaceContainer: Color(0xFFF0EEE6),
    surfaceContainerHigh: Color(0xFFEDEBE2), // reply bubble
    surfaceContainerHighest: Color(0xFFE8E5DA),
    inverseSurface: Color(0xFF1F1E1D),
    onInverseSurface: Color(0xFFFAF9F5),
  );

  static ThemeData build(ColorScheme scheme) => ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      foregroundColor: scheme.onSurface,
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    dividerColor: scheme.outlineVariant,
  );
}
