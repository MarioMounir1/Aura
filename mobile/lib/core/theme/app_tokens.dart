// lib/core/theme/app_tokens.dart
// Aura — Calm redesign: spacing, radius, motion and type tokens.
// Use these instead of raw numbers in new or restyled widgets.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// 4-pt spacing scale.
abstract class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Horizontal screen gutter.
  static const double gutter = 24;
}

/// Corner radii.
abstract class AppRadius {
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 28;
  static const double pill = 999;

  static BorderRadius get card => BorderRadius.circular(lg);
  static BorderRadius get button => BorderRadius.circular(18);
  static BorderRadius get tile => BorderRadius.circular(md);
}

/// Motion durations and curves.
abstract class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 600);
  static const Curve curve = Curves.easeOutCubic;
}

/// Type scale: system font (SF Pro on iOS, sizes from the iOS Dynamic Type
/// defaults) for text and controls; Sora only for the hero number.
/// Colors come from the theme; these set family, size and weight only.
abstract class AppType {
  static TextStyle get hero => GoogleFonts.sora(fontSize: 48, fontWeight: FontWeight.w700, height: 1);
  static TextStyle get display => const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, height: 1.15); // iOS Large Title
  static TextStyle get title => const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.2);
  static TextStyle get section => const TextStyle(fontSize: 22, fontWeight: FontWeight.w700);
  static TextStyle get body => const TextStyle(fontSize: 17, fontWeight: FontWeight.w400, height: 1.35);
  static TextStyle get bodyStrong => const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.35);
  static TextStyle get caption => const TextStyle(fontSize: 15, fontWeight: FontWeight.w400);
  static TextStyle get label => const TextStyle(fontSize: 11, fontWeight: FontWeight.w500);
}
