// lib/core/services/in_app_review_service.dart
// Smart Google Play / App Store In-App Review Manager

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

class InAppReviewService {
  InAppReviewService._();

  static final InAppReviewService instance = InAppReviewService._();

  final InAppReview _inAppReview = InAppReview.instance;

  static const String _kAppOpenCount = 'in_app_review_app_open_count';
  static const String _kPositiveActionCount = 'in_app_review_positive_action_count';
  static const String _kLastPromptMs = 'in_app_review_last_prompt_ms';
  static const String _kPromptCount = 'in_app_review_prompt_count';

  /// Minimum app launches before requesting a review on open.
  static const int _minAppOpens = 3;

  /// Minimum positive actions (meal logged or workout completed) before prompting.
  static const int _minPositiveActions = 2;

  /// Minimum number of days between review prompts.
  static const int _cooldownDays = 30;

  /// Maximum number of times we will ever request a review.
  static const int _maxLifetimePrompts = 3;

  bool _isRequestInFlight = false;

  /// Call once when the user enters the main app shell.
  Future<void> recordAppOpen() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final opens = (prefs.getInt(_kAppOpenCount) ?? 0) + 1;
      await prefs.setInt(_kAppOpenCount, opens);
      await _maybeRequestReview(prefs);
    } catch (e) {
      debugPrint('InAppReviewService.recordAppOpen error: $e');
    }
  }

  /// Call after a positive user moment (e.g., meal logged or workout finished).
  Future<void> recordPositiveAction() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final actions = (prefs.getInt(_kPositiveActionCount) ?? 0) + 1;
      await prefs.setInt(_kPositiveActionCount, actions);
      await _maybeRequestReview(prefs);
    } catch (e) {
      debugPrint('InAppReviewService.recordPositiveAction error: $e');
    }
  }

  Future<void> _maybeRequestReview(SharedPreferences prefs) async {
    if (_isRequestInFlight) return;

    final promptCount = prefs.getInt(_kPromptCount) ?? 0;
    if (promptCount >= _maxLifetimePrompts) return;

    final lastPromptMs = prefs.getInt(_kLastPromptMs) ?? 0;
    if (lastPromptMs > 0) {
      final elapsed = DateTime.now().millisecondsSinceEpoch - lastPromptMs;
      const cooldownMs = _cooldownDays * Duration.millisecondsPerDay;
      if (elapsed < cooldownMs) return;
    }

    final appOpens = prefs.getInt(_kAppOpenCount) ?? 0;
    final positiveActions = prefs.getInt(_kPositiveActionCount) ?? 0;

    final hasEnoughEngagement =
        appOpens >= _minAppOpens || positiveActions >= _minPositiveActions;
    if (!hasEnoughEngagement) return;

    _isRequestInFlight = true;
    try {
      final isAvailable = await _inAppReview.isAvailable();
      if (!isAvailable) return;

      // Persist cooldown metadata before invoking the native dialog so we
      // never repeatedly prompt if the OS throttles or the user dismisses it.
      await prefs.setInt(_kLastPromptMs, DateTime.now().millisecondsSinceEpoch);
      await prefs.setInt(_kPromptCount, promptCount + 1);

      await _inAppReview.requestReview();
    } catch (e) {
      debugPrint('InAppReviewService.requestReview error: $e');
    } finally {
      _isRequestInFlight = false;
    }
  }
}
