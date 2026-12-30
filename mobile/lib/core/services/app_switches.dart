import 'package:flutter/foundation.dart';

import '../network/api_client.dart';

/// Which parts of the app the server has turned on.
class Switches {
  final bool coach;
  final bool ads;
  final bool trial;

  const Switches({required this.coach, required this.ads, required this.trial});

  /// Used until the server answers, and whenever it cannot be reached. Shows
  /// no ads and promises no free trial. The coach stays: it needs the server,
  /// which refuses messages itself when the coach is off.
  static const safe = Switches(coach: true, ads: false, trial: false);

  factory Switches.fromJson(Map<String, dynamic> json) {
    bool read(String name, bool fallback) {
      final value = json[name];
      return value is bool ? value : fallback;
    }

    return Switches(
      coach: read('coach', safe.coach),
      ads: read('ads', safe.ads),
      trial: read('trial', safe.trial),
    );
  }
}

/// Asks the server for the [Switches] when the app opens or comes back.
class AppSwitches extends ValueNotifier<Switches> {
  AppSwitches(this._fetch, {DateTime Function() now = DateTime.now})
      : _now = now,
        super(Switches.safe);

  /// Replaced in tests.
  static AppSwitches instance = AppSwitches(() async {
    final response = await ApiClient().dio.get('/app-switches');
    return response.data['data'] as Map<String, dynamic>;
  });

  static const _freshFor = Duration(minutes: 5);

  final Future<Map<String, dynamic>> Function() _fetch;
  final DateTime Function() _now;
  DateTime? _answeredAt;
  Future<void>? _running;

  /// Completes when the request that is under way, if any, is done.
  Future<void> get settled => _running ?? Future.value();

  /// Skipped while the last answer is still fresh, unless [force] is set.
  Future<void> refresh({bool force = false}) {
    final answeredAt = _answeredAt;
    if (!force &&
        answeredAt != null &&
        _now().difference(answeredAt) < _freshFor) {
      return Future.value();
    }
    return _running ??= _load().whenComplete(() => _running = null);
  }

  Future<void> _load() async {
    try {
      value = Switches.fromJson(await _fetch());
      _answeredAt = _now();
    } catch (e) {
      debugPrint('Switches not loaded, using the safe ones: $e');
      _answeredAt = null;
      value = Switches.safe;
    }
  }
}
