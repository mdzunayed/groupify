import 'package:material_ui/material_ui.dart';

/// Groupify design tokens (design/Groupify app screens-page by page/14. Design System Groupify.png).
/// Text colours stay at WCAG AA on their surfaces; the design's Muted #8A8F98 is for icons only.
class AppColors {
  static const brand = Color(0xFF2563FF);
  static const onBrand = Colors.white;
  static const text = Color(0xFF0B0B0D);
  static const textMuted = Color(0xFF5B6069);
  static const iconMuted = Color(0xFF8A8F98);
  static const background = Colors.white;
  static const surface = Colors.white;
  static const surfaceMuted = Color(0xFFF1F3F6);
  static const canvas = Color(0xFFF8FAFC);
  static const accentSoft = Color(0xFFEEF3FF);
  static const border = Color(0xFFE5E7EB);
  static const successText = Color(0xFF15803D);
  static const successBackground = Color(0xFFE8F7EE);
  static const danger = Color(0xFFDC2626);
  static const dangerText = Color(0xFFB91C1C);
  static const dangerBackground = Color(0xFFFEF2F2);
  static const dangerBorder = Color(0xFFFCA5A5);
  static const ink = Color(0xFF0B0B0D);
  /// The Leader's crown (design 09); an icon colour only, never text.
  static const crown = Color(0xFFF5A623);
}

class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0;
}

class Radii {
  static const sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0;
}

class AppText {
  static const _f = 'Montserrat';
  static const display = TextStyle(fontFamily: _f, fontSize: 34, height: 42 / 34, fontWeight: FontWeight.w800, color: AppColors.text);
  static const greeting = TextStyle(fontFamily: _f, fontSize: 18, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.textMuted);
  static const name = TextStyle(fontFamily: _f, fontSize: 28, height: 1.25, fontWeight: FontWeight.w800, color: AppColors.text);
  static const section = TextStyle(fontFamily: _f, fontSize: 22, height: 28 / 22, fontWeight: FontWeight.w700, color: AppColors.text);
  static const title = TextStyle(fontFamily: _f, fontSize: 17, height: 24 / 17, fontWeight: FontWeight.w700, color: AppColors.text);
  static const body = TextStyle(fontFamily: _f, fontSize: 16, height: 1.5, fontWeight: FontWeight.w400, color: AppColors.text);
  static const muted = TextStyle(fontFamily: _f, fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w400, color: AppColors.textMuted);
  static const caption = TextStyle(fontFamily: _f, fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500, color: AppColors.textMuted);
  static const label = TextStyle(fontFamily: _f, fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w700, color: AppColors.text);
}

ThemeData buildTheme() {
  final base = ThemeData(useMaterial3: true, fontFamily: 'Montserrat',
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brand, primary: AppColors.brand, surface: AppColors.surface),
    scaffoldBackgroundColor: AppColors.background);
  return base.copyWith(
    splashFactory: InkSparkle.splashFactory,
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: AppColors.canvas,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.lg),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.lg), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.lg), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.lg), borderSide: const BorderSide(color: AppColors.brand, width: 2)),
      labelStyle: AppText.muted,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: AppColors.brand, foregroundColor: AppColors.onBrand, minimumSize: const Size.fromHeight(56),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 16, fontWeight: FontWeight.w700))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.text, minimumSize: const Size.fromHeight(52), side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 15, fontWeight: FontWeight.w700))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.brand,
      textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 15, fontWeight: FontWeight.w700))),
  );
}
