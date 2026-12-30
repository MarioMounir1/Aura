// lib/features/calorie_tracker/presentation/workout_plan_wizard.dart
// Aura — The two questions asked the first time someone opens Train.

import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/error/error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/press_scale.dart';
import '../data/models/workout_models.dart';

class WorkoutPlanWizard extends StatefulWidget {
  final Dio dio;
  final bool isArabic;
  final VoidCallback onRoutineConfirmed;

  const WorkoutPlanWizard({
    super.key,
    required this.dio,
    required this.isArabic,
    required this.onRoutineConfirmed,
  });

  @override
  State<WorkoutPlanWizard> createState() => _WorkoutPlanWizardState();
}

class _WorkoutPlanWizardState extends State<WorkoutPlanWizard> {
  int? _days;
  String? _savingEquipment;

  String _t(String en, String ar) => widget.isArabic ? ar : en;

  /// Builds the plan from both answers. Train then shows it.
  Future<void> _save(String equipment) async {
    if (_savingEquipment != null) return;
    setState(() => _savingEquipment = equipment);
    final routine = RoutineCatalogue.forDays(_days!).first;
    try {
      final resp = await widget.dio.post('/workouts/setup', data: {
        'daysPerWeek': _days,
        'splitType': routine.splitType,
        'splitName': routine.name,
        'equipment': equipment,
      });
      final data = resp.data is Map ? resp.data['data'] : null;
      if (data != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
            'cached_workout_routine_payload', jsonEncode(data));
      }
      if (mounted) widget.onRoutineConfirmed();
    } catch (e) {
      if (!mounted) return;
      AppErrorHandler.showErrorSnackBar(context, e,
          fallback: _t('Could not save your plan. Please try again.',
              'تعذر حفظ الخطة. حاول مرة أخرى.'));
    } finally {
      if (mounted) setState(() => _savingEquipment = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final asksEquipment = _days != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (asksEquipment)
              IconButton(
                tooltip: _t('Back', 'رجوع'),
                onPressed: _savingEquipment != null
                    ? null
                    : () => setState(() => _days = null),
                icon: Icon(Icons.arrow_back_rounded, color: t.textPrimary),
              ),
            Text(
              _t('Question ${asksEquipment ? 2 : 1} of 2',
                  'السؤال ${asksEquipment ? 2 : 1} من 2'),
              style: AppType.label.copyWith(color: t.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          asksEquipment
              ? _t('What can you train with?', 'ما المعدات المتاحة لك؟')
              : _t('How many days a week do you want to train?',
                  'كم يوماً في الأسبوع تريد أن تتمرن؟'),
          style: AppType.title.copyWith(color: t.textPrimary),
        ),
        const SizedBox(height: AppSpace.lg),
        if (!asksEquipment)
          for (var days = 1; days <= 6; days++)
            _choice(
              title: widget.isArabic
                  ? '$days'
                  : '$days ${days == 1 ? 'day' : 'days'}',
              onTap: () => setState(() => _days = days),
            )
        else
          for (final (value, icon, title) in [
            ('gym', Icons.fitness_center_rounded, _t('A gym', 'صالة رياضية')),
            (
              'dumbbells',
              Icons.home_rounded,
              _t('Only dumbbells', 'دمبل فقط')
            ),
            (
              'none',
              Icons.accessibility_new_rounded,
              _t('No equipment', 'بدون معدات')
            ),
          ])
            _choice(
              icon: icon,
              title: title,
              isLoading: _savingEquipment == value,
              onTap: _savingEquipment == null ? () => _save(value) : null,
            ),
      ],
    );
  }

  Widget _choice({
    IconData? icon,
    required String title,
    bool isLoading = false,
    required VoidCallback? onTap,
  }) {
    final t = context.auraTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: PressScale(
        scale: 0.98,
        child: Material(
          color: t.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: t.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            onTap: onTap,
            leading: icon == null ? null : Icon(icon, color: t.primary),
            title: Text(title, style: AppType.body.copyWith(color: t.textPrimary)),
            trailing: isLoading
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.5, color: t.primary))
                : Icon(Icons.chevron_right_rounded, color: t.textMuted),
          ),
        ),
      ),
    );
  }
}
