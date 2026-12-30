import 'dart:async';

import 'package:aura/core/services/app_updates.dart';
import 'package:aura/core/services/local_user_data.dart';
import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/features/calorie_tracker/presentation/widgets/app_update_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird as its docs describe it: one newest fix per track.
class _Shorebird implements ShorebirdUpdater {
  final fixes = <String, int>{};
  final asked = <String>[];
  int? current;
  int? next;
  Object? failure;
  Completer<void>? slow;

  @override
  bool get isAvailable => true;
  @override
  Future<Patch?> readCurrentPatch() async => _patch(current);
  @override
  Future<Patch?> readNextPatch() async => _patch(next);
  Patch? _patch(int? n) => n == null ? null : Patch(number: n);

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    asked.add(track!.name);
    await slow?.future;
    final fix = fixes[track.name];
    if (fix != null && fix != next) return UpdateStatus.outdated;
    return current == next
        ? UpdateStatus.upToDate
        : UpdateStatus.restartRequired;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    if (failure != null) throw failure!;
    next = fixes[track!.name];
  }
}

void main() {
  late _Shorebird shorebird;
  late DateTime now;
  late AppUpdates updates;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    shorebird = _Shorebird();
    now = DateTime(2026);
    updates = AppUpdates(shorebird, now: () => now);
  });

  test('a fix is fetched at start and only used the next time', () async {
    shorebird.fixes['stable'] = 1;
    await updates.onStart();
    await updates.check();
    expect(await updates.patches(), (current: null, next: 1));
  });

  test('users never ask for test fixes; a test phone does', () async {
    shorebird.fixes['test'] = 2;
    await updates.check();
    expect(shorebird.next, isNull);
    await updates.setTester(true);
    expect(shorebird.next, 2);
    expect(shorebird.asked, ['stable', 'test']);

    // The phone stays a test phone when someone else signs in on it.
    await LocalUserData.wipe();
    expect(await updates.isTester(), isTrue);
    await updates.setTester(false);
    expect(shorebird.asked.last, 'stable');
  });

  test('a failed download keeps the working version and is tried again',
      () async {
    shorebird
      ..fixes['stable'] = 1
      ..failure = const UpdateException(
          message: 'no internet', reason: UpdateFailureReason.downloadFailed);
    await updates.check();
    expect(await updates.patches(), (current: null, next: null));
    shorebird.failure = null;
    await updates.check();
    expect(shorebird.next, 1);
  });

  test('asks at most once an hour', () async {
    await updates.check();
    await updates.check();
    expect(shorebird.asked, hasLength(1));
    now = now.add(const Duration(minutes: 61));
    await updates.check();
    expect(shorebird.asked, hasLength(2));
  });

  test('waits for the check only after a fix broke the last start', () async {
    shorebird
      ..current = 1
      ..next = 1
      ..slow = Completer();
    Future<bool> goesOnAtOnce(AppUpdates u) async {
      var done = false;
      unawaited(u.onStart().then((_) => done = true));
      await pumpEventQueue();
      return done;
    }

    // Starts, but never gets as far as started().
    expect(await goesOnAtOnce(updates), isTrue);
    expect(await goesOnAtOnce(AppUpdates(shorebird)), isFalse);
    shorebird.slow!.complete();
    await pumpEventQueue();

    shorebird.slow = Completer();
    await updates.started();
    expect(await goesOnAtOnce(AppUpdates(shorebird)), isTrue);
    shorebird.slow!.complete();
  });

  test('builds without Shorebird just start', () async {
    final none = AppUpdates(null);
    await none.onStart();
    await none.check();
    await none.started();
    expect(await none.patches(), (current: null, next: null));
  });

  testWidgets('holding the line on Me turns test updates on and off',
      (tester) async {
    shorebird
      ..current = 1
      ..next = 1
      ..fixes['test'] = 2;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: AppUpdateLine(updates: updates)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aura · update 1'), findsOneWidget);

    await tester.longPress(find.byType(AppUpdateLine));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(shorebird.asked, isEmpty);

    await tester.longPress(find.byType(AppUpdateLine));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get them'));
    await tester.pumpAndSettle();
    expect(shorebird.next, 2);
    expect(
        find.text('Aura · update 1 · close and reopen to finish updating'
            ' · test updates'),
        findsOneWidget);
  });
}
