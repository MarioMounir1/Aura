// lib/features/calorie_tracker/data/services/meal_shortcuts_service.dart
// Aura — favorites, "log again" and "copy a day". None of these use AI,
// so they never count against the free daily scan limit.

import 'package:dio/dio.dart';

import '../../../../core/network/api_client.dart';

class FavoriteMeal {
  final String id;
  final String mealName;
  final double calories;
  final double protein;
  final double carbs;
  final double fats;

  const FavoriteMeal({
    required this.id,
    required this.mealName,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  factory FavoriteMeal.fromJson(Map<String, dynamic> json) => FavoriteMeal(
        id: json['id'].toString(),
        mealName: json['mealName'] as String? ?? 'Meal',
        calories: (json['calories'] as num?)?.toDouble() ?? 0,
        protein: (json['protein'] as num?)?.toDouble() ?? 0,
        carbs: (json['carbs'] as num?)?.toDouble() ?? 0,
        fats: (json['fats'] as num?)?.toDouble() ?? 0,
      );
}

/// Start (inclusive) and end (exclusive) of the local calendar day [day] is in.
/// Built from calendar fields, so a 23- or 25-hour day on a clock change is
/// still one whole day.
({DateTime from, DateTime to}) localDayBounds(DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  return (from: start, to: DateTime(day.year, day.month, day.day + 1));
}

class MealShortcutsService {
  final Dio _dio;

  MealShortcutsService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  Future<List<FavoriteMeal>> favorites() async {
    final res = await _dio.get<dynamic>('/meals/favorites');
    final list = (res.data['data']['favorites'] as List<dynamic>? ?? []);
    return [
      for (final f in list)
        FavoriteMeal.fromJson(Map<String, dynamic>.from(f as Map))
    ];
  }

  /// [meal] is what the card shows; the server uses it when [mealLogId] is
  /// only local to the phone or the values were edited.
  Future<FavoriteMeal> addFavorite(String mealLogId,
      {Map<String, dynamic>? meal}) async {
    final res = await _dio.post<dynamic>('/meals/favorites',
        data: {'mealLogId': mealLogId, if (meal != null) 'meal': meal});
    return FavoriteMeal.fromJson(
        Map<String, dynamic>.from(res.data['data']['favorite'] as Map));
  }

  Future<void> removeFavorite(String favoriteId) =>
      _dio.delete<dynamic>('/meals/favorites/$favoriteId');

  /// Logs a favorite again, as of now. [mealType] is optional.
  Future<void> logFavorite(String favoriteId, {String? mealType}) =>
      _dio.post<dynamic>(
        '/meals/relog',
        data: {
          'favoriteId': favoriteId,
          if (mealType != null) 'mealType': mealType
        },
      );

  /// Copies every meal logged on the local day of [day] to now. Returns how many.
  Future<int> copyDay(DateTime day) async {
    final b = localDayBounds(day);
    final res = await _dio.post<dynamic>(
      '/meals/copy-day',
      data: {
        'from': b.from.toUtc().toIso8601String(),
        'to': b.to.toUtc().toIso8601String()
      },
    );
    return (res.data['data']['copied'] as num?)?.toInt() ?? 0;
  }
}
