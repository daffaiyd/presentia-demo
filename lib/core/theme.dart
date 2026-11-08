import 'package:flutter/material.dart';

class AppColors {
  static const primary = Color(0xFF0E6B63);
  static const primaryDark = Color(0xFF0A524C);
  static const primarySoft = Color(0xFFE2F0EE);
  static const primaryTint = Color(0xFFF1F8F7);
  static const primaryLine = Color(0xFFBFDCD8);

  static const bg = Color(0xFFF6F8F7);
  static const surface = Colors.white;
  static const border = Color(0xFFE3E9E7);
  static const divider = Color(0xFFEDF1F0);

  static const text = Color(0xFF13201E);
  static const textMuted = Color(0xFF66756F);
  static const textFaint = Color(0xFF9AA6A2);

  static const amber = Color(0xFFB26A12);
  static const amberSoft = Color(0xFFFEF4E4);
  static const amberLine = Color(0xFFF4D8A6);
  static const amberBar = Color(0xFFE2A93B);

  static const red = Color(0xFFC2412D);
  static const redSoft = Color(0xFFFDECEA);
  static const redLine = Color(0xFFF5C6BF);

  static const blue = Color(0xFF2F6BE0);
  static const disabled = Color(0xFFE6EBE9);
  static const disabledText = Color(0xFFA2ADA9);
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      surface: AppColors.surface,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.bg,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: AppColors.text,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppColors.primary,
        selectionHandleColor: AppColors.primary,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.text,
      ),
    );
  }
}

class T {
  static const h1 = TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.4, height: 1.2);
  static const h2 = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.3, height: 1.2);
  static const h3 = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.2);
  static const title = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text);
  static const body = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, color: AppColors.text, height: 1.4);
  static const bodyMuted = TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textMuted, height: 1.4);
  static const small = TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppColors.textMuted, height: 1.35);
  static const tiny = TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.textFaint, height: 1.3);
  static const label = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text);
}
