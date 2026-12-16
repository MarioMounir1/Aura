// lib/features/calorie_tracker/data/services/health_sync_service.dart
// Aura — read-only sync with Apple Health and Health Connect.
// Weight goes into the weight history (the server skips duplicates); steps and
// active calories are only shown on Today and are never sent anywhere.

import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/network/api_client.dart';

enum HealthConnectResult { connected, denied, unavailable }

class HealthToday {
  final int steps;
  final int activeKcal;
  const HealthToday({required this.steps, required this.activeKcal});

  /// "6,420 steps · 310 active kcal", or null when there is nothing to show.
  String? get summaryLine {
    if (steps <= 0 && activeKcal <= 0) return null;
    final parts = <String>[
      if (steps > 0) '${_withCommas(steps)} steps',
      if (activeKcal > 0) '${_withCommas(activeKcal)} active kcal',
    ];
    return parts.join(' · ');
  }
}

String _withCommas(int n) => n.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );

/// Request body for POST /weight/import: one entry per timestamp (the last
/// reading wins), newest 200 only, in UTC. Readings outside 20–400 kg are
/// dropped because the server would reject the whole batch.
List<Map<String, dynamic>> weightImportEntries(
    Iterable<({double kg, DateTime at})> readings) {
  final byTime = <int, double>{};
  for (final r in readings) {
    if (r.kg < 20 || r.kg > 400) continue;
    byTime[r.at.toUtc().millisecondsSinceEpoch] = r.kg;
  }
  final times = byTime.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final t in times.take(200))
      {
        'weightKg': double.parse(byTime[t]!.toStringAsFixed(2)),
        'loggedAt': DateTime.fromMillisecondsSinceEpoch(t, isUtc: true)
            .toIso8601String(),
      }
  ];
}

class HealthSyncService {
  static const _enabledKey = 'health_sync_enabled';
  static const _types = [
    HealthDataType.WEIGHT,
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];
  static final _access = List.filled(_types.length, HealthDataAccess.READ);

  final Health _health;
  final Dio _dio;

  HealthSyncService({Health? health, Dio? dio})
      : _health = health ?? Health(),
        _dio = dio ?? ApiClient().dio;

  Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_enabledKey) ?? false;

  Future<HealthConnectResult> connect() async {
    await _health.configure();
    if (Platform.isAndroid) {
      final status = await _health.getHealthConnectSdkStatus();
      if (status != HealthConnectSdkStatus.sdkAvailable) {
        return HealthConnectResult.unavailable;
      }
    }
    final granted =
        await _health.requestAuthorization(_types, permissions: _access);
    if (!granted) return HealthConnectResult.denied;
    await (await SharedPreferences.getInstance()).setBool(_enabledKey, true);
    return HealthConnectResult.connected;
  }

  Future<void> disconnect() async {
    await (await SharedPreferences.getInstance()).setBool(_enabledKey, false);
    // Only Health Connect lets an app revoke itself; on iOS the person does it
    // in Settings > Health > Data Access.
    if (Platform.isAndroid) {
      try {
        await _health.revokePermissions();
      } catch (_) {}
    }
  }

  /// Imports the last 30 days of weigh-ins. Returns how many were new.
  Future<int> syncWeight({DateTime? now}) async {
    final end = now ?? DateTime.now();
    final points = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.WEIGHT],
      startTime: end.subtract(const Duration(days: 30)),
      endTime: end,
    );
    final entries = weightImportEntries([
      for (final p in points)
        if (p.value is NumericHealthValue)
          (
            kg: (p.value as NumericHealthValue).numericValue.toDouble(),
            at: p.dateFrom
          )
    ]);
    if (entries.isEmpty) return 0;
    final res =
        await _dio.post<dynamic>('/weight/import', data: {'entries': entries});
    return (res.data['imported'] as num?)?.toInt() ?? 0;
  }

  Future<HealthToday> today({DateTime? now}) async {
    final end = now ?? DateTime.now();
    final start = DateTime(end.year, end.month, end.day);
    final steps = await _health.getTotalStepsInInterval(start, end) ?? 0;
    final energy = await _health.getHealthDataFromTypes(
      types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
      startTime: start,
      endTime: end,
    );
    var kcal = 0.0;
    for (final p in energy) {
      if (p.value is NumericHealthValue) {
        kcal += (p.value as NumericHealthValue).numericValue.toDouble();
      }
    }
    return HealthToday(steps: steps, activeKcal: kcal.round());
  }
}
