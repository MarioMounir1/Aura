// lib/core/services/local_user_data.dart
// Everything the app remembers about a person on this phone.

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/calorie_tracker/data/models/meal_log_model.dart';
import '../utils/constants.dart';

/// Keeps one person's data from showing up in another person's account.
///
/// Data stays after a logout so the same person finds their photos and
/// workout history again; it is wiped when someone else signs in.
class LocalUserData {
  LocalUserData._();

  static const _ownerKey = 'data_owner_id';

  /// Finished workouts still waiting to be sent, stored per user id.
  static const unsentWorkoutsPrefix = 'unsent_workouts_';

  // Settings of the phone, not of the person. Anything not listed here is
  // treated as personal, so a cache added later is wiped by default.
  static const _deviceKeys = {
    'app_language',
    'app_unit_system',
    'app_theme_mode',
    'widget_tip_done',
    'app_updates_test',
    'app_updates_starting',
  };
  static const _devicePrefix = 'in_app_review_';

  /// Whether anyone has used an account on this phone. True after a logout,
  /// and for installs from before the app kept track of the owner.
  static Future<bool> hasSignedInBefore() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_ownerKey) ||
        prefs
            .getKeys()
            .any((k) => k.startsWith('onboarding_completed_'));
  }

  /// Call before anything of [userId] is stored on sign-in.
  static Future<void> claim(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_ownerKey) != userId) {
      await _wipe(prefs, keepUnsentWorkouts: true);
      await prefs.setString(_ownerKey, userId);
    }
  }

  /// Records who the data belongs to for someone who was already signed in
  /// before the app kept track of it. Saved meals may still be a previous
  /// person's, so those copies are dropped; the server sends them again.
  static Future<void> rememberOwner(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_ownerKey)) return;
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('cached_today_') || key.startsWith('cached_coach_')) {
        await prefs.remove(key);
      }
    }
    await prefs.setString(_ownerKey, userId);
  }

  /// Removes everything, for a deleted account.
  static Future<void> wipe() async {
    await _wipe(await SharedPreferences.getInstance(),
        keepUnsentWorkouts: false);
  }

  static Future<void> _wipe(SharedPreferences prefs,
      {required bool keepUnsentWorkouts}) async {
    for (final key in prefs.getKeys().toList()) {
      if (_deviceKeys.contains(key) || key.startsWith(_devicePrefix)) continue;
      if (keepUnsentWorkouts && key.startsWith(unsentWorkoutsPrefix)) continue;
      if (key.startsWith('meal_photo_')) await _deleteFile(prefs.get(key));
      await prefs.remove(key);
    }
    if (Hive.isBoxOpen(AppConstants.mealLogsBox)) {
      await Hive.box<MealLogModel>(AppConstants.mealLogsBox).clear();
    }
  }

  static Future<void> _deleteFile(Object? path) async {
    if (path is! String || !path.startsWith('/')) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('Could not delete a meal photo: $e');
    }
  }
}
