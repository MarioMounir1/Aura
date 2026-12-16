// Pushes Today's numbers to the Android and iOS home screen widgets.
// The native widgets only render these values; all of them live in this map.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// Values the native widgets read. `day` lets them show a fresh day after
/// midnight without the app running; an empty `day` means logged out.
Map<String, Object> homeWidgetPayload({
  required DateTime now,
  required double calories,
  required double calorieGoal,
  required double protein,
  required double proteinGoal,
  required double carbs,
  required double carbsGoal,
  required double fats,
  required double fatsGoal,
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  return {
    'day': '${now.year}-${two(now.month)}-${two(now.day)}',
    'calories': calories.round(),
    'calorie_goal': calorieGoal.round(),
    'protein': protein.round(),
    'protein_goal': proteinGoal.round(),
    'carbs': carbs.round(),
    'carbs_goal': carbsGoal.round(),
    'fats': fats.round(),
    'fats_goal': fatsGoal.round(),
  };
}

class HomeWidgetService {
  static const appGroupId = 'group.com.mario.Aura';

  static Map<String, Object>? _last;
  static Future<void> _queue = Future.value();
  static StreamSubscription<Uri?>? _clicks;
  static bool _checkedLaunch = false;

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static void update(Map<String, Object> payload) {
    if (!_supported || mapEquals(payload, _last)) return;
    _last = payload;
    _enqueue(payload);
  }

  static Future<void> clear() {
    if (!_supported) return Future.value();
    _last = null;
    return _enqueue(const {'day': ''});
  }

  // Writes are serialized so a logout can't be overtaken by an older update.
  static Future<void> _enqueue(Map<String, Object> values) {
    return _queue = _queue.then((_) async {
      try {
        await HomeWidget.setAppGroupId(appGroupId);
        for (final e in values.entries) {
          await HomeWidget.saveWidgetData<Object>(e.key, e.value);
        }
        await HomeWidget.updateWidget(
            qualifiedAndroidName: 'com.mario.aura.AuraSmallWidget', iOSName: 'AuraWidget');
        await HomeWidget.updateWidget(qualifiedAndroidName: 'com.mario.aura.AuraMediumWidget');
      } catch (e) {
        debugPrint('Home widget update failed: $e');
      }
    });
  }

  /// True after the widget's "Log meal" button is tapped, until Today has
  /// loaded and taken the request. Today can be rebuilt several times during
  /// startup, so the request is held here and not in any one screen.
  static final ValueNotifier<bool> logRequested = ValueNotifier<bool>(false);

  static Future<void> listenForLogTaps() async {
    if (!_supported) return;
    void handle(Uri? uri) {
      if (uri?.host == 'log') logRequested.value = true;
    }

    try {
      await HomeWidget.setAppGroupId(appGroupId);
      _clicks ??= HomeWidget.widgetClicked.listen(handle);
      if (!_checkedLaunch) {
        _checkedLaunch = true;
        handle(await HomeWidget.initiallyLaunchedFromHomeWidget());
      }
    } catch (e) {
      debugPrint('Home widget launch handling failed: $e');
    }
  }
}
