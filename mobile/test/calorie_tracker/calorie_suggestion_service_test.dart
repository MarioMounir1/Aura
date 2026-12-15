import 'package:flutter_test/flutter_test.dart';
import 'package:aura/features/calorie_tracker/data/services/calorie_suggestion_service.dart';

void main() {
  group('CalorieSuggestion.fromResponse', () {
    test('parses a ready suggestion', () {
      final s = CalorieSuggestion.fromResponse({
        'status': 'ready',
        'currentGoal': 2200,
        'suggestedGoal': 2350,
        'estimatedMaintenance': 2700,
        'daysLogged': 20,
      });
      expect(s!.suggestedGoal, 2350);
      expect(s.currentGoal, 2200);
      expect(s.estimatedMaintenance, 2700);
    });

    test('shows nothing when on track or short of data', () {
      expect(CalorieSuggestion.fromResponse({'status': 'on_track'}), isNull);
      expect(
          CalorieSuggestion.fromResponse({
            'status': 'insufficient_data',
            'missing': ['weigh_ins']
          }),
          isNull);
    });
  });

  group('calorieSuggestionDue', () {
    final now = DateTime(2026, 12, 15, 10);
    test('is due when never handled', () {
      expect(calorieSuggestionDue(null, now), isTrue);
    });
    test('stays hidden for a week after being handled', () {
      expect(calorieSuggestionDue(now.subtract(const Duration(days: 6)), now),
          isFalse);
    });
    test('returns after a week', () {
      expect(calorieSuggestionDue(now.subtract(const Duration(days: 7)), now),
          isTrue);
    });
  });
}
