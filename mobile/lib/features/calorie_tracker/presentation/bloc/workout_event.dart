import 'package:equatable/equatable.dart';
import '../../data/models/workout_models.dart';

abstract class WorkoutEvent extends Equatable {
  const WorkoutEvent();

  @override
  List<Object?> get props => [];
}

class StartWorkoutSession extends WorkoutEvent {
  final String sessionId;
  final String sessionName;
  final List<SessionExercise>? initialExercises;
  const StartWorkoutSession(this.sessionId, this.sessionName, {this.initialExercises});

  @override
  List<Object> get props => [sessionId, sessionName];
}

class FetchAvailableExercises extends WorkoutEvent {
  const FetchAvailableExercises();
}

class AddExerciseToSessionEvent extends WorkoutEvent {
  final String exerciseId;
  const AddExerciseToSessionEvent(this.exerciseId);

  @override
  List<Object> get props => [exerciseId];
}

class LogSetEvent extends WorkoutEvent {
  final int setIndex;
  final double weightKg;
  final int reps;
  final String workoutExerciseId;

  const LogSetEvent({
    required this.setIndex,
    required this.weightKg,
    required this.reps,
    required this.workoutExerciseId,
  });

  @override
  List<Object> get props => [setIndex, weightKg, reps, workoutExerciseId];
}

/// The workout is over and stored; [message] sums it up for the user.
class FinishWorkoutSession extends WorkoutEvent {
  final String message;
  const FinishWorkoutSession(this.message);

  @override
  List<Object> get props => [message];
}

class SwapWorkoutExercise extends WorkoutEvent {
  final String workoutExerciseId;
  final String newExerciseId;

  const SwapWorkoutExercise({
    required this.workoutExerciseId,
    required this.newExerciseId,
  });

  @override
  List<Object> get props => [workoutExerciseId, newExerciseId];
}

class ResetWorkoutEvent extends WorkoutEvent {
  const ResetWorkoutEvent();
}
