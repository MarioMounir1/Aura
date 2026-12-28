import 'package:flutter/cupertino.dart';
// lib/core/theme/app_theme.dart
// Aura — Google Material 3 Standard App ThemeData Configuration

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';
import 'app_tokens.dart';

class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme {
    final base = ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.dark,
    );
    return base.copyWith(
      visualDensity: VisualDensity.adaptivePlatformDensity,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.dark(
        surface: AppColors.card,
        primary: AppColors.primaryAccent,
        onPrimary: Color(0xFF100E0D),
        secondary: AppColors.primaryAccent,
        onSecondary: Color(0xFF100E0D),
        error: AppColors.error,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppColors.primaryAccent,
        selectionColor: Color(0x33FF8A5B),
        selectionHandleColor: AppColors.primaryAccent,
      ),
      extensions: const [
        AuraThemeExtension.dark,
      ],
      snackBarTheme: _snackBarTheme(
        background: const Color(0xFF26211E),
        border: const Color(0xFF443C36),
        text: AppColors.textPrimary,
        action: AppColors.primaryAccent,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: AppColors.textPrimary),
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      textTheme: _auraTextTheme(base.textTheme).apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
    );
  }

  static ThemeData get lightTheme {
    final base = ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.light,
    );
    return base.copyWith(
      visualDensity: VisualDensity.adaptivePlatformDensity,
      scaffoldBackgroundColor: const Color(0xFFF7F3EE),
      colorScheme: const ColorScheme.light(
        surface: Color(0xFFFFFFFF),
        primary: Color(0xFFA9461F),
        secondary: Color(0xFFA9461F),
        error: Color(0xFFB83232),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFFA9461F),
        selectionColor: Color(0x33A9461F),
        selectionHandleColor: Color(0xFFA9461F),
      ),
      extensions: const [
        AuraThemeExtension.light,
      ],
      snackBarTheme: _snackBarTheme(
        background: const Color(0xFFFFFFFF),
        border: const Color(0xFFE5DDD3),
        text: const Color(0xFF1B1714),
        action: const Color(0xFFA9461F),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF7F3EE),
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: Color(0xFF1B1714)),
        titleTextStyle: TextStyle(
          color: Color(0xFF1B1714),
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      textTheme: _auraTextTheme(base.textTheme).apply(
        bodyColor: const Color(0xFF1B1714),
        displayColor: const Color(0xFF1B1714),
      ),
    );
  }

  static SnackBarThemeData _snackBarTheme({
    required Color background,
    required Color border,
    required Color text,
    required Color action,
  }) =>
      SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        // Bottom inset clears the floating tab bar.
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        backgroundColor: background,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: border),
        ),
        contentTextStyle:
            TextStyle(color: text, fontSize: 14, fontWeight: FontWeight.w500),
        actionTextColor: action,
      );

  /// Inter for body text, Sora for display, headline and title styles.
  static TextTheme _auraTextTheme(TextTheme base) {
    // System font (SF Pro on iOS) for body and controls; Sora only for display text.
    final inter = base;
    TextStyle? sora(TextStyle? t) => t == null ? null : GoogleFonts.sora(textStyle: t);
    return inter.copyWith(
      displayLarge: sora(inter.displayLarge),
      displayMedium: sora(inter.displayMedium),
      displaySmall: sora(inter.displaySmall),
      headlineLarge: sora(inter.headlineLarge),
      headlineMedium: sora(inter.headlineMedium),
      headlineSmall: sora(inter.headlineSmall),
    );
  }
}
