// lib/features/calorie_tracker/presentation/progress_summary_screen.dart

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import 'bloc/nutrition_progress_bloc.dart';
import 'widgets/home_today.dart' show SectionTitle;
import 'widgets/train_hub.dart' show LargeTitleHeader;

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
            const LargeTitleHeader(title: 'Progress'),
            const SizedBox(height: AppSpace.xl),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: selected,
                backgroundColor: theme.surfaceVariant,
                thumbColor: theme.card,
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
                    Container(
                      padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.sm),
                      decoration: BoxDecoration(
                        color: theme.card,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('DAILY CALORIES', style: AppType.label.copyWith(color: theme.textSecondary)),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            '${history.stats.averageCalories} kcal avg',
                            style: AppType.title.copyWith(color: theme.textPrimary),
                          ),
                          const SizedBox(height: AppSpace.lg),
                          SizedBox(height: 220, child: _buildChart(history, theme)),
                        ],
                      ),
                    ),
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
                          _statRow(theme, Icons.local_fire_department_rounded, theme.primary, 'Avg Calories',
                              '${history.stats.averageCalories} kcal'),
                          _divider(theme),
                          _statRow(theme, Icons.fitness_center_rounded, theme.protein, 'Avg Protein',
                              '${history.stats.averageProtein} g'),
                          _divider(theme),
                          _statRow(theme, Icons.check_circle_rounded, theme.success, 'Days Goal Met',
                              '${history.stats.daysGoalMet} of ${state.selectedDays}'),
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
        style: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          color: active ? theme.textPrimary : theme.textSecondary,
        ),
      ),
    );
  }

  Widget _divider(AuraThemeExtension theme) =>
      Padding(padding: const EdgeInsets.only(left: 64), child: Divider(height: 0.5, thickness: 0.5, color: theme.border));

  Widget _statRow(AuraThemeExtension theme, IconData icon, Color tint, String title, String value) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, size: 18, color: tint),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(child: Text(title, style: AppType.body.copyWith(color: theme.textPrimary))),
            Text(value, style: AppType.bodyStrong.copyWith(color: theme.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(history, AuraThemeExtension theme) {
    if (history.days.isEmpty) {
      return Center(
        child: Text('No data available.', style: TextStyle(color: theme.textSecondary)),
      );
    }
    
    final maxY = (history.goals.calories * 1.5).toDouble();
    
    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY,
        minY: 0,
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (group) => theme.card,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final day = history.days[groupIndex];
              return BarTooltipItem(
                '${day.calories} kcal\n',
                GoogleFonts.inter(
                  color: theme.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
                children: [
                  TextSpan(
                    text: DateFormat('MMM d').format(DateTime.parse(day.date)),
                    style: GoogleFonts.inter(
                      color: theme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          show: true,
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= history.days.length) return const SizedBox.shrink();
                
                // Show fewer labels for 30 days
                if (history.days.length > 7 && index % 5 != 0 && index != history.days.length - 1) {
                  return const SizedBox.shrink();
                }
                
                final day = history.days[index];
                final date = DateTime.parse(day.date);
                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(
                    DateFormat('M/d').format(date),
                    style: GoogleFonts.inter(color: theme.textSecondary, fontSize: 10),
                  ),
                );
              },
              reservedSize: 28,
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                if (value == 0 || value == meta.max) return const SizedBox.shrink();
                return Text(
                  '${value.toInt()}',
                  style: GoogleFonts.inter(color: theme.textSecondary, fontSize: 10),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 500,
          getDrawingHorizontalLine: (value) => FlLine(
            color: theme.borderMid.withValues(alpha: 0.3),
            strokeWidth: 1,
            dashArray: [5, 5],
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: history.goals.calories.toDouble(),
              color: theme.primary,
              strokeWidth: 1.5,
              dashArray: [4, 4],
              label: HorizontalLineLabel(
                show: true,
                alignment: Alignment.topRight,
                padding: const EdgeInsets.only(right: 4, bottom: 4),
                style: GoogleFonts.inter(fontSize: 10, color: theme.primary, fontWeight: FontWeight.bold),
                labelResolver: (line) => 'Goal',
              ),
            ),
          ],
        ),
        barGroups: List.generate(
          history.days.length,
          (i) {
            final day = history.days[i];
            final isOverGoal = day.calories > history.goals.calories;
            return BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: day.calories.toDouble(),
                  color: isOverGoal ? theme.warning : theme.primary,
                  width: history.days.length > 7 ? 8 : 16,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
