// lib/features/calorie_tracker/domain/repositories/workout_repository.dart
// Aura — Workout Repository Interface

abstract class WorkoutRepository {
  /// Fetch all available exercises from the database
  Future<List<Map<String, dynamic>>> getAvailableExercises();

  /// Start a new gym workout session under an id made on this phone
  Future<Map<String, dynamic>> startSession(String id, String name, {List<Map<String, dynamic>>? exercises});

  /// Add an exercise to an ongoing session
  Future<Map<String, dynamic>> addExercise(
    String sessionId,
    String exerciseId,
    int order, {
    String? notes,
  });

  /// Log a single set (weight, reps, rpe)
  Future<Map<String, dynamic>> logSet(
    String workoutExerciseId,
    int setNumber, {
    int? reps,
    double? weightKg,
    int? rpe,
  });

  /// Fetch alternative exercises for a given exercise
  Future<List<Map<String, dynamic>>> getAlternatives(String exerciseId);

  /// Swap an exercise in the active session with a new exercise
  Future<Map<String, dynamic>> swapExercise(String workoutExerciseId, String newExerciseId);
}
