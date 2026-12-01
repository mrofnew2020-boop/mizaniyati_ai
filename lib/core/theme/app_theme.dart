import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_palette.dart';
import 'glass.dart';

class AppTheme {
  AppTheme._();

  /// المظهر الافتراضي (داكن)
  static ThemeData get darkTheme => _build(AppPalette.dark);

  /// المظهر المشرق (فاتح)
  static ThemeData get lightTheme => _build(AppPalette.light);

  static ThemeData _build(AppPalette p) {
    final isLight = p.isLight;

    final colorScheme = isLight
        ? ColorScheme.light(
            primary: p.primaryBlue,
            secondary: p.primaryPink,
            surface: p.card,
            error: p.danger,
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onSurface: p.textPrimary,
            onError: Colors.white,
          )
        : ColorScheme.dark(
            primary: p.primaryBlue,
            secondary: p.primaryPink,
            surface: p.card,
            error: p.danger,
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onSurface: p.textPrimary,
            onError: Colors.white,
          );

    final baseText = isLight
        ? ThemeData.light().textTheme.apply(
            bodyColor: p.textPrimary, displayColor: p.textPrimary)
        : ThemeData.dark().textTheme;

    return ThemeData(
      useMaterial3: true,
      brightness: isLight ? Brightness.light : Brightness.dark,
      colorScheme: colorScheme,
      extensions: <ThemeExtension<dynamic>>[p],
      // الشاشات شفافة: الخلفية الزجاجية تأتي من GlassPageTransitionsBuilder
      scaffoldBackgroundColor: Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: GlassPageTransitionsBuilder(),
        TargetPlatform.iOS: GlassPageTransitionsBuilder(),
        TargetPlatform.fuchsia: GlassPageTransitionsBuilder(),
        TargetPlatform.linux: GlassPageTransitionsBuilder(),
        TargetPlatform.macOS: GlassPageTransitionsBuilder(),
        TargetPlatform.windows: GlassPageTransitionsBuilder(),
      }),
      drawerTheme: DrawerThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrimColor: p.scrim,
      ),
      textTheme: GoogleFonts.cairoTextTheme(baseText),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle:
            isLight ? p.systemOverlay : SystemUiOverlayStyle.light,
        titleTextStyle: GoogleFonts.cairo(
          color: p.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        iconTheme: IconThemeData(color: p.textPrimary),
      ),
      cardTheme: CardThemeData(
        color: p.fieldFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.glassBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.fieldFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.fieldBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.primaryBlue, width: 1.5),
        ),
        hintStyle: TextStyle(color: p.textMuted),
        labelStyle: TextStyle(color: p.textSecondary),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primaryBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.primaryBlue),
      ),
      dividerTheme: DividerThemeData(
        color: p.divider,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: p.textSecondary),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.cardElevated,
        contentTextStyle: TextStyle(color: p.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
