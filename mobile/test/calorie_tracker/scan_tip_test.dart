import 'package:aura/features/calorie_tracker/domain/scan_tip.dart';
import 'package:aura/features/calorie_tracker/presentation/meals_dashboard_screen.dart';
import 'package:aura/features/calorie_tracker/presentation/widgets/home_today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

({String text, bool isWarning})? tip({
  int calories = 500,
  int protein = 30,
  int carbs = 50,
  int fats = 15,
  int eatenCalories = 0,
  int eatenProtein = 0,
  int eatenCarbs = 0,
  int eatenFats = 0,
  int calorieTarget = 2000,
}) =>
    scanTip(
      calories: calories,
      protein: protein,
      carbs: carbs,
      fats: fats,
      eatenCalories: eatenCalories,
      eatenProtein: eatenProtein,
      eatenCarbs: eatenCarbs,
      eatenFats: eatenFats,
      calorieTarget: calorieTarget,
      proteinTarget: 150,
      carbsTarget: 200,
      fatsTarget: 70,
    );

void main() {
  group('scanTip', () {
    test('warns when the meal goes over the calorie goal', () {
      final t = tip(eatenCalories: 1700)!;
      expect(t.isWarning, isTrue);
      expect(t.text, contains('200 kcal over'));
    });

    test('warns about fats and carbs over target', () {
      expect(tip(eatenFats: 60)!.text, contains('5g over your fats'));
      expect(tip(eatenCarbs: 170)!.text, contains('20g over your carbs'));
    });

    test('suggests protein only when the meal is low in it', () {
      expect(tip(protein: 5)!.text, contains('still need 145g'));
      expect(tip()!.text, 'Fits your day. 1500 kcal left, with 120g of protein to go.');
    });

    test('says when the protein goal is done', () {
      expect(tip(eatenProtein: 130)!.text, contains('protein goal for today is done'));
    });

    test('handles diet drinks and a missing target', () {
      expect(tip(calories: 1, protein: 0, carbs: 0, fats: 0)!.isWarning, isFalse);
      expect(tip(calorieTarget: 0), isNull);
    });
  });

  test('meal times are local, whatever the server sends', () {
    final meal = MealEntry.fromJson({'id': '1', 'createdAt': '2026-12-23T11:16:00.000Z'});
    expect(meal.createdAt.isUtc, isFalse);
    expect(meal.createdAt.isAtSameMomentAs(DateTime.utc(2026, 12, 23, 11, 16)), isTrue);
    expect(meal.toJson()['createdAt'], '2026-12-23T11:16:00.000Z');
  });

  testWidgets('Today shows grams over target and eaten / goal', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          MacroRing(calories: 1240, calorieTarget: 2000, protein: 50, carbs: 80, fats: 116),
          MacroBars(protein: 50, proteinTarget: 150, carbs: 80, carbsTarget: 200, fats: 116, fatsTarget: 97),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('19 g over'), findsOneWidget);
    expect(find.text('50 / 150 g'), findsOneWidget);
    expect(find.text('1,240 of 2,000 eaten'), findsOneWidget);
  });
}
