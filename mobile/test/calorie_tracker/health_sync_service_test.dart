import 'package:flutter_test/flutter_test.dart';
import 'package:aura/features/calorie_tracker/data/services/health_sync_service.dart';

void main() {
  group('weightImportEntries', () {
    final t = DateTime.utc(2026, 12, 1, 8);

    test('keeps one entry per timestamp and sends UTC ISO times', () {
      final e = weightImportEntries([
        (kg: 80.0, at: t),
        (kg: 80.4, at: t),
        (kg: 79.6, at: t.add(const Duration(days: 1))),
      ]);
      expect(e.length, 2);
      expect(e.first['loggedAt'], '2026-12-02T08:00:00.000Z'); // newest first
      expect(e.last['weightKg'], 80.4); // last reading at a time wins
    });

    test('drops readings the server would reject', () {
      expect(
          weightImportEntries([(kg: 5.0, at: t), (kg: 900.0, at: t)]), isEmpty);
    });

    test('sends at most the newest 200', () {
      final many = [
        for (var i = 0; i < 250; i++) (kg: 80.0, at: t.add(Duration(hours: i)))
      ];
      final e = weightImportEntries(many);
      expect(e.length, 200);
      expect(e.first['loggedAt'],
          t.add(const Duration(hours: 249)).toIso8601String());
    });
  });

  group('HealthToday.summaryLine', () {
    test('formats steps and active calories', () {
      expect(const HealthToday(steps: 6420, activeKcal: 310).summaryLine,
          '6,420 steps · 310 active kcal');
      expect(const HealthToday(steps: 1234567, activeKcal: 0).summaryLine,
          '1,234,567 steps');
    });

    test('is null when there is nothing to show', () {
      expect(const HealthToday(steps: 0, activeKcal: 0).summaryLine, isNull);
    });
  });
}
