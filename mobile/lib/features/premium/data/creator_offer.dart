// lib/features/premium/data/creator_offer.dart

import 'package:purchases_flutter/purchases_flutter.dart';

/// The discounted first year that a creator's code unlocks. Google Play holds
/// the price: this is the yearly plan's offer tagged [tag] in Play Console.
class CreatorOffer {
  static const tag = 'creator-code';

  final SubscriptionOption option;
  final String firstYearPrice;
  final String fullPrice;
  final int percentOff;

  const CreatorOffer._(
      this.option, this.firstYearPrice, this.fullPrice, this.percentOff);

  /// Null when the store has no such offer for this user, for example because
  /// they subscribed before.
  static CreatorOffer? of(StoreProduct? yearly) {
    for (final option in yearly?.subscriptionOptions ?? const []) {
      final first = option.introPhase?.price;
      final full = option.fullPricePhase?.price;
      if (!option.tags.contains(tag) || first == null || full == null) continue;
      if (first.amountMicros <= 0 || first.amountMicros >= full.amountMicros) {
        continue;
      }
      return CreatorOffer._(
        option,
        first.formatted,
        full.formatted,
        ((1 - first.amountMicros / full.amountMicros) * 100).round(),
      );
    }
    return null;
  }
}
