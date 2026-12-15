import 'dart:convert';

import 'package:aura/features/calorie_tracker/data/services/meal_shortcuts_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [body] and remembers the last request.
class _FakeAdapter implements HttpClientAdapter {
  final Map<String, dynamic> body;
  RequestOptions? last;
  _FakeAdapter(this.body);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    last = options;
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

MealShortcutsService _service(_FakeAdapter a) =>
    MealShortcutsService(dio: Dio()..httpClientAdapter = a);

void main() {
  group('localDayBounds', () {
    test('covers exactly one local calendar day', () {
      final b = localDayBounds(DateTime(2026, 12, 14, 18, 30));
      expect(b.from, DateTime(2026, 12, 14));
      expect(b.to, DateTime(2026, 12, 15));
    });

    test('rolls over month ends', () {
      expect(
          localDayBounds(DateTime(2026, 12, 31, 23)).to, DateTime(2027, 1, 1));
    });
  });

  group('MealShortcutsService', () {
    test('reads favorites', () async {
      final a = _FakeAdapter({
        'success': true,
        'data': {
          'favorites': [
            {
              'id': 'f1',
              'mealName': 'Koshary',
              'calories': 500,
              'protein': 15,
              'carbs': 90.5,
              'fats': 8
            },
          ],
        },
      });
      final list = await _service(a).favorites();
      expect(list.single.mealName, 'Koshary');
      expect(list.single.carbs, 90.5);
      expect(a.last!.path, '/meals/favorites');
    });

    test('stars a meal by its log id', () async {
      final a = _FakeAdapter({
        'success': true,
        'data': {
          'favorite': {
            'id': 'f1',
            'mealName': 'Tea',
            'calories': 5,
            'protein': 0,
            'carbs': 1,
            'fats': 0
          }
        },
      });
      final f = await _service(a).addFavorite('m1');
      expect(f.id, 'f1');
      expect(a.last!.data, {'mealLogId': 'm1'});
    });

    test('logs a favorite again, with an optional meal type', () async {
      final a = _FakeAdapter({'success': true});
      await _service(a).logFavorite('f1', mealType: 'dinner');
      expect(a.last!.path, '/meals/relog');
      expect(a.last!.data, {'favoriteId': 'f1', 'mealType': 'dinner'});
      await _service(a).logFavorite('f1');
      expect(a.last!.data, {'favoriteId': 'f1'});
    });

    test('copies a day using its exact local bounds, and returns the count',
        () async {
      final a = _FakeAdapter({
        'success': true,
        'data': {'copied': 3}
      });
      final n = await _service(a).copyDay(DateTime(2026, 12, 14, 9));
      final b = localDayBounds(DateTime(2026, 12, 14));
      expect(n, 3);
      expect(a.last!.path, '/meals/copy-day');
      expect(a.last!.data, {
        'from': b.from.toUtc().toIso8601String(),
        'to': b.to.toUtc().toIso8601String()
      });
    });
  });
}
