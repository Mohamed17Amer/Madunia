import 'package:flutter/material.dart';

/// Colours for bill lines. The manager / resident can pick one per line,
/// and the "changing colours" setting rotates through them.
class ItemPalette {
  ItemPalette._();

  static const colors = <Color>[
    Color(0xFF2E7D6B), // teal green
    Color(0xFF3B6FB6), // blue
    Color(0xFF8E4FB5), // purple
    Color(0xFFC0563A), // brick
    Color(0xFFD28A1E), // amber
    Color(0xFF2B8FA8), // sea
    Color(0xFFB0416A), // berry
    Color(0xFF5E7D2E), // olive
    Color(0xFF6B5B95), // dusk
    Color(0xFF9C6B3C), // coffee
    Color(0xFF3D8B5A), // leaf
    Color(0xFF4A5A7A), // slate
  ];

  static Color byIndex(int i) => colors[i.abs() % colors.length];

  /// Stable default colour for a line without a chosen colour.
  static Color forKey(String key) => byIndex(key.hashCode);
}

class AppTheme {
  AppTheme._();

  static const seed = Color(0xFF2E7D6B);
  static const font = 'Cairo';

  static ThemeData light(Color seedColor) => _build(
    ColorScheme.fromSeed(seedColor: seedColor, brightness: Brightness.light),
  );

  static ThemeData dark(Color seedColor) => _build(
    ColorScheme.fromSeed(seedColor: seedColor, brightness: Brightness.dark),
  );

  static ThemeData _build(ColorScheme cs) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      fontFamily: font,
      scaffoldBackgroundColor: cs.surface,
      visualDensity: VisualDensity.standard,
    );
    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: cs.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cs.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cs.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        // Readable hint / label colours on the filled fields, light and dark.
        hintStyle: TextStyle(fontFamily: font, color: cs.onSurfaceVariant.withValues(alpha: 0.72), fontWeight: FontWeight.w400),
        labelStyle: TextStyle(fontFamily: font, color: cs.onSurfaceVariant),
        floatingLabelStyle: TextStyle(fontFamily: font, color: cs.primary, fontWeight: FontWeight.w600),
        helperStyle: TextStyle(fontFamily: font, color: cs.onSurfaceVariant.withValues(alpha: 0.85), fontSize: 12),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(
            fontFamily: font,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: const TextStyle(fontFamily: font),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        indicatorColor: cs.primaryContainer,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontFamily: font, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      dividerTheme: DividerThemeData(color: cs.outlineVariant.withValues(alpha: 0.5)),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
      ),
    );
  }
}
