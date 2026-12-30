import 'package:aura/features/calorie_tracker/data/models/workout_models.dart';
import 'package:aura/features/calorie_tracker/domain/repositories/workout_repository.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/workout_bloc.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/workout_event.dart';
import 'package:aura/features/calorie_tracker/presentation/bloc/workout_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements WorkoutRepository {}

void main() {
  test('a swap shows the real exercise, also one the phone never loaded',
      () async {
    final repo = _Repo();
    when(() => repo.swapExercise('we1', 'new')).thenAnswer((_) async => {
          'exercise': {'id': 'new', 'name': 'Goblet Squat', 'muscleGroup': 'Quads'},
        });
    final bloc = WorkoutBloc(repo);
    final log = WorkoutLog(
      sessionId: 's',
      exerciseName: 'Leg Press',
      muscleGroup: 'Quads',
      sets: List.generate(
          4, (i) => ExerciseSet(id: 'we1', setIndex: i + 1, label: 'Set')),
    );
    bloc.emit(WorkoutSessionActive(
        sessionId: 's', currentLogs: [log], availableExercises: const []));
    bloc.add(const SwapWorkoutExercise(
        workoutExerciseId: 'we1', newExerciseId: 'new'));
    final after = await bloc.stream
        .where((s) => s is WorkoutSessionActive && !s.isSubmitting)
        .first as WorkoutSessionActive;
    expect(after.currentLogs.single.exerciseName, 'Goblet Squat');
    expect(after.currentLogs.single.sets.length, 4);
    await bloc.close();
  });
}
