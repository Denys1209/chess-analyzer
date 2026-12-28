import 'package:flutter/material.dart';

/// Centralized dark-slate and emerald color tokens for Chess Analyzer.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surfaceDeep,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.emerald,
    required this.emeraldLight,
    required this.emeraldDarkBg,
    required this.emeraldText,
    required this.textPrimary,
    required this.textSecondary,
    required this.textSubtle,
    required this.textMuted,
    required this.disabled,
    required this.sky,
    required this.amber,
    required this.amberLight,
    required this.amberText,
    required this.amberDarkBg,
    required this.blunderRed,
    required this.missOrange,
    required this.mistakeAmber,
    required this.errorRose,
    required this.errorText,
    required this.errorDarkBg,
  });

  final Color background;
  final Color surfaceDeep;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color emerald;
  final Color emeraldLight;
  final Color emeraldDarkBg;
  final Color emeraldText;
  final Color textPrimary;
  final Color textSecondary;
  final Color textSubtle;
  final Color textMuted;
  final Color disabled;
  final Color sky;
  final Color amber;
  final Color amberLight;
  final Color amberText;
  final Color amberDarkBg;
  final Color blunderRed;
  final Color missOrange;
  final Color mistakeAmber;
  final Color errorRose;
  final Color errorText;
  final Color errorDarkBg;

  /// Canonical dark theme palette with WCAG AA contrast ratios.
  static const AppPalette dark = AppPalette(
    background: Color(0xFF0F172A),
    surfaceDeep: Color(0xFF0B1120),
    surface: Color(0xFF1E293B),
    surfaceElevated: Color(0xFF273449),
    border: Color(0xFF334155),
    emerald: Color(0xFF10B981),
    emeraldLight: Color(0xFF34D399),
    emeraldDarkBg: Color(0xFF064E3B),
    emeraldText: Color(0xFFA7F3D0),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFFE2E8F0),
    textSubtle: Color(0xFFCBD5E1),
    textMuted: Color(0xFF94A3B8),
    disabled: Color(0xFF64748B),
    sky: Color(0xFF38BDF8),
    amber: Color(0xFFF59E0B),
    amberLight: Color(0xFFFBBF24),
    amberText: Color(0xFFFDE68A),
    amberDarkBg: Color(0xFF451A03),
    blunderRed: Color(0xFFEF4444),
    missOrange: Color(0xFFF97316),
    mistakeAmber: Color(0xFFF59E0B),
    errorRose: Color(0xFFF43F5E),
    errorText: Color(0xFFFECDD3),
    errorDarkBg: Color(0xFF4C0519),
  );

  /// Retrieves [AppPalette] from [context], falling back to [AppPalette.dark].
  static AppPalette of(BuildContext context) {
    return Theme.of(context).extension<AppPalette>() ?? AppPalette.dark;
  }

  @override
  AppPalette copyWith({
    Color? background,
    Color? surfaceDeep,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? emerald,
    Color? emeraldLight,
    Color? emeraldDarkBg,
    Color? emeraldText,
    Color? textPrimary,
    Color? textSecondary,
    Color? textSubtle,
    Color? textMuted,
    Color? disabled,
    Color? sky,
    Color? amber,
    Color? amberLight,
    Color? amberText,
    Color? amberDarkBg,
    Color? blunderRed,
    Color? missOrange,
    Color? mistakeAmber,
    Color? errorRose,
    Color? errorText,
    Color? errorDarkBg,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surfaceDeep: surfaceDeep ?? this.surfaceDeep,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      emerald: emerald ?? this.emerald,
      emeraldLight: emeraldLight ?? this.emeraldLight,
      emeraldDarkBg: emeraldDarkBg ?? this.emeraldDarkBg,
      emeraldText: emeraldText ?? this.emeraldText,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textSubtle: textSubtle ?? this.textSubtle,
      textMuted: textMuted ?? this.textMuted,
      disabled: disabled ?? this.disabled,
      sky: sky ?? this.sky,
      amber: amber ?? this.amber,
      amberLight: amberLight ?? this.amberLight,
      amberText: amberText ?? this.amberText,
      amberDarkBg: amberDarkBg ?? this.amberDarkBg,
      blunderRed: blunderRed ?? this.blunderRed,
      missOrange: missOrange ?? this.missOrange,
      mistakeAmber: mistakeAmber ?? this.mistakeAmber,
      errorRose: errorRose ?? this.errorRose,
      errorText: errorText ?? this.errorText,
      errorDarkBg: errorDarkBg ?? this.errorDarkBg,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      surfaceDeep: Color.lerp(surfaceDeep, other.surfaceDeep, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      emeraldLight: Color.lerp(emeraldLight, other.emeraldLight, t)!,
      emeraldDarkBg: Color.lerp(emeraldDarkBg, other.emeraldDarkBg, t)!,
      emeraldText: Color.lerp(emeraldText, other.emeraldText, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textSubtle: Color.lerp(textSubtle, other.textSubtle, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      disabled: Color.lerp(disabled, other.disabled, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      amberLight: Color.lerp(amberLight, other.amberLight, t)!,
      amberText: Color.lerp(amberText, other.amberText, t)!,
      amberDarkBg: Color.lerp(amberDarkBg, other.amberDarkBg, t)!,
      blunderRed: Color.lerp(blunderRed, other.blunderRed, t)!,
      missOrange: Color.lerp(missOrange, other.missOrange, t)!,
      mistakeAmber: Color.lerp(mistakeAmber, other.mistakeAmber, t)!,
      errorRose: Color.lerp(errorRose, other.errorRose, t)!,
      errorText: Color.lerp(errorText, other.errorText, t)!,
      errorDarkBg: Color.lerp(errorDarkBg, other.errorDarkBg, t)!,
    );
  }
}
