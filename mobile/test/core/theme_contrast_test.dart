import 'package:aura/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

void main() {
  for (final (name, t) in [
    ('dark', AuraThemeExtension.dark),
    ('light', AuraThemeExtension.light),
  ]) {
    test('$name text colours stay readable (4.5:1)', () {
      final text = {
        'textPrimary': t.textPrimary,
        'textSecondary': t.textSecondary,
        'textMuted': t.textMuted,
        'primary': t.primary,
        'success': t.success,
        'warning': t.warning,
        'error': t.error,
        'protein': t.protein,
        'fats': t.fats,
      };
      for (final MapEntry(:key, :value) in text.entries) {
        for (final bg in [t.background, t.card, t.surface]) {
          expect(contrast(value, bg), greaterThanOrEqualTo(4.5),
              reason: '$key on $bg');
        }
      }
      expect(contrast(t.onPrimary, t.primary), greaterThanOrEqualTo(4.5));
      expect(contrast(t.carbs, t.card), greaterThanOrEqualTo(3));
    });
  }
}
