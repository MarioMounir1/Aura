// lib/core/theme/app_colors.dart
// Aura — Centralized App-Wide Color Design Tokens & Dark Theme Extension

import 'package:flutter/material.dart';

/// ThemeExtension for Aura's design system tokens to support seamless dark/light mode toggling.
@immutable
class AuraThemeExtension extends ThemeExtension<AuraThemeExtension> {
  final Color background;
  final Color card;
  final Color surface;
  final Color surfaceVariant;
  final Color border;
  final Color borderMid;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;

  /// Text and icons drawn on [primary] and the other bright accents.
  final Color onPrimary;
  final Color accentCyan;
  final Color success;
  final Color warning;
  final Color error;
  final Color protein;
  final Color carbs;
  final Color fats;
  final LinearGradient snapMealGradient;
  final LinearGradient uploadScreenshotGradient;
  final LinearGradient scanBarcodeGradient;

  const AuraThemeExtension({
    required this.background,
    required this.card,
    required this.surface,
    required this.surfaceVariant,
    required this.border,
    required this.borderMid,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.accentCyan,
    required this.success,
    required this.warning,
    required this.error,
    required this.protein,
    required this.carbs,
    required this.fats,
    required this.snapMealGradient,
    required this.uploadScreenshotGradient,
    required this.scanBarcodeGradient,
  });

  static const AuraThemeExtension dark = AuraThemeExtension(
    background: Color(0xFF100E0D),
    card: Color(0xFF1A1715),
    surface: Color(0xFF221E1B),
    surfaceVariant: Color(0xFF2A2522),
    border: Color(0xFF2A2522),
    borderMid: Color(0xFF3A3430),
    textPrimary: Color(0xFFF4EFEA),
    textSecondary: Color(0xFFA89E95),
    textMuted: Color(0xFF958B82),
    primary: Color(0xFFFF8A5B),
    onPrimary: Color(0xFF100E0D),
    accentCyan: Color(0xFF7FB7FF),
    success: Color(0xFF8BD17C),
    warning: Color(0xFFFFC857),
    error: Color(0xFFFF6B6B),
    protein: Color(0xFF7FB7FF),
    carbs: Color(0xFFFFC857),
    fats: Color(0xFFE58FB5),
    snapMealGradient: LinearGradient(
      colors: [Color(0xFFFF8A5B), Color(0xFFFFA47D)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    uploadScreenshotGradient: LinearGradient(
      colors: [Color(0xFF5E93E0), Color(0xFF7FB7FF)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    scanBarcodeGradient: LinearGradient(
      colors: [Color(0xFFE5A93A), Color(0xFFFFC857)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  );

  static const AuraThemeExtension light = AuraThemeExtension(
    background: Color(0xFFF7F3EE),
    card: Color(0xFFFFFFFF),
    surface: Color(0xFFEFE9E2),
    surfaceVariant: Color(0xFFE8E1D9),
    border: Color(0xFFE5DDD4),
    borderMid: Color(0xFFD3C9BE),
    textPrimary: Color(0xFF1B1714),
    textSecondary: Color(0xFF5F574F),
    textMuted: Color(0xFF6B625A),
    primary: Color(0xFFA9461F),
    onPrimary: Color(0xFFFFFFFF),
    accentCyan: Color(0xFF2A65B3),
    success: Color(0xFF2F7030),
    warning: Color(0xFF8A6208),
    error: Color(0xFFB83232),
    protein: Color(0xFF2A65B3),
    carbs: Color(0xFFA87812),
    fats: Color(0xFFA8406A),
    snapMealGradient: LinearGradient(
      colors: [Color(0xFFC2552B), Color(0xFFE0703F)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    uploadScreenshotGradient: LinearGradient(
      colors: [Color(0xFF2F6FC2), Color(0xFF4A86D6)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    scanBarcodeGradient: LinearGradient(
      colors: [Color(0xFFB7861A), Color(0xFFD9A132)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  );

  @override
  AuraThemeExtension copyWith({
    Color? background,
    Color? card,
    Color? surface,
    Color? surfaceVariant,
    Color? border,
    Color? borderMid,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? primary,
    Color? onPrimary,
    Color? accentCyan,
    Color? success,
    Color? warning,
    Color? error,
    Color? protein,
    Color? carbs,
    Color? fats,
    LinearGradient? snapMealGradient,
    LinearGradient? uploadScreenshotGradient,
    LinearGradient? scanBarcodeGradient,
  }) {
    return AuraThemeExtension(
      background: background ?? this.background,
      card: card ?? this.card,
      surface: surface ?? this.surface,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
      border: border ?? this.border,
      borderMid: borderMid ?? this.borderMid,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      accentCyan: accentCyan ?? this.accentCyan,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fats: fats ?? this.fats,
      snapMealGradient: snapMealGradient ?? this.snapMealGradient,
      uploadScreenshotGradient: uploadScreenshotGradient ?? this.uploadScreenshotGradient,
      scanBarcodeGradient: scanBarcodeGradient ?? this.scanBarcodeGradient,
    );
  }

  @override
  AuraThemeExtension lerp(ThemeExtension<AuraThemeExtension>? other, double t) {
    if (other is! AuraThemeExtension) return this;
    return AuraThemeExtension(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderMid: Color.lerp(borderMid, other.borderMid, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      accentCyan: Color.lerp(accentCyan, other.accentCyan, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      protein: Color.lerp(protein, other.protein, t)!,
      carbs: Color.lerp(carbs, other.carbs, t)!,
      fats: Color.lerp(fats, other.fats, t)!,
      snapMealGradient: LinearGradient.lerp(snapMealGradient, other.snapMealGradient, t)!,
      uploadScreenshotGradient: LinearGradient.lerp(uploadScreenshotGradient, other.uploadScreenshotGradient, t)!,
      scanBarcodeGradient: LinearGradient.lerp(scanBarcodeGradient, other.scanBarcodeGradient, t)!,
    );
  }
}

extension AuraThemeBuildContext on BuildContext {
  AuraThemeExtension get auraTheme =>
      Theme.of(this).extension<AuraThemeExtension>() ?? AuraThemeExtension.dark;
}

abstract class AppColors {
  // ── Backgrounds & Surfaces (Dark Mode Specs) ─────────────────
  static const Color background     = Color(0xFF100E0D);
  static const Color card           = Color(0xFF1A1715);
  static const Color surface        = Color(0xFF221E1B);
  static const Color border         = Color(0xFF2A2522);
  static const Color borderMid      = Color(0xFF3A3430);

  // ── Typography ──────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFFF4EFEA);
  static const Color textSecondary = Color(0xFFA89E95);
  static const Color textMuted     = Color(0xFF958B82);

  // ── Primary Brand & Signature Accents ────────────────────────
  static const Color primaryAccent = Color(0xFFFF8A5B); // Aura coral
  static const Color accent        = Color(0xFFFF8A5B);
  static const Color cyan          = Color(0xFF7FB7FF);
  static const Color primary       = Color(0xFFFF8A5B);
  static const Color lime          = Color(0xFFB6E36B);

  // ── Semantic Roles ──────────────────────────────────────────
  static const Color success       = Color(0xFF8BD17C);
  static const Color emerald       = Color(0xFF8BD17C);
  static const Color warning       = Color(0xFFFFC857);
  static const Color amber         = Color(0xFFFFC857);
  static const Color error         = Color(0xFFFF6B6B);
  static const Color danger        = Color(0xFFFF6B6B);

  // ── Macro Nutrients ──────────────────────────────────────────
  static const Color protein       = Color(0xFF7FB7FF);
  static const Color carbs         = Color(0xFFFFC857);
  static const Color fats          = Color(0xFFE58FB5);

  // ── Action Tile Gradients ────────────────────────────────────
  static const LinearGradient snapMealGradient = LinearGradient(
    colors: [Color(0xFFFF8A5B), Color(0xFFFFA47D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient uploadScreenshotGradient = LinearGradient(
    colors: [Color(0xFF5E93E0), Color(0xFF7FB7FF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient scanBarcodeGradient = LinearGradient(
    colors: [Color(0xFFE5A93A), Color(0xFFFFC857)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Aliases for dashboard and workout screens compatibility
  static const Color bg             = background;
  static const Color cardBackground = card;
  static const Color cardSurface    = surface;
  static const Color cardElev       = surface;
  static const Color surfaceVariant = surface;
  static const Color textPri        = textPrimary;
  static const Color textSec        = textSecondary;
  static const Color textMut        = textMuted;
  static const Color accentEmerald  = emerald;
  static const Color accentLime     = lime;
  static const Color accentBlue     = cyan;
  static const Color accentCyan     = cyan;
  static const Color accentRed      = error;
  static const Color accentAmber    = amber;
  static const Color trackBg        = border;
  static const Color track          = border;
  static const Color bgSecondary    = surface;
  static const Color borderSubtle   = border;
  static const Color red            = error;
  static const Color blue           = cyan;
  static const LinearGradient cardGradient = LinearGradient(
    colors: [card, surface],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const Color primaryDark    = Color(0xFFE0703F);
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}


