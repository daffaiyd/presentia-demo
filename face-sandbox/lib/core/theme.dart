import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menyimpan pilihan tema aplikasi (default: mengikuti tema sistem perangkat).
class ThemeController extends ChangeNotifier {
  static const _prefKey = 'presentia.theme';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _mode = _parse(prefs.getString(_prefKey));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setMode(ThemeMode next) async {
    if (_mode == next) return;
    _mode = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, _encode(next));
    } catch (_) {}
  }

  static ThemeMode _parse(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String _encode(ThemeMode m) => switch (m) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
}

/// Palet warna Presentia yang otomatis menyesuaikan mode terang dan gelap.
class AppColors {
  static bool _dark = false;
  static bool get isDark => _dark;
  static void setDark(bool dark) => _dark = dark;

  // Warna aksen (teks, ikon, garis) — lebih cerah di mode gelap agar kontras terjaga.
  static Color get primary => _dark ? const Color(0xFF2AA89B) : const Color(0xFF0E6B63);
  static Color get primaryDark => _dark ? const Color(0xFF1F877D) : const Color(0xFF0A524C);
  // Warna tombol / logo / hero berteks putih agar tetap kontras di kedua mode.
  static Color get primarySolid => _dark ? const Color(0xFF0E776E) : const Color(0xFF0E6B63);
  static Color get primarySoft => _dark ? const Color(0xFF163632) : const Color(0xFFE2F0EE);
  static Color get primaryTint => _dark ? const Color(0xFF132A28) : const Color(0xFFF1F8F7);
  static Color get primaryLine => _dark ? const Color(0xFF214F49) : const Color(0xFFBFDCD8);

  static Color get bg => _dark ? const Color(0xFF0F1615) : const Color(0xFFF6F8F7);
  static Color get surface => _dark ? const Color(0xFF162120) : Colors.white;
  static Color get border => _dark ? const Color(0xFF243432) : const Color(0xFFE3E9E7);
  static Color get divider => _dark ? const Color(0xFF1E2C2A) : const Color(0xFFEDF1F0);

  static Color get text => _dark ? const Color(0xFFE6EEEC) : const Color(0xFF13201E);
  static Color get textMuted => _dark ? const Color(0xFF96A8A3) : const Color(0xFF66756F);
  static Color get textFaint => _dark ? const Color(0xFF6F827D) : const Color(0xFF9AA6A2);

  static Color get amber => _dark ? const Color(0xFFF0B04E) : const Color(0xFFB26A12);
  static Color get amberSoft => _dark ? const Color(0xFF2B2112) : const Color(0xFFFEF4E4);
  static Color get amberLine => _dark ? const Color(0xFF523B1A) : const Color(0xFFF4D8A6);
  static Color get amberBar => const Color(0xFFE2A93B);

  static Color get red => _dark ? const Color(0xFFE56B57) : const Color(0xFFC2412D);
  static Color get redSoft => _dark ? const Color(0xFF2D1816) : const Color(0xFFFDECEA);
  static Color get redLine => _dark ? const Color(0xFF592A25) : const Color(0xFFF5C6BF);

  static Color get blue => _dark ? const Color(0xFF6B9EFF) : const Color(0xFF2F6BE0);
  static Color get disabled => _dark ? const Color(0xFF202D2B) : const Color(0xFFE6EBE9);
  static Color get disabledText => _dark ? const Color(0xFF60716C) : const Color(0xFFA2ADA9);
}

class AppTheme {
  static SystemUiOverlayStyle overlayStyle(bool dark) => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      );

  static ThemeData light() => _build(dark: false);

  static ThemeData dark() => _build(dark: true);

  static ThemeData _build({required bool dark}) {
    final bg = dark ? const Color(0xFF0F1615) : const Color(0xFFF6F8F7);
    final surface = dark ? const Color(0xFF162120) : Colors.white;
    final primary = dark ? const Color(0xFF2AA89B) : const Color(0xFF0E6B63);
    final text = dark ? const Color(0xFFE6EEEC) : const Color(0xFF13201E);
    final muted = dark ? const Color(0xFF96A8A3) : const Color(0xFF66756F);
    final border = dark ? const Color(0xFF243432) : const Color(0xFFE3E9E7);
    final divider = dark ? const Color(0xFF1E2C2A) : const Color(0xFFEDF1F0);
    final snackBg = dark ? const Color(0xFF22312F) : const Color(0xFF13201E);

    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0E6B63),
      primary: primary,
      surface: surface,
      onSurface: text,
      brightness: dark ? Brightness.dark : Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: 'Inter',
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: surface,
      splashFactory: InkRipple.splashFactory,
      dividerTheme: DividerThemeData(color: divider, thickness: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: text,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border)),
        titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700, color: text),
        contentTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 13.5, color: muted, height: 1.45),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionHandleColor: primary,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: snackBg,
        contentTextStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Colors.white),
      ),
    );
  }
}

class T {
  static TextStyle get h1 => TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.4, height: 1.2);
  static TextStyle get h2 => TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.3, height: 1.2);
  static TextStyle get h3 => TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text, letterSpacing: -0.2);
  static TextStyle get title => TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text);
  static TextStyle get body => TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, color: AppColors.text, height: 1.4);
  static TextStyle get bodyMuted => TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors.textMuted, height: 1.4);
  static TextStyle get small => TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: AppColors.textMuted, height: 1.35);
  static TextStyle get tiny => TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.textFaint, height: 1.3);
  static TextStyle get label => TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text);
}
