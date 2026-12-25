import 'package:aura/features/calorie_tracker/domain/repositories/tracker_repository.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/dashboard_bloc.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/dashboard_event.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/dashboard_state.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockTracker extends Mock implements TrackerRepository {}

void main() {
  // Editing and deleting send these to /food-logs, everything else to /meals.
  test('a searched food keeps its source and servings', () async {
    final repo = _MockTracker();
    when(() => repo.getTodayWater(date: any(named: 'date')))
        .thenAnswer((_) async => const Right({}));
    when(() => repo.getWeightHistory(days: any(named: 'days')))
        .thenAnswer((_) async => const Right({}));
    when(() => repo.getTodayMealPlan())
        .thenAnswer((_) async => const Right({}));
    when(() => repo.getTodayFoodSummary(date: any(named: 'date')))
        .thenAnswer((_) async => const Right({
              'entries': [
                {
                  'id': 'f1',
                  'type': 'food_db',
                  'servings': 2.5,
                  'loggedAt': '2026-12-25T10:00:00.000Z',
                  'foodItem': {'nameEn': 'Rice'},
                  'nutrition': {'calories': 500},
                },
              ],
            }));

    final bloc = DashboardBloc(repository: repo)..add(const RefreshDashboard());
    final state = await bloc.stream.firstWhere((s) => s is DashboardLoaded);
    final food = (state as DashboardLoaded).todayMealLogs.single;
    expect((food.source, food.servings, food.calories), ('food_db', 2.5, 500));
    await bloc.close();
  });
}
