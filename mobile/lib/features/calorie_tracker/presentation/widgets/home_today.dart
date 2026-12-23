import 'package:flutter/services.dart';
import '../../../../core/widgets/press_scale.dart';
// lib/features/calorie_tracker/presentation/widgets/home_today.dart
// Aura — Today screen building blocks, following Apple's HIG:
// system type with Dynamic Type, semantic theme colours, one signature
// element (the macro ring) and one prominent primary action.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

final _fmt = NumberFormat.decimalPattern();

/// True when the person uses one of the larger accessibility text sizes.
bool isAccessibilityTextSize(BuildContext context) => MediaQuery.textScalerOf(context).scale(17) >= 17 * 1.35;

/// Date line and the iOS-style large title, with a camera shortcut.
class TodayHeader extends StatelessWidget {
  final VoidCallback onCameraTap;
  const TodayHeader({super.key, required this.onCameraTap});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(DateFormat('EEEE, d MMMM').format(DateTime.now()).toUpperCase(),
                  style: AppType.label.copyWith(color: t.textSecondary, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Semantics(header: true, child: Text('Today', style: AppType.display.copyWith(color: t.textPrimary))),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Snap a meal',
          onPressed: onCameraTap,
          iconSize: 24,
          style: IconButton.styleFrom(
            backgroundColor: t.surface,
            foregroundColor: t.textPrimary,
            minimumSize: const Size(44, 44),
          ),
          icon: const Icon(Icons.photo_camera_rounded),
        ),
      ],
    );
  }
}

/// The signature element: a calorie ring filled by the three macros in their
/// own colours, with calories left in the middle.
class MacroRing extends StatelessWidget {
  final double calories, calorieTarget, protein, carbs, fats;
  final VoidCallback? onTap;
  const MacroRing({
    super.key,
    required this.calories,
    required this.calorieTarget,
    required this.protein,
    required this.carbs,
    required this.fats,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final over = calorieTarget > 0 && calories > calorieTarget;
    final left = math.max(0, calorieTarget - calories).round();
    // Share of the daily target each macro has used, by its calories.
    final denom = calorieTarget > 0 ? calorieTarget : 1;
    final parts = [protein * 4 / denom, carbs * 4 / denom, fats * 9 / denom];
    final width = MediaQuery.sizeOf(context).width;
    final size = math.min(240.0, width - 2 * AppSpace.gutter);

    return Center(
      child: Semantics(
        button: onTap != null,
        label: over
            ? '${_fmt.format((calories - calorieTarget).round())} calories over your target'
            : '${_fmt.format(left)} of ${_fmt.format(calorieTarget.round())} calories left',
        child: PressScale(
            scale: 0.96,
            child: GestureDetector(
              onTap: onTap,
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppMotion.slow,
                      curve: AppMotion.curve,
                      builder: (context, v, _) => CustomPaint(
                        size: Size.square(size),
                        painter: _MacroRingPainter(
                          parts: parts.map((p) => p * v).toList(),
                          colors: [t.protein, t.carbs, t.fats],
                          track: t.surfaceVariant,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(36),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_fmt.format(over ? (calories - calorieTarget).round() : left),
                                  style: AppType.hero.copyWith(color: over ? t.warning : t.textPrimary)),
                              const SizedBox(height: 4),
                              Text(over ? 'kcal over' : 'kcal left',
                                  style: AppType.caption.copyWith(color: t.textSecondary)),
                              if (calorieTarget > 0) ...[
                                const SizedBox(height: 6),
                                Text('${_fmt.format(calories.round())} of ${_fmt.format(calorieTarget.round())} eaten',
                                    style: AppType.caption.copyWith(color: t.textSecondary, fontSize: 12)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )),
      ),
    );
  }
}

class _MacroRingPainter extends CustomPainter {
  final List<double> parts;
  final List<Color> colors;
  final Color track;
  _MacroRingPainter({required this.parts, required this.colors, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 18.0;
    final r = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(r, 0, math.pi * 2, false, paint..color = track);

    var start = -math.pi / 2;
    var remaining = 1.0;
    for (var i = 0; i < parts.length; i++) {
      final share = parts[i].clamp(0.0, remaining);
      if (share <= 0) continue;
      final sweep = math.pi * 2 * share;
      canvas.drawArc(r, start, sweep, false, paint..color = colors[i]);
      start += sweep;
      remaining -= share;
    }
  }

  @override
  bool shouldRepaint(_MacroRingPainter old) =>
      old.track != track || old.parts.join() != parts.join() || old.colors.join() != colors.join();
}

/// Macro bars with the colour swatch, name and grams. Stacks vertically at
/// accessibility text sizes so nothing truncates.
class MacroBars extends StatelessWidget {
  final double protein, proteinTarget, carbs, carbsTarget, fats, fatsTarget;
  final VoidCallback? onTap;
  const MacroBars({
    super.key,
    required this.protein,
    required this.proteinTarget,
    required this.carbs,
    required this.carbsTarget,
    required this.fats,
    required this.fatsTarget,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final stacked = isAccessibilityTextSize(context);

    // Extra protein is fine, so going over it isn't shown as a warning.
    Widget bar(String label, double v, double target, Color c, {bool warnOver = true}) {
      final over = target > 0 ? v.round() - target.round() : 0;
      final p = target > 0 ? (v / target).clamp(0.0, 1.0) : 0.0;
      return Semantics(
        label: '$label ${v.round()} of ${target.round()} grams${over > 0 ? ', $over over' : ''}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Flexible(
                    child: Text(label,
                        style: AppType.caption.copyWith(color: t.textPrimary, fontWeight: FontWeight.w600))),
              ],
            ),
            const SizedBox(height: 2),
            Text(over > 0 ? '$over g over' : '${v.round()} / ${target.round()} g',
                style: AppType.caption.copyWith(
                  color: over > 0 && warnOver ? t.warning : t.textSecondary,
                  fontWeight: over > 0 ? FontWeight.w600 : null,
                )),
            const SizedBox(height: AppSpace.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: p,
                minHeight: 6,
                backgroundColor: t.surfaceVariant,
                valueColor: AlwaysStoppedAnimation(c),
              ),
            ),
          ],
        ),
      );
    }

    final bars = [
      bar('Protein', protein, proteinTarget, t.protein, warnOver: false),
      bar('Carbs', carbs, carbsTarget, t.carbs),
      bar('Fats', fats, fatsTarget, t.fats),
    ];

    return PressScale(
        scale: 0.96,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: stacked
              ? Column(children: [
                  for (final b in bars) Padding(padding: const EdgeInsets.only(bottom: AppSpace.lg), child: b)
                ])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: bars[0]),
                    const SizedBox(width: AppSpace.lg),
                    Expanded(child: bars[1]),
                    const SizedBox(width: AppSpace.lg),
                    Expanded(child: bars[2]),
                  ],
                ),
        ));
  }
}

/// The screen's one prominent action.
class PrimaryActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  const PrimaryActionButton({super.key, required this.label, required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return PressScale(
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () {
            HapticFeedback.lightImpact();
            onPressed();
          },
          icon: Icon(icon, size: 20),
          label: Text(label),
          style: FilledButton.styleFrom(
            backgroundColor: t.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 14),
            textStyle: AppType.bodyStrong,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
    );
  }
}

/// Small pill showing the active diet plan; opens the plan sheet.
class PlanChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const PlanChip({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return TextButton.icon(
      onPressed: onTap,
      icon: const Icon(Icons.tune_rounded, size: 18),
      label: Text(label.toLowerCase().endsWith('plan') ? label : '$label Plan'),
      style: TextButton.styleFrom(
        foregroundColor: t.textSecondary,
        minimumSize: const Size(44, 44),
        textStyle: AppType.caption.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// One row in the "Up Next" list.
class UpNextCard extends StatelessWidget {
  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const UpNextCard({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return PressScale(
      scale: 0.98,
      child: Material(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
                      Text(subtitle, style: AppType.caption.copyWith(color: t.textSecondary)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: t.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Section heading, e.g. "Up Next".
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Row(
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(text, style: AppType.section.copyWith(color: t.textPrimary))),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
