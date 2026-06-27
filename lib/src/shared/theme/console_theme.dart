import 'package:flutter/material.dart';

class ConsoleColors extends ThemeExtension<ConsoleColors> {
  const ConsoleColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.textDim,
    required this.accent,
    required this.accentText,
    required this.accentSoft,
    required this.accentBorder,
    required this.good,
    required this.warn,
    required this.bad,
    required this.idle,
  });

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color text;
  final Color textMuted;
  final Color textDim;
  final Color accent;
  final Color accentText;
  final Color accentSoft;
  final Color accentBorder;
  final Color good;
  final Color warn;
  final Color bad;
  final Color idle;

  @override
  ConsoleColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? text,
    Color? textMuted,
    Color? textDim,
    Color? accent,
    Color? accentText,
    Color? accentSoft,
    Color? accentBorder,
    Color? good,
    Color? warn,
    Color? bad,
    Color? idle,
  }) {
    return ConsoleColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      textDim: textDim ?? this.textDim,
      accent: accent ?? this.accent,
      accentText: accentText ?? this.accentText,
      accentSoft: accentSoft ?? this.accentSoft,
      accentBorder: accentBorder ?? this.accentBorder,
      good: good ?? this.good,
      warn: warn ?? this.warn,
      bad: bad ?? this.bad,
      idle: idle ?? this.idle,
    );
  }

  @override
  ConsoleColors lerp(ThemeExtension<ConsoleColors>? other, double t) {
    if (other is! ConsoleColors) {
      return this;
    }
    return ConsoleColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textDim: Color.lerp(textDim, other.textDim, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentBorder: Color.lerp(accentBorder, other.accentBorder, t)!,
      good: Color.lerp(good, other.good, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      idle: Color.lerp(idle, other.idle, t)!,
    );
  }
}

extension ConsoleThemeContext on BuildContext {
  ConsoleColors get consoleColors => Theme.of(this).extension<ConsoleColors>()!;
}

ThemeData buildConsoleTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final colors = isDark ? _darkConsoleColors : _lightConsoleColors;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: brightness,
      surface: colors.surface,
    ),
    scaffoldBackgroundColor: colors.background,
    fontFamily: 'Segoe UI',
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
      bodyColor: colors.text,
      displayColor: colors.text,
      fontFamily: 'Segoe UI',
    ),
    iconTheme: IconThemeData(color: colors.textMuted),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surface,
      contentTextStyle: TextStyle(color: colors.text),
      behavior: SnackBarBehavior.floating,
    ),
    extensions: <ThemeExtension<dynamic>>[colors],
  );
}

const _darkConsoleColors = ConsoleColors(
  background: Color(0xFF070B18),
  surface: Color(0xFF10172A),
  surfaceAlt: Color(0xFF151F36),
  border: Color(0xFF263250),
  text: Color(0xFFF4F7FB),
  textMuted: Color(0xFFB4BED3),
  textDim: Color(0xFF7E89A6),
  accent: Color(0xFF6D78FF),
  accentText: Color(0xFF9F7AEA),
  accentSoft: Color(0x332F63FF),
  accentBorder: Color(0x995B7CFF),
  good: Color(0xFF32D583),
  warn: Color(0xFFFDB022),
  bad: Color(0xFFFF5C74),
  idle: Color(0xFF7A849D),
);

const _lightConsoleColors = ConsoleColors(
  background: Color(0xFFEFF2F8),
  surface: Color(0xFFFFFFFF),
  surfaceAlt: Color(0xFFF6F7FC),
  border: Color(0xFFD8DDEA),
  text: Color(0xFF182033),
  textMuted: Color(0xFF5D6680),
  textDim: Color(0xFF8C94A8),
  accent: Color(0xFF5A62F2),
  accentText: Color(0xFF6741D9),
  accentSoft: Color(0x1F5A62F2),
  accentBorder: Color(0x665A62F2),
  good: Color(0xFF168A4A),
  warn: Color(0xFFC77700),
  bad: Color(0xFFD92D4A),
  idle: Color(0xFF7A849D),
);
