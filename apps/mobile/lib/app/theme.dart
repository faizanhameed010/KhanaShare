import 'package:material_ui/material_ui.dart';

/// KhanaShare visual identity (brief §04). Original palette — not TGTG branding.
abstract final class KsColors {
  static const green = Color(0xFF176B45);
  static const ivory = Color(0xFFF7F8F2);
  static const ink = Color(0xFF172A22);
  static const amber = Color(0xFFE0A100); // deadlines
  static const danger = Color(0xFFC62828); // critical safety / errors
}

abstract final class KsSpacing {
  static const gutter = 16.0;
  static const radius = 14.0;
  static const minTouch = 48.0;
}

ThemeData buildKsTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: KsColors.green,
    primary: KsColors.green,
    surface: KsColors.ivory,
    onSurface: KsColors.ink,
    error: KsColors.danger,
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(KsSpacing.radius),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: KsColors.ivory,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        color: KsColors.ink,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: KsColors.ink,
      ),
      titleMedium: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: KsColors.ink,
      ),
      bodyLarge: TextStyle(fontSize: 16, color: KsColors.ink),
      bodyMedium: TextStyle(fontSize: 14, color: KsColors.ink),
    ),
    cardTheme: CardThemeData(shape: shape, elevation: 0, color: Colors.white),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(KsSpacing.minTouch, KsSpacing.minTouch),
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KsSpacing.radius),
      ),
    ),
  );
}
