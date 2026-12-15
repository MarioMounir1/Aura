// lib/features/calorie_tracker/data/services/calorie_suggestion_service.dart
// Aura — asks the server whether the user's weight trend suggests a different
// daily calorie goal. Read-only: applying it is a normal profile update.

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/network/api_client.dart';

class CalorieSuggestion {
  final int currentGoal;
  final int suggestedGoal;
  final int estimatedMaintenance;
  final int daysLogged;

  const CalorieSuggestion({
    required this.currentGoal,
    required this.suggestedGoal,
    required this.estimatedMaintenance,
    required this.daysLogged,
  });

  /// Returns null unless the server says a change is worth suggesting.
  static CalorieSuggestion? fromResponse(Map<String, dynamic> data) {
    if (data['status'] != 'ready') return null;
    return CalorieSuggestion(
      currentGoal: (data['currentGoal'] as num).round(),
      suggestedGoal: (data['suggestedGoal'] as num).round(),
      estimatedMaintenance: (data['estimatedMaintenance'] as num).round(),
      daysLogged: (data['daysLogged'] as num).round(),
    );
  }
}

/// A dismissed or applied suggestion stays hidden this long.
const calorieSuggestionCooldown = Duration(days: 7);
const _lastSeenKey = 'calorie_suggestion_last_seen';

/// True when no suggestion was handled in the last [calorieSuggestionCooldown].
bool calorieSuggestionDue(DateTime? lastSeen, DateTime now) =>
    lastSeen == null || now.difference(lastSeen) >= calorieSuggestionCooldown;

class CalorieSuggestionService {
  final Dio _dio;

  CalorieSuggestionService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  Future<CalorieSuggestion?> fetch() async {
    final res = await _dio.get<dynamic>('/nutrition/calorie-suggestion');
    return CalorieSuggestion.fromResponse(
        Map<String, dynamic>.from(res.data['data'] as Map));
  }

  Future<bool> isDue({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_lastSeenKey);
    return calorieSuggestionDue(
        ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
        now ?? DateTime.now());
  }

  Future<void> markHandled({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
        _lastSeenKey, (now ?? DateTime.now()).millisecondsSinceEpoch);
  }
}
