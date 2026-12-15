// lib/features/calorie_tracker/presentation/widgets/calorie_suggestion_card.dart
// Aura — weekly "your trend suggests a new calorie goal" card for Today.
// Hidden unless the server has a suggestion and none was handled this week.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../profile/presentation/bloc/profile_bloc.dart';
import '../../../profile/presentation/bloc/profile_event.dart';
import '../../data/services/calorie_suggestion_service.dart';

class CalorieSuggestionCard extends StatefulWidget {
  final CalorieSuggestionService? service;
  const CalorieSuggestionCard({super.key, this.service});

  @override
  State<CalorieSuggestionCard> createState() => _CalorieSuggestionCardState();
}

class _CalorieSuggestionCardState extends State<CalorieSuggestionCard> {
  late final CalorieSuggestionService _service =
      widget.service ?? CalorieSuggestionService();
  CalorieSuggestion? _suggestion;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (!await _service.isDue()) return;
      final s = await _service.fetch();
      if (mounted && s != null) setState(() => _suggestion = s);
    } catch (_) {
      // A missing suggestion is never worth an error on the home screen.
    }
  }

  Future<void> _handle({required bool apply}) async {
    final s = _suggestion;
    if (s == null) return;
    await _service.markHandled();
    if (!mounted) return;
    if (apply) {
      context
          .read<ProfileBloc>()
          .add(UpdateProfileEvent(dailyCalorieGoal: s.suggestedGoal));
    }
    setState(() => _suggestion = null);
    if (apply) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Daily goal set to ${s.suggestedGoal} kcal')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _suggestion;
    if (s == null) return const SizedBox.shrink();
    final t = context.auraTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: t.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.trending_up_rounded, color: t.primary, size: 20),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                'Your trend suggests ${s.suggestedGoal} kcal a day',
                style: AppType.bodyStrong.copyWith(color: t.textPrimary),
              ),
            ),
          ]),
          const SizedBox(height: AppSpace.xs),
          Text(
            'From ${s.daysLogged} logged days and your weigh-ins, your body '
            'uses about ${s.estimatedMaintenance} kcal a day. Your goal is '
            '${s.currentGoal} now.',
            style: AppType.caption.copyWith(color: t.textSecondary),
          ),
          const SizedBox(height: AppSpace.md),
          Row(children: [
            FilledButton(
              onPressed: () => _handle(apply: true),
              child: const Text('Apply'),
            ),
            const SizedBox(width: AppSpace.sm),
            TextButton(
              onPressed: () => _handle(apply: false),
              child: const Text('Not now'),
            ),
          ]),
        ],
      ),
    );
  }
}
