// lib/features/calorie_tracker/presentation/widgets/active_workout_panel.dart
// The running workout: header, the set in progress, and the rest timer.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import 'home_today.dart' show PrimaryActionButton;

const _tabular = [FontFeature.tabularFigures()];

/// End on the left, elapsed time in the middle, exercise list on the right.
class ActiveWorkoutHeader extends StatelessWidget {
  final String elapsed;
  final bool isArabic;
  final VoidCallback onEnd;
  final VoidCallback onShowExercises;

  const ActiveWorkoutHeader({
    super.key,
    required this.elapsed,
    required this.isArabic,
    required this.onEnd,
    required this.onShowExercises,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: onEnd,
              style: TextButton.styleFrom(
                foregroundColor: t.primary,
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
                alignment: AlignmentDirectional.centerStart,
                textStyle: AppType.body,
              ),
              child: Text(isArabic ? 'إنهاء' : 'End'),
            ),
          ),
        ),
        Semantics(
          label: isArabic ? 'مدة التمرين $elapsed' : 'Workout time $elapsed',
          excludeSemantics: true,
          child: Text(
            elapsed,
            style: AppType.bodyStrong
                .copyWith(color: t.textPrimary, fontFeatures: _tabular),
          ),
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              onPressed: onShowExercises,
              tooltip: isArabic ? 'كل التمارين' : 'All Exercises',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: Icon(Icons.format_list_bulleted_rounded,
                  color: t.primary, size: 24),
            ),
          ),
        ),
      ],
    );
  }
}

/// One set as the panel shows it. [weight] is already in the user's unit.
class ActiveSetData {
  final String weight;
  final int reps;
  final bool isDone;
  const ActiveSetData(
      {required this.weight, required this.reps, required this.isDone});
}

class ActiveExercisePanel extends StatelessWidget {
  final String name;
  final String position;
  final String detail;
  final String? thumbnailUrl;
  final String unit;
  final List<ActiveSetData> sets;
  final String? nextExercise;
  final bool isArabic;
  final VoidCallback onShowGuide;
  final void Function(int set, int steps) onStepWeight;
  final void Function(int set, int delta) onStepReps;
  final void Function(int set) onEditWeight;
  final void Function(int set) onEditReps;
  final void Function(int set) onToggleSet;
  final VoidCallback onAddSet;
  final VoidCallback onRemoveSet;

  /// All sets are done: go to the next exercise, or finish on the last one.
  final VoidCallback onExerciseDone;

  /// Moves on without logging anything.
  final VoidCallback onOpenNext;

  const ActiveExercisePanel({
    super.key,
    required this.name,
    required this.position,
    required this.detail,
    required this.thumbnailUrl,
    required this.unit,
    required this.sets,
    required this.nextExercise,
    required this.isArabic,
    required this.onShowGuide,
    required this.onStepWeight,
    required this.onStepReps,
    required this.onEditWeight,
    required this.onEditReps,
    required this.onToggleSet,
    required this.onAddSet,
    required this.onRemoveSet,
    required this.onExerciseDone,
    required this.onOpenNext,
  });

  String _tr(String en, String ar) => isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final current = sets.indexWhere((s) => !s.isDone);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _exerciseRow(t),
        const SizedBox(height: AppSpace.xl),
        for (var i = 0; i < sets.length; i++)
          i == current ? _currentSet(t, i) : _setLine(t, i),
        if (current < 0) ...[
          const SizedBox(height: AppSpace.lg),
          PrimaryActionButton(
            label: nextExercise == null
                ? _tr('Finish Workout', 'إنهاء التمرين')
                : _tr('Next Exercise', 'التمرين التالي'),
            icon: nextExercise == null
                ? Icons.flag_rounded
                : Icons.arrow_forward_rounded,
            onPressed: onExerciseDone,
          ),
        ],
        const SizedBox(height: AppSpace.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpace.sm,
          children: [
            _textAction(t.primary, Icons.add_rounded,
                _tr('Add Set', 'إضافة مجموعة'), onAddSet),
            if (sets.length > 1)
              _textAction(t.textSecondary, Icons.remove_rounded,
                  _tr('Remove Set', 'حذف مجموعة'), onRemoveSet),
          ],
        ),
        if (nextExercise != null && current >= 0) ...[
          const SizedBox(height: AppSpace.sm),
          Divider(height: 1, thickness: 0.5, color: t.borderMid),
          InkWell(
            onTap: onOpenNext,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Text(_tr('Next', 'التالي'),
                      style: AppType.body.copyWith(color: t.textSecondary)),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(nextExercise!,
                        textAlign: TextAlign.end,
                        style: AppType.body.copyWith(color: t.textPrimary)),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Icon(Icons.chevron_right_rounded,
                      color: t.textMuted, size: 22),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _exerciseRow(AuraThemeExtension t) {
    final fallback =
        Icon(Icons.fitness_center_rounded, color: t.primary, size: 28);
    final url = thumbnailUrl;
    return Row(
      children: [
        ExcludeSemantics(
          child: GestureDetector(
            onTap: onShowGuide,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Container(
                width: 64,
                height: 64,
                color: t.surface,
                child: url != null && url.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => fallback,
                        errorWidget: (_, __, ___) => fallback,
                      )
                    : fallback,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(position,
                  style: AppType.caption.copyWith(color: t.textSecondary)),
              Text(name, style: AppType.title.copyWith(color: t.textPrimary)),
              Text(detail,
                  style: AppType.caption.copyWith(color: t.textSecondary)),
            ],
          ),
        ),
        IconButton(
          onPressed: onShowGuide,
          tooltip: _tr('How to Do It', 'طريقة الأداء'),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(Icons.info_outline_rounded,
              color: t.textSecondary, size: 24),
        ),
      ],
    );
  }

  String _setName(int i) => _tr('Set ${i + 1}', 'المجموعة ${i + 1}');

  /// A finished set (tap to undo) or one still to come.
  Widget _setLine(AuraThemeExtension t, int i) {
    final s = sets[i];
    final color = s.isDone ? t.textPrimary : t.textMuted;
    final line = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg, vertical: AppSpace.sm),
      child: Row(
        children: [
          // The numbers drop to their own line when large text needs the room.
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpace.md,
              children: [
                Text(_setName(i), style: AppType.body.copyWith(color: color)),
                Text('${s.weight} $unit × ${s.reps}',
                    style: AppType.body
                        .copyWith(color: color, fontFeatures: _tabular)),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Icon(
            s.isDone ? Icons.check_circle_rounded : Icons.circle_outlined,
            color: s.isDone ? t.success : t.textMuted,
            size: 24,
          ),
        ],
      ),
    );
    if (!s.isDone) return MergeSemantics(child: line);
    return MergeSemantics(
      child: Semantics(
        button: true,
        checked: true,
        hint: _tr('Marks the set as not done', 'إلغاء إكمال المجموعة'),
        child: InkWell(
          onTap: () => onToggleSet(i),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: line,
        ),
      ),
    );
  }

  Widget _currentSet(AuraThemeExtension t, int i) {
    final s = sets[i];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(color: t.card, borderRadius: AppRadius.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_setName(i),
              style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
          const SizedBox(height: AppSpace.md),
          _StepperRow(
            value: s.weight,
            unit: unit,
            decreaseLabel: _tr('Less Weight', 'وزن أقل'),
            increaseLabel: _tr('More Weight', 'وزن أكثر'),
            editLabel: _tr('Edit weight', 'تعديل الوزن'),
            onDecrease: () => onStepWeight(i, -1),
            onIncrease: () => onStepWeight(i, 1),
            onEdit: () => onEditWeight(i),
          ),
          const SizedBox(height: AppSpace.md),
          _StepperRow(
            value: '${s.reps}',
            unit: _tr('reps', 'تكرار'),
            decreaseLabel: _tr('Fewer Reps', 'تكرارات أقل'),
            increaseLabel: _tr('More Reps', 'تكرارات أكثر'),
            editLabel: _tr('Edit reps', 'تعديل التكرارات'),
            onDecrease: () => onStepReps(i, -1),
            onIncrease: () => onStepReps(i, 1),
            onEdit: () => onEditReps(i),
          ),
          const SizedBox(height: AppSpace.lg),
          PrimaryActionButton(
            label: _tr('Finish Set ${i + 1}', 'إنهاء المجموعة ${i + 1}'),
            icon: Icons.check_rounded,
            onPressed: () => onToggleSet(i),
          ),
        ],
      ),
    );
  }

  Widget _textAction(
          Color color, IconData icon, String label, VoidCallback onTap) =>
      TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size(44, 44),
          textStyle: AppType.caption.copyWith(fontWeight: FontWeight.w600),
        ),
      );
}

class _StepperRow extends StatelessWidget {
  final String value;
  final String unit;
  final String decreaseLabel;
  final String increaseLabel;
  final String editLabel;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  final VoidCallback onEdit;

  const _StepperRow({
    required this.value,
    required this.unit,
    required this.decreaseLabel,
    required this.increaseLabel,
    required this.editLabel,
    required this.onDecrease,
    required this.onIncrease,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Row(
      children: [
        _button(t, Icons.remove_rounded, decreaseLabel, onDecrease),
        Expanded(
          child: Semantics(
            button: true,
            label: '$editLabel, $value $unit',
            excludeSemantics: true,
            onTap: onEdit,
            child: InkWell(
              onTap: onEdit,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: value,
                          style: AppType.display.copyWith(
                              color: t.textPrimary, fontFeatures: _tabular)),
                      TextSpan(
                          text: ' $unit',
                          style: AppType.body.copyWith(color: t.textSecondary)),
                    ]),
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
        _button(t, Icons.add_rounded, increaseLabel, onIncrease),
      ],
    );
  }

  Widget _button(AuraThemeExtension t, IconData icon, String label,
          VoidCallback onTap) =>
      IconButton(
        onPressed: onTap,
        tooltip: label,
        icon: Icon(icon, size: 24),
        style: IconButton.styleFrom(
          foregroundColor: t.textPrimary,
          backgroundColor: t.surfaceVariant,
          fixedSize: const Size(48, 48),
        ),
      );
}

/// Pinned above the tab bar while resting.
class RestTimerBar extends StatelessWidget {
  final String remaining;
  final bool isArabic;
  final VoidCallback onAdd;
  final VoidCallback onSkip;

  const RestTimerBar({
    super.key,
    required this.remaining,
    required this.isArabic,
    required this.onAdd,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    // The bar is one line tall, so its buttons stop growing before they push
    // the time out.
    final buttonScale =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm));
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 10, 10, 10),
      decoration: BoxDecoration(
        color: t.surfaceVariant,
        borderRadius: AppRadius.card,
        border: Border.all(color: t.borderMid),
      ),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  children: [
                    Text(isArabic ? 'راحة' : 'Rest',
                        style: AppType.body.copyWith(color: t.textSecondary)),
                    const SizedBox(width: AppSpace.sm),
                    Text(remaining,
                        style: AppType.display.copyWith(
                            fontSize: 28,
                            color: t.textPrimary,
                            fontFeatures: _tabular)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          TextButton(
            onPressed: onAdd,
            style: TextButton.styleFrom(
              foregroundColor: t.textPrimary,
              minimumSize: const Size(56, 44),
              textStyle: AppType.bodyStrong,
              shape: shape,
            ),
            child: Text(isArabic ? '+30 ث' : '+30s', textScaler: buttonScale),
          ),
          FilledButton(
            onPressed: onSkip,
            style: FilledButton.styleFrom(
              backgroundColor: t.primary,
              foregroundColor: t.onPrimary,
              minimumSize: const Size(64, 44),
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              textStyle: AppType.bodyStrong,
              shape: shape,
            ),
            child: Text(isArabic ? 'تخطي' : 'Skip', textScaler: buttonScale),
          ),
        ],
      ),
    );
  }
}
