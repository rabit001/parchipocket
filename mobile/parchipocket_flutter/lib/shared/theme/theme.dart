import 'package:flutter/material.dart';

class PpColors {
  static const Color forest = Color(0xFF126344);
  static const Color forestLight = Color(0xFF1C7854);
  static const Color page = Color(0xFFF6F9F3);
  static const Color card = Colors.white;
  static const Color soft = Color(0xFFDEEFE3);
  static const Color ink = Color(0xFF131F17);
  static const Color secondary = Color(0xFF616F64);
  static const Color border = Color(0xFFDBE3DC);
  static const Color error = Color(0xFFB2332B);
  static const Color errorSoft = Color(0xFFFFEDEC);
  static const Color warning = Color(0xFFFAC85B);
}

class PpSpacing {
  static const double s4 = 4.0;
  static const double s8 = 8.0;
  static const double s12 = 12.0;
  static const double s16 = 16.0;
  static const double s20 = 20.0;
  static const double s24 = 24.0;
}

class PpRadii {
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
}

@immutable
class PpThemeColors extends ThemeExtension<PpThemeColors> {
  const PpThemeColors({
    required this.page,
    required this.card,
    required this.soft,
    required this.border,
    required this.ink,
    required this.secondary,
    required this.accent,
    required this.accentText,
    required this.error,
    required this.errorSoft,
  });

  final Color page;
  final Color card;
  final Color soft;
  final Color border;
  final Color ink;
  final Color secondary;
  final Color accent;
  final Color accentText;
  final Color error;
  final Color errorSoft;

  static const PpThemeColors light = PpThemeColors(
    page: Color(0xFFF6F9F3),
    card: Colors.white,
    soft: Color(0xFFDEEFE3),
    border: Color(0xFFDBE3DC),
    ink: Color(0xFF131F17),
    secondary: Color(0xFF5A685D),
    accent: PpColors.forest,
    accentText: PpColors.forest,
    error: PpColors.error,
    errorSoft: PpColors.errorSoft,
  );

  static const PpThemeColors dark = PpThemeColors(
    page: Color(0xFF111713),
    card: Color(0xFF1A221C),
    soft: Color(0xFF223026),
    border: Color(0xFF2C392F),
    ink: Color(0xFFE8EDE9),
    secondary: Color(0xFF98A69C),
    accent: PpColors.forest,
    accentText: Color(0xFF4DB687),
    error: Color(0xFFE57373),
    errorSoft: Color(0xFF3B201E),
  );

  static PpThemeColors of(BuildContext context) {
    final ext = Theme.of(context).extension<PpThemeColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  PpThemeColors copyWith({
    Color? page,
    Color? card,
    Color? soft,
    Color? border,
    Color? ink,
    Color? secondary,
    Color? accent,
    Color? accentText,
    Color? error,
    Color? errorSoft,
  }) => PpThemeColors(
    page: page ?? this.page,
    card: card ?? this.card,
    soft: soft ?? this.soft,
    border: border ?? this.border,
    ink: ink ?? this.ink,
    secondary: secondary ?? this.secondary,
    accent: accent ?? this.accent,
    accentText: accentText ?? this.accentText,
    error: error ?? this.error,
    errorSoft: errorSoft ?? this.errorSoft,
  );

  @override
  PpThemeColors lerp(ThemeExtension<PpThemeColors>? other, double t) {
    if (other is! PpThemeColors) return this;
    return PpThemeColors(
      page: Color.lerp(page, other.page, t)!,
      card: Color.lerp(card, other.card, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      border: Color.lerp(border, other.border, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      error: Color.lerp(error, other.error, t)!,
      errorSoft: Color.lerp(errorSoft, other.errorSoft, t)!,
    );
  }
}

ThemeData buildPpTheme() {
  const tokens = PpThemeColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: PpColors.forest,
    brightness: Brightness.light,
  ).copyWith(
    primary: tokens.accent,
    onPrimary: Colors.white,
    surface: tokens.card,
    onSurface: tokens.ink,
    error: tokens.error,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.page,
    fontFamily: 'Roboto',
    extensions: const <ThemeExtension<dynamic>>[tokens],
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.page,
      foregroundColor: tokens.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: tokens.ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: tokens.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PpRadii.lg),
        side: BorderSide(color: tokens.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.card,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: PpSpacing.s16,
        vertical: PpSpacing.s12,
      ),
      hintStyle: TextStyle(color: tokens.secondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.accent, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: tokens.accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PpRadii.md),
        ),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: tokens.ink,
        side: BorderSide(color: tokens.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PpRadii.md),
        ),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.border,
      thickness: 1,
      space: 1,
    ),
  );
}

ThemeData buildPpDarkTheme() {
  const tokens = PpThemeColors.dark;

  final scheme = ColorScheme.fromSeed(
    seedColor: PpColors.forest,
    brightness: Brightness.dark,
  ).copyWith(
    primary: tokens.accentText,
    onPrimary: const Color(0xFF0A2418),
    surface: tokens.card,
    onSurface: tokens.ink,
    error: tokens.error,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.page,
    fontFamily: 'Roboto',
    extensions: const <ThemeExtension<dynamic>>[tokens],
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.page,
      foregroundColor: tokens.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: tokens.ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: tokens.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PpRadii.lg),
        side: BorderSide(color: tokens.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.card,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: PpSpacing.s16,
        vertical: PpSpacing.s12,
      ),
      hintStyle: TextStyle(color: tokens.secondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(PpRadii.md),
        borderSide: BorderSide(color: tokens.accentText, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: tokens.accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PpRadii.md),
        ),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: tokens.ink,
        side: BorderSide(color: tokens.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PpRadii.md),
        ),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.border,
      thickness: 1,
      space: 1,
    ),
  );
}
