import 'package:aura/features/calorie_tracker/presentation/workout_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A set is its exercise's name, with ! when it is finished.
  Map<int, List<String>> after(List<String> plan, Map<int, List<String>> sets) =>
      setsAfterPlanChange(sets,
          before: ['Squat', 'Pulldown', 'Row'],
          after: plan,
          isDone: (s) => s.endsWith('!'));

  final sets = {
    0: ['squat!', 'squat'],
    1: ['pulldown'],
    2: ['row'],
  };

  test('a swapped-in exercise does not take over the old weight', () {
    expect(after(['Squat', 'Pull-Ups', 'Row'], sets), {
      0: ['squat!', 'squat'],
      2: ['row'],
    });
  });

  test('finished sets stay with their exercise when another is removed', () {
    expect(after(['Pulldown', 'Row'], sets), {
      0: ['pulldown'],
      1: ['row'],
    });
    expect(after(['Squat', 'Row'], sets)[0], ['squat!', 'squat']);
  });

  test('an added exercise leaves the others alone', () {
    expect(after(['Squat', 'Pulldown', 'Row', 'Curl'], sets), sets);
  });

  test('swapping an exercise with finished sets does not lose them', () {
    expect(after(['Leg Press', 'Pulldown', 'Row'], sets)[0], ['squat!', 'squat']);
  });
}
