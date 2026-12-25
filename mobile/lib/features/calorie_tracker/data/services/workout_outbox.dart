// lib/features/calorie_tracker/data/services/workout_outbox.dart
// Finished and discarded workouts on their way to the server.

import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/local_user_data.dart';

/// Every change is written to the phone first and removed only once the server
/// has it, so a workout done offline is sent later instead of being lost.
/// Sending the same workout twice is safe: the server replaces it by id.
class WorkoutOutbox {
  final Dio _dio;
  final Future<String?> Function() _userId;

  WorkoutOutbox({Dio? dio, Future<String?> Function()? userId})
      : _dio = dio ?? ApiClient().dio,
        _userId = userId ?? ApiClient().getUserId;

  // One send at a time, across every instance.
  static Future<Object?> _queue = Future.value();

  /// Random UUID (version 4) for a workout started on this phone.
  static String newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Keeps a finished workout on the phone until [flush] has sent it.
  Future<void> save(String id, Map<String, dynamic> workout) =>
      _add({'id': id, 'workout': workout});

  /// Same as [save], for removing a workout from the server.
  Future<void> discard(String id) => _add({'id': id});

  /// Sends everything that is waiting. Returns the server's answers by workout
  /// id; one that is missing still has to wait. Never throws.
  Future<Map<String, Map<String, dynamic>>> flush() {
    final sending = _queue.then((_) => _send()).catchError((Object e) {
      debugPrint('Workouts not sent: $e');
      return <String, Map<String, dynamic>>{};
    });
    _queue = sending;
    return sending;
  }

  Future<String?> _key() async {
    final userId = await _userId();
    return userId == null || userId.isEmpty
        ? null
        : '${LocalUserData.unsentWorkoutsPrefix}$userId';
  }

  Future<void> _add(Map<String, dynamic> entry) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _key();
    if (key == null) return;
    // Read and write without a pause in between, so no entry gets lost.
    final entries = (prefs.getStringList(key) ?? [])
        .where((e) => jsonDecode(e)['id'] != entry['id'])
        .toList()
      ..add(jsonEncode(entry));
    await prefs.setStringList(key, entries);
  }

  Future<Map<String, Map<String, dynamic>>> _send() async {
    final answers = <String, Map<String, dynamic>>{};
    final prefs = await SharedPreferences.getInstance();
    final key = await _key();
    if (key == null) return answers;

    for (final raw in prefs.getStringList(key) ?? const <String>[]) {
      if (await _key() != key) break; // someone else signed in meanwhile
      final entry = jsonDecode(raw) as Map<String, dynamic>;
      final id = entry['id'] as String;
      final path = '/workouts/session/$id';
      try {
        final response = entry['workout'] == null
            ? await _dio.delete<dynamic>(path)
            : await _dio.put<dynamic>(path, data: entry['workout']);
        final data = response.data is Map ? response.data['data'] : null;
        answers[id] = data is Map ? Map<String, dynamic>.from(data) : {};
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        debugPrint('Workout $id not sent yet: ${status ?? e.type}');
        if (status == null || status == 401) break; // offline or signed out
        // 400 means the server will never take it; anything else may pass later.
        if (status != 400) continue;
      }
      await prefs.setStringList(
        key,
        (prefs.getStringList(key) ?? []).where((e) => e != raw).toList(),
      );
    }
    return answers;
  }
}
