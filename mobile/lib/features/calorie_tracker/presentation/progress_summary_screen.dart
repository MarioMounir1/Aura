// lib/features/calorie_tracker/presentation/progress_summary_screen.dart

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import 'bloc/nutrition_progress_bloc.dart';
import 'widgets/home_today.dart' show SectionTitle;
import 'widgets/train_hub.dart' show LargeTitleHeader;

final _number = NumberFormat.decimalPattern();

class ProgressSummaryScreen extends StatefulWidget {
  const ProgressSummaryScreen({super.key});

  @override
  State<ProgressSummaryScreen> createState() => _ProgressSummaryScreenState();
}

class _ProgressSummaryScreenState extends State<ProgressSummaryScreen> {
  @override
  void initState() {
    super.initState();
    context.read<NutritionProgressBloc>().add(const LoadNutritionHistory(days: 7));
  }

  void _onToggleDays(int days) {
    context.read<NutritionProgressBloc>().add(LoadNutritionHistory(days: days));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final selected = context.select<NutritionProgressBloc, int>(
      (b) => b.state is NutritionProgressLoaded ? (b.state as NutritionProgressLoaded).selectedDays : 7,
    );

    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpace.gutter, AppSpace.lg, AppSpace.gutter, 140),
          children: [
            const LargeTitleHeader(title: 'Progress', showDate: false),
            const SizedBox(height: AppSpace.xl),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: selected,
                backgroundColor: theme.surfaceVariant,
                // Lighter than the track in both themes, so the choice is visible.
                thumbColor: theme.background.computeLuminance() < 0.5 ? const Color(0xFF4A423C) : theme.card,
                padding: const EdgeInsets.all(3),
                children: {
                  7: _segment('7 Days', selected == 7, theme),
                  30: _segment('30 Days', selected == 30, theme),
                },
                onValueChanged: (v) {
                  if (v != null && v != selected) _onToggleDays(v);
                },
              ),
            ),
            const SizedBox(height: AppSpace.xl),
            BlocBuilder<NutritionProgressBloc, NutritionProgressState>(
              builder: (context, state) {
                if (state is NutritionProgressError) {
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xl),
                    child: Text(state.message, textAlign: TextAlign.center, style: TextStyle(color: theme.error)),
                  );
                }
                if (state is! NutritionProgressLoaded) {
                  return const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Center(child: CupertinoActivityIndicator()),
                  );
                }
                final history = state.history;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _average(history, theme),
                    const SizedBox(height: AppSpace.xl),
                    SizedBox(height: 230, child: _buildChart(history, theme)),
                    const SizedBox(height: AppSpace.md),
                    _legend(history, theme),
                    const SizedBox(height: AppSpace.xl),
                    const SectionTitle('Summary'),
                    const SizedBox(height: AppSpace.sm),
                    Container(
                      decoration: BoxDecoration(
                        color: theme.card,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Column(
                        children: [
                          _statRow(theme, 'Average protein', '${history.stats.averageProtein} g'),
                          Divider(
                              height: 0.5,
                              thickness: 0.5,
                              indent: AppSpace.lg,
                              endIndent: AppSpace.lg,
                              color: theme.borderMid),
                          _statRow(theme, 'Days goal met', '${history.stats.daysGoalMet} of ${state.selectedDays}'),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _segment(String text, bool active, AuraThemeExtension theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: AppType.caption.copyWith(
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          color: active ? theme.textPrimary : theme.textSecondary,
        ),
      ),
    );
  }

  Widget _average(history, AuraThemeExtension theme) {
    final average = (history.stats.averageCalories as num).round();
    final goal = (history.goals.calories as num).round();
    final gap = average - goal;
    final comparison = goal <= 0 || average <= 0
        ? null
        : gap == 0
            ? 'Right on your ${_number.format(goal)} goal'
            : '${_number.format(gap.abs())} ${gap < 0 ? 'under' : 'over'} your ${_number.format(goal)} goal';
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daily average', style: AppType.caption.copyWith(color: theme.textSecondary)),
          const SizedBox(height: AppSpace.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: _number.format(average), style: AppType.hero.copyWith(color: theme.textPrimary)),
              TextSpan(text: ' kcal', style: AppType.body.copyWith(color: theme.textSecondary)),
            ])),
          ),
          if (comparison != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(comparison, style: AppType.body.copyWith(color: theme.textPrimary)),
          ],
        ],
      ),
    );
  }

  Widget _legend(history, AuraThemeExtension theme) {
    final style = AppType.caption.copyWith(fontSize: 13, color: theme.textPrimary);
    Widget item(Widget mark, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [mark, const SizedBox(width: 6), Text(text, style: style)],
        );
    return Wrap(
      spacing: AppSpace.lg,
      runSpacing: AppSpace.xs,
      children: [
        item(
          Container(width: 8, height: 8, decoration: BoxDecoration(color: theme.carbs, shape: BoxShape.circle)),
          'Over goal',
        ),
        item(
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              Container(width: 4, height: 2, margin: const EdgeInsets.only(right: 2), color: theme.textPrimary),
          ]),
          'Goal ${_number.format(history.goals.calories)}',
        ),
      ],
    );
  }

  Widget _statRow(AuraThemeExtension theme, String title, String value) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
        child: Row(
          children: [
            Expanded(child: Text(title, style: AppType.body.copyWith(color: theme.textPrimary))),
            const SizedBox(width: AppSpace.md),
            Text(value, style: AppType.bodyStrong.copyWith(color: theme.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(history, AuraThemeExtension theme) {
    if (history.days.isEmpty) {
      return Center(
        child: Text('No meals logged in this period yet.', style: AppType.body.copyWith(color: theme.textSecondary)),
      );
    }

    final int count = history.days.length;
    final goal = (history.goals.calories as num).toDouble();
    var highest = goal;
    for (final day in history.days) {
      highest = math.max(highest, (day.calories as num).toDouble());
    }
    final isWeek = count <= 7;
    final muted = Color.alphaBlend(theme.primary.withValues(alpha: 0.68), theme.background);

    return LayoutBuilder(
      builder: (context, constraints) => BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceBetween,
          maxY: highest > 0 ? highest * 1.08 : 1,
          minY: 0,
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (group) => theme.surfaceVariant,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final day = history.days[groupIndex];
                return BarTooltipItem(
                  '${_number.format(day.calories)} kcal\n',
                  AppType.caption.copyWith(color: theme.textPrimary, fontWeight: FontWeight.w600),
                  children: [
                    TextSpan(
                      text: DateFormat('MMM d').format(DateTime.parse(day.date)),
                      style: AppType.caption.copyWith(color: theme.textSecondary, fontSize: 13),
                    ),
                  ],
                );
              },
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                getTitlesWidget: (value, meta) {
                  final index = value.toInt();
                  if (index < 0 || index >= count) return const SizedBox.shrink();
                  final isLast = index == count - 1;
                  // A month has room for about five labels, counted back from the last day.
                  if (!isWeek && (count - 1 - index) % 7 != 0) return const SizedBox.shrink();
                  final date = DateTime.parse(history.days[index].date);
                  return SideTitleWidget(
                    meta: meta,
                    space: 8,
                    fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 0),
                    child: Text(
                      DateFormat(isWeek ? 'EEE' : 'MMM d').format(date),
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                      style: AppType.caption.copyWith(
                        fontSize: 13,
                        color: isLast ? theme.textPrimary : theme.textSecondary,
                        fontWeight: isLast ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          gridData: const FlGridData(show: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (goal > 0)
                HorizontalLine(y: goal, color: theme.textPrimary, strokeWidth: 1.5, dashArray: [4, 3]),
            ],
          ),
          barGroups: [
            for (var i = 0; i < count; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: (history.days[i].calories as num).toDouble(),
                    color: goal > 0 && history.days[i].calories > goal
                        ? theme.carbs
                        : i == count - 1
                            ? theme.primary
                            : muted,
                    width: constraints.maxWidth / count * 0.72,
                    borderRadius: BorderRadius.circular(isWeek ? 6 : 2),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
