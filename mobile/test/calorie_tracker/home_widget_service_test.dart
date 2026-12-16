import 'package:aura/core/services/home_widget_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('payload rounds values and stamps the local day', () {
    final p = homeWidgetPayload(
      now: DateTime(2026, 3, 5, 23, 59),
      calories: 1239.6,
      calorieGoal: 2480,
      protein: 91.5,
      proteinGoal: 160,
      carbs: 180.2,
      carbsGoal: 300,
      fats: 47.9,
      fatsGoal: 80,
    );
    expect(p, {
      'day': '2026-03-05',
      'calories': 1240,
      'calorie_goal': 2480,
      'protein': 92,
      'protein_goal': 160,
      'carbs': 180,
      'carbs_goal': 300,
      'fats': 48,
      'fats_goal': 80,
    });
  });
}
