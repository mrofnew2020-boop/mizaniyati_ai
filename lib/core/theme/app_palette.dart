import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_colors.dart';

/// لوحة ألوان التطبيق حسب المظهر: الافتراضي (داكن) أو المشرق (فاتح).
/// تُقرأ من أي شاشة بـ: final p = context.palette;
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final bool isLight;

  // الأساسيات
  final Color background;
  final Color card;
  final Color cardElevated;
  final Color divider;
  final Color primaryBlue; // اللون الأساسي (سماوي في الافتراضي، كحلي في المشرق)
  final Color primaryPink; // لون الإبراز (زهري في الافتراضي، أحمر في المشرق)
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color warning;
  final Color danger;
  final LinearGradient primaryGradient;
  final Color scrim;

  // البطاقات الزجاجية
  final Color glassBase;
  final double glassFillTop;
  final double glassFillBottom;
  final double tintFillTop;
  final double tintFillBottom;
  final Color glassBorder;
  final double glassShine;
  final List<BoxShadow> glassShadows;

  // الحقول
  final Color fieldFill;
  final Color fieldBorder;

  // القائمة الجانبية
  final double drawerFillTop;
  final double drawerFillBottom;
  final Color drawerBorder;
  final Color hairline;
  final double headerOpacity;

  // شريط التنقل السفلي
  final double navFillTop;
  final double navFillBottom;
  final Color navBorder;

  // توهجات الخلفية وتوهج الحلقة
  final List<Color> glowColors;
  final List<double> glowOpacities;
  final double ringGlow;

  const AppPalette({
    required this.isLight,
    required this.background,
    required this.card,
    required this.cardElevated,
    required this.divider,
    required this.primaryBlue,
    required this.primaryPink,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.warning,
    required this.danger,
    required this.primaryGradient,
    required this.scrim,
    required this.glassBase,
    required this.glassFillTop,
    required this.glassFillBottom,
    required this.tintFillTop,
    required this.tintFillBottom,
    required this.glassBorder,
    required this.glassShine,
    required this.glassShadows,
    required this.fieldFill,
    required this.fieldBorder,
    required this.drawerFillTop,
    required this.drawerFillBottom,
    required this.drawerBorder,
    required this.hairline,
    required this.headerOpacity,
    required this.navFillTop,
    required this.navFillBottom,
    required this.navBorder,
    required this.glowColors,
    required this.glowOpacities,
    required this.ringGlow,
  });

  /// المظهر الافتراضي: نفس ألوان AppColors الحالية تمامًا.
  static final AppPalette dark = AppPalette(
    isLight: false,
    background: AppColors.background,
    card: AppColors.card,
    cardElevated: AppColors.cardElevated,
    divider: AppColors.divider,
    primaryBlue: AppColors.primaryBlue,
    primaryPink: AppColors.primaryPink,
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    textMuted: AppColors.textMuted,
    success: AppColors.success,
    warning: AppColors.warning,
    danger: AppColors.danger,
    primaryGradient: AppColors.primaryGradient,
    scrim: const Color(0x66050810),
    glassBase: Colors.white,
    glassFillTop: 0.16,
    glassFillBottom: 0.04,
    tintFillTop: 0.22,
    tintFillBottom: 0.07,
    glassBorder: Colors.white.withOpacity(0.16),
    glassShine: 0.35,
    glassShadows: const [],
    fieldFill: Colors.white.withOpacity(0.07),
    fieldBorder: Colors.white.withOpacity(0.14),
    drawerFillTop: 0.20,
    drawerFillBottom: 0.05,
    drawerBorder: Colors.white.withOpacity(0.22),
    hairline: Colors.white.withOpacity(0.20),
    headerOpacity: 0.40,
    navFillTop: 0.14,
    navFillBottom: 0.05,
    navBorder: Colors.white.withOpacity(0.28),
    glowColors: const [
      AppColors.primaryBlue,
      AppColors.primaryPink,
      Color(0xFF7C5CFF),
    ],
    glowOpacities: const [0.50, 0.45, 0.45],
    ringGlow: 0.6,
  );

  /// المظهر المشرق: فانيلا 60% + كحلي 30% + أحمر 10%.
  static final AppPalette light = AppPalette(
    isLight: true,
    background: const Color(0xFFF6EFE2),
    card: const Color(0xFFFFFFFF),
    cardElevated: const Color(0xFFEFE6D3),
    divider: const Color(0xFFE3D9C4),
    primaryBlue: const Color(0xFF1F2B4D),
    primaryPink: const Color(0xFFFF3B3B),
    textPrimary: const Color(0xFF1C2541),
    textSecondary: const Color(0xFF5B6482),
    textMuted: const Color(0xFF7A8099),
    success: const Color(0xFF0E9F8E),
    warning: const Color(0xFFC77700),
    danger: const Color(0xFFD62F3F),
    primaryGradient: const LinearGradient(
      colors: [Color(0xFF1F2B4D), Color(0xFFFF3B3B)],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    ),
    scrim: const Color(0x331C2541),
    glassBase: Colors.white,
    glassFillTop: 0.92,
    glassFillBottom: 0.78,
    tintFillTop: 0.16,
    tintFillBottom: 0.08,
    glassBorder: const Color(0xFF1C2541).withOpacity(0.10),
    glassShine: 0.90,
    glassShadows: [
      BoxShadow(
        color: const Color(0xFF1C2541).withOpacity(0.06),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ],
    fieldFill: Colors.white.withOpacity(0.90),
    fieldBorder: const Color(0xFF1C2541).withOpacity(0.18),
    drawerFillTop: 0.92,
    drawerFillBottom: 0.80,
    drawerBorder: const Color(0xFF1C2541).withOpacity(0.10),
    hairline: const Color(0xFF1C2541).withOpacity(0.10),
    headerOpacity: 0.95,
    navFillTop: 0.92,
    navFillBottom: 0.85,
    navBorder: const Color(0xFF1C2541).withOpacity(0.10),
    glowColors: const [
      Color(0xFFFF3B3B),
      Color(0xFF1F2B4D),
      Color(0xFFFFB46B),
    ],
    glowOpacities: const [0.14, 0.12, 0.28],
    ringGlow: 0.20,
  );

  /// لون حالة الصرف حسب نسبة الاستهلاك من السقف.
  Color statusColor(double ratio) {
    if (ratio >= 1.0) return danger;
    if (ratio >= 0.85) return warning;
    if (ratio >= 0.65) return primaryPink;
    return success;
  }

  /// نمط شريطي الحالة والتنقل في الأندرويد حسب المظهر.
  SystemUiOverlayStyle get systemOverlay => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
        statusBarBrightness: isLight ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: background,
        systemNavigationBarIconBrightness:
            isLight ? Brightness.dark : Brightness.light,
      );

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return t < 0.5 ? this : other;
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.dark;
}
