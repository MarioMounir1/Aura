// lib/core/services/analytics_service.dart
//
// Thin wrapper around Firebase Analytics for Aura's funnel events.
// Safe to call when Firebase isn't initialized (e.g. local builds
// without google-services config): events are silently dropped.

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  Future<void> _log(String name, [Map<String, Object>? params]) async {
    try {
      if (Firebase.apps.isEmpty) return;
      await FirebaseAnalytics.instance.logEvent(name: name, parameters: params);
    } catch (e) {
      debugPrint('Analytics "$name" failed: $e');
    }
  }

  /// source: camera | gallery | voice | text
  Future<void> scanCompleted({required String source, int? calories}) =>
      _log('scan_completed', {
        'source': source,
        if (calories != null) 'calories': calories,
      });

  Future<void> scanLimitHit({required String source}) =>
      _log('scan_limit_hit', {'source': source});

  Future<void> coachMessageSent() => _log('coach_message_sent');

  Future<void> coachLimitHit() => _log('coach_limit_hit');

  /// trigger: scan_limit | coach_limit | first_scan | settings | banner | other
  Future<void> paywallViewed({required String trigger}) =>
      _log('paywall_viewed', {'trigger': trigger});

  /// plan: monthly | annual
  Future<void> paywallCtaClicked({required String plan, required String trigger}) =>
      _log('paywall_cta_clicked', {'plan': plan, 'trigger': trigger});

  Future<void> subscriptionStarted({
    required String productId,
    required bool isTrial,
    double? price,
    String? currency,
  }) =>
      _log('subscription_started', {
        'product_id': productId,
        'is_trial': isTrial ? 1 : 0,
        if (price != null) 'value': price,
        if (currency != null) 'currency': currency,
      });

  Future<void> shareClicked({required String content}) =>
      _log('share_clicked', {'content': content});

  Future<void> workoutSessionCompleted({int? durationMinutes, int? exercises}) =>
      _log('workout_session_completed', {
        if (durationMinutes != null) 'duration_min': durationMinutes,
        if (exercises != null) 'exercises': exercises,
      });
}
