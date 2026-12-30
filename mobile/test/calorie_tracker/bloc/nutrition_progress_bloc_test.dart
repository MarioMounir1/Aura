import 'dart:async';

import 'package:aura/core/error/failures.dart';
import 'package:aura/features/calorie_tracker/domain/repositories/tracker_repository.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/nutrition_progress_bloc.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements TrackerRepository {}

Map<String, dynamic> _answer(int average) => {
      'data': {
        'days': [],
        'stats': {'averageCalories': average, 'averageProtein': 0, 'daysGoalMet': 0},
        'goals': {'calories': 2000, 'protein': 100},
      }
    };

void main() {
  late _Repo repo;
  late NutritionProgressBloc bloc;
  num average() =>
      (bloc.state as NutritionProgressLoaded).history.stats.averageCalories;

  setUp(() {
    repo = _Repo();
    bloc = NutritionProgressBloc(repo);
  });
  tearDown(() => bloc.close());

  test('opening Progress again counts a meal logged since', () async {
    var eaten = 0;
    when(() => repo.getNutritionHistory(days: 30))
        .thenAnswer((_) async => Right(_answer(eaten)));
    bloc.add(const LoadNutritionHistory(days: 30));
    await pumpEventQueue();
    expect(average(), 0);

    eaten = 850;
    final states = <NutritionProgressState>[];
    final sub = bloc.stream.listen(states.add);
    bloc.refresh();
    await pumpEventQueue();
    expect(average(), 850);
    // Same range, and no spinner in between.
    expect(states.single, isA<NutritionProgressLoaded>());
    expect((bloc.state as NutritionProgressLoaded).selectedDays, 30);
    await sub.cancel();
  });

  test('a refresh that fails keeps the numbers', () async {
    when(() => repo.getNutritionHistory(days: 7))
        .thenAnswer((_) async => Right(_answer(850)));
    bloc.add(const LoadNutritionHistory());
    await pumpEventQueue();
    when(() => repo.getNutritionHistory(days: 7))
        .thenAnswer((_) async => const Left(ServerFailure(message: 'offline')));
    bloc.refresh();
    await pumpEventQueue();
    expect(average(), 850);
  });

  test('a slow answer does not replace the range picked after it', () async {
    final slow = Completer<Either<Failure, Map<String, dynamic>>>();
    when(() => repo.getNutritionHistory(days: 7))
        .thenAnswer((_) => slow.future);
    when(() => repo.getNutritionHistory(days: 30))
        .thenAnswer((_) async => Right(_answer(30)));
    bloc.add(const LoadNutritionHistory());
    bloc.add(const LoadNutritionHistory(days: 30));
    await pumpEventQueue();
    slow.complete(Right(_answer(7)));
    await pumpEventQueue();
    expect(average(), 30);
  });
}
