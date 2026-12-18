import 'package:material_ui/material_ui.dart';

/// KhanaShare visual identity (brief §04). Original palette — not TGTG branding.
abstract final class KsColors {
  static const green = Color(0xFF176B45);
  static const greenDark = Color(0xFF0F4D31);
  static const greenLight = Color(0xFFE6F2EC);
  static const ivory = Color(0xFFF7F8F2);
  static const ink = Color(0xFF172A22);
  static const mutedInk = Color(0xFF52655D);
  static const border = Color(0xFFE2E6DD);
  static const amber = Color(0xFFD98E00);
  static const amberBg = Color(0xFFFFF6DE);
  static const danger = Color(0xFFC62828);
  static const dangerBg = Color(0xFFFDECEC);
}

abstract final class KsSpacing {
  static const gutter = 16.0;
  static const radius = 16.0;
  static const radiusSm = 12.0;
  static const minTouch = 48.0;
}

ThemeData buildKsTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: KsColors.green,
    primary: KsColors.green,
    onPrimary: Colors.white,
    secondary: KsColors.amber,
    surface: KsColors.ivory,
    onSurface: KsColors.ink,
    error: KsColors.danger,
  );

  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(KsSpacing.radius),
  );
  final cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(KsSpacing.radius),
    side: const BorderSide(color: KsColors.border, width: 1),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: KsColors.ivory,
    appBarTheme: const AppBarTheme(
      backgroundColor: KsColors.ivory,
      foregroundColor: KsColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: KsColors.ink,
        letterSpacing: -0.3,
      ),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        color: KsColors.ink,
        letterSpacing: -0.5,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: KsColors.ink,
        letterSpacing: -0.2,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: KsColors.ink,
      ),
      bodyLarge: TextStyle(fontSize: 16, color: KsColors.ink, height: 1.4),
      bodyMedium: TextStyle(
        fontSize: 14,
        color: KsColors.mutedInk,
        height: 1.4,
      ),
      bodySmall: TextStyle(fontSize: 12, color: KsColors.mutedInk),
    ),
    cardTheme: CardThemeData(
      shape: cardShape,
      elevation: 0,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: KsColors.greenLight,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? KsColors.green : KsColors.mutedInk,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? KsColors.green : KsColors.mutedInk,
        );
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: KsColors.greenLight,
      side: const BorderSide(color: KsColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      labelStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: KsColors.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: KsColors.green,
        foregroundColor: Colors.white,
        minimumSize: const Size(KsSpacing.minTouch, KsSpacing.minTouch),
        shape: shape,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: KsColors.green,
        side: const BorderSide(color: KsColors.green),
        minimumSize: const Size(KsSpacing.minTouch, KsSpacing.minTouch),
        shape: shape,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
        borderSide: const BorderSide(color: KsColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
        borderSide: const BorderSide(color: KsColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
        borderSide: const BorderSide(color: KsColors.green, width: 1.5),
      ),
    ),
  );
}
