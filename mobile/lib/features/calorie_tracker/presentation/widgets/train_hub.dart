// lib/features/calorie_tracker/presentation/widgets/train_hub.dart
// Aura — Train tab building blocks, following Apple's HIG like the Today
// screen: large title, one primary action, an inset grouped exercise list,
// semantic theme colours and Dynamic Type.

import '../../../../core/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

/// An iOS-style large title under an optional date line, with an optional trailing widget.
class LargeTitleHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final bool showDate;
  const LargeTitleHeader({super.key, required this.title, this.trailing, this.showDate = true});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDate) ...[
              Text(DateFormat('EEEE, d MMMM', locale).format(DateTime.now()),
                  style: AppType.caption.copyWith(color: t.textSecondary, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              ],
              Semantics(header: true, child: Text(title, style: AppType.display.copyWith(color: t.textPrimary))),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Small streak pill: flame icon and day count.
class StreakPill extends StatelessWidget {
  final int days;
  final String label;
  const StreakPill({super.key, required this.days, required this.label});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(AppRadius.pill)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.local_fire_department_rounded, size: 18, color: t.primary),
            const SizedBox(width: 4),
            Text('$days', style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
          ],
        ),
      ),
    );
  }
}

/// The plan summary: routine, today's focus, and this week's progress as
/// day dots. Tapping opens the routine details.
class TrainPlanCard extends StatelessWidget {
  final String routineName;
  final String focus;
  final String detail;
  final bool skipped;
  final List<bool> completedDays;
  final int targetDays;
  final String weekLabel;
  final String changePlanLabel;
  final VoidCallback onTap;
  final VoidCallback onChangePlan;
  final Widget? primaryAction;

  const TrainPlanCard({
    this.primaryAction,
    super.key,
    required this.routineName,
    required this.focus,
    required this.detail,
    required this.skipped,
    required this.completedDays,
    required this.targetDays,
    required this.weekLabel,
    required this.changePlanLabel,
    required this.onTap,
    required this.onChangePlan,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return PressScale(
        scale: 0.98,
        child: Material(
          color: t.card,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(focus,
                      style: AppType.caption
                          .copyWith(color: skipped ? t.warning : t.primary, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(routineName, style: AppType.title.copyWith(color: t.textPrimary, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(detail, style: AppType.caption.copyWith(color: t.textSecondary)),
                  const SizedBox(height: AppSpace.lg),
                  if (primaryAction != null) primaryAction!,
                  const SizedBox(height: AppSpace.sm),
                  Center(child: Text(weekLabel, style: AppType.caption.copyWith(color: t.textSecondary))),
                ],
              ),
            ),
          ),
        ));
  }
}

class ExerciseRowData {
  final String name;
  final String subtitle;
  final String? lastTime;
  final VoidCallback onTap;
  const ExerciseRowData({required this.name, required this.subtitle, this.lastTime, required this.onTap});
}

/// Inset grouped list of today's exercises, with an optional "show all" row.
class ExerciseGroupList extends StatelessWidget {
  final List<ExerciseRowData> rows;
  final String? moreLabel;
  final VoidCallback? onMore;
  const ExerciseGroupList({super.key, required this.rows, this.moreLabel, this.onMore});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final divider = Divider(height: 1, thickness: 0.5, indent: 60, color: t.border);
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) divider,
            PressScale(
                scale: 0.98,
                child: InkWell(
                  onTap: rows[i].onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle),
                            child: Text('${i + 1}',
                                style: AppType.caption.copyWith(color: t.textSecondary, fontWeight: FontWeight.w600)),
                          ),
                          const SizedBox(width: AppSpace.md + 2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(rows[i].name, style: AppType.body.copyWith(color: t.textPrimary)),
                                Text(rows[i].subtitle, style: AppType.caption.copyWith(color: t.textSecondary)),
                              ],
                            ),
                          ),
                          if (rows[i].lastTime != null)
                            Padding(
                              padding: const EdgeInsets.only(left: AppSpace.sm),
                              child: Text(rows[i].lastTime!, style: AppType.caption.copyWith(color: t.textSecondary)),
                            ),
                          Icon(Icons.chevron_right_rounded, color: t.textMuted),
                        ],
                      ),
                    ),
                  ),
                )),
          ],
          if (moreLabel != null && onMore != null) ...[
            divider,
            PressScale(
                scale: 0.98,
                child: InkWell(
                  onTap: onMore,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
                      child: Row(
                        children: [
                          const SizedBox(width: 44),
                          Expanded(
                            child: Text(moreLabel!,
                                style: AppType.body.copyWith(color: t.primary, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
          ],
        ],
      ),
    );
  }
}
