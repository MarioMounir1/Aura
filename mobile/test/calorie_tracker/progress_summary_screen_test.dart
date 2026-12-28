import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/domain/repositories/tracker_repository.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/nutrition_progress_bloc.dart';
import 'package:aura/features/calorie_tracker/presentation/progress_summary_screen.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements TrackerRepository {}

void main() {
  Future<void> pump(WidgetTester tester,
      {int days = 7, int average = 3130, int goal = 3500, double scale = 1}) async {
    tester.view.physicalSize = const Size(375, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo();
    when(() => repo.getNutritionHistory(days: any(named: 'days')))
        .thenAnswer((_) async => Right({
              'data': {
                'days': [
                  for (var i = 0; i < days; i++)
                    {
                      'date': DateTime(2026, 12, 7)
                          .add(Duration(days: i))
                          .toIso8601String()
                          .split('T')[0],
                      'calories': i == 1 ? 6000 : average,
                    }
                ],
                'stats': {
                  'averageCalories': average,
                  'averageProtein': 222,
                  'daysGoalMet': 5
                },
                'goals': {'calories': goal, 'protein': 218},
              }
            }));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: app!,
      ),
      home: BlocProvider(
        key: UniqueKey(),
        create: (_) => NutritionProgressBloc(repo),
        child: const ProgressSummaryScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('says how the average compares with the goal', (tester) async {
    await pump(tester);
    expect(find.text('370 under your 3,500 goal'), findsOneWidget);
    expect(find.text('Goal 3,500'), findsOneWidget);
    for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
      expect(find.text(d), findsOneWidget);
    }
    await pump(tester, average: 3600);
    expect(find.text('100 over your 3,500 goal'), findsOneWidget);
  });

  testWidgets('copes with no goal, a month of days and large text',
      (tester) async {
    await pump(tester, goal: 0, average: 0);
    expect(find.textContaining('your'), findsNothing);
    await pump(tester, days: 30, scale: 1.5);
    expect(find.text('Jan 5'), findsOneWidget);
  });
}
