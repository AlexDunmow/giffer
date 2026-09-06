import 'package:flutter/material.dart';

abstract final class GifferColors {
  static const canvas = Color(0xFF101211);
  static const surface = Color(0xFF181B19);
  static const surfaceRaised = Color(0xFF222623);
  static const line = Color(0xFF333834);
  static const text = Color(0xFFF2F1EC);
  static const muted = Color(0xFFA4AAA5);
  static const coral = Color(0xFFFF6B4A);
  static const mint = Color(0xFF71D9B7);
  static const warning = Color(0xFFFFC857);
}

ThemeData buildGifferTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: GifferColors.coral,
        brightness: Brightness.dark,
        surface: GifferColors.surface,
      ).copyWith(
        primary: GifferColors.coral,
        secondary: GifferColors.mint,
        surface: GifferColors.surface,
        error: const Color(0xFFFF8A80),
        onPrimary: const Color(0xFF1B0C08),
        onSurface: GifferColors.text,
      );

  return ThemeData(
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: GifferColors.canvas,
    fontFamily: 'Cantarell',
    splashFactory: InkSparkle.splashFactory,
    dividerColor: GifferColors.line,
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        color: GifferColors.text,
        fontSize: 27,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      titleLarge: TextStyle(
        color: GifferColors.text,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      titleMedium: TextStyle(
        color: GifferColors.text,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      bodyLarge: TextStyle(
        color: GifferColors.text,
        fontSize: 15,
        letterSpacing: 0,
      ),
      bodyMedium: TextStyle(
        color: GifferColors.muted,
        fontSize: 13,
        letterSpacing: 0,
      ),
      labelLarge: TextStyle(
        color: GifferColors.text,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: GifferColors.surfaceRaised,
      hintStyle: const TextStyle(color: GifferColors.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: GifferColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: GifferColors.coral, width: 1.5),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: GifferColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: GifferColors.line),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: GifferColors.text,
      contentTextStyle: TextStyle(color: GifferColors.canvas),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(6)),
      ),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: GifferColors.text,
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
      textStyle: TextStyle(color: GifferColors.canvas, fontSize: 12),
    ),
  );
}
