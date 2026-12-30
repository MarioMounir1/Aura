import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Fetches app fixes in the background. A fix is only stored here: it is used
/// the next time the app starts, and nothing in the app ever restarts it, so a
/// workout or a scan is never interrupted. See HOTFIX.md.
class AppUpdates {
  AppUpdates(this._updater, {DateTime Function() now = DateTime.now})
      : _now = now;

  /// Shorebird is only part of builds made with `shorebird release`.
  static final instance = AppUpdates(kReleaseMode ? ShorebirdUpdater() : null);

  /// "test" is for the owner's phone, "live" for everyone. Live is Shorebird's
  /// "stable" track, the one its promote and rollout commands work on.
  static const test = UpdateTrack('test');
  static const live = UpdateTrack.stable;

  static const testKey = 'app_updates_test';
  static const _startingKey = 'app_updates_starting';
  static const _checkEvery = Duration(hours: 1);

  final ShorebirdUpdater? _updater;
  final DateTime Function() _now;
  DateTime? _checkedAt;
  Future<void>? _running;

  /// The first thing the app does, so that taking a fix back reaches phones on
  /// which that fix breaks something later in the start.
  ///
  /// Normally this does not wait. Only when the last start with a fix did not
  /// get as far as [started] does it give the check a few seconds first.
  Future<void> onStart() async {
    final updater = _updater;
    if (updater == null || !updater.isAvailable) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final brokeLastTime = prefs.getBool(_startingKey) ?? false;
      // Read before the check: Shorebird answers one question at a time, and
      // the start must not wait for a download.
      final fix = await updater.readCurrentPatch();
      final checking = check();
      if (fix == null) {
        await prefs.remove(_startingKey);
        return;
      }
      await prefs.setBool(_startingKey, true);
      if (brokeLastTime) {
        await checking.timeout(const Duration(seconds: 5), onTimeout: () {});
      }
    } catch (e) {
      debugPrint('Update check at start failed: $e');
    }
  }

  /// Call once the app has been up for a moment.
  Future<void> started() async {
    if (_updater == null) return;
    await (await SharedPreferences.getInstance()).remove(_startingKey);
  }

  /// Stores a waiting fix, or notes that the current one was taken back.
  /// On any failure the app stays on the version it has.
  Future<void> check({bool force = false}) {
    final updater = _updater;
    if (updater == null || !updater.isAvailable) return Future.value();
    final checkedAt = _checkedAt;
    if (!force &&
        checkedAt != null &&
        _now().difference(checkedAt) < _checkEvery) {
      return Future.value();
    }
    return _running ??= _check(updater).whenComplete(() => _running = null);
  }

  Future<void> _check(ShorebirdUpdater updater) async {
    try {
      final track = await isTester() ? test : live;
      if (await updater.checkForUpdate(track: track) == UpdateStatus.outdated) {
        await updater.update(track: track);
      }
      _checkedAt = _now();
    } catch (e) {
      debugPrint('Update not fetched: $e');
    }
  }

  Future<bool> isTester() async =>
      (await SharedPreferences.getInstance()).getBool(testKey) ?? false;

  /// Moves this phone to the test or the live updates.
  Future<void> setTester(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    on ? await prefs.setBool(testKey, true) : await prefs.remove(testKey);
    // One that is under way still asks for the old track.
    await _running;
    await check(force: true);
  }

  /// The numbers of the fix in use and of one waiting for the next start.
  /// Null stands for the app as it came from the store.
  Future<({int? current, int? next})> patches() async {
    final updater = _updater;
    if (updater == null) return (current: null, next: null);
    return (
      current: (await updater.readCurrentPatch())?.number,
      next: (await updater.readNextPatch())?.number,
    );
  }
}
