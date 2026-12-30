import 'package:aura/core/services/app_switches.dart';
import 'package:aura/core/theme/app_theme.dart';
import 'package:aura/core/widgets/ad_banner.dart';
import 'package:aura/features/premium/data/services/purchase_service.dart';
import 'package:aura/features/premium/presentation/custom_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

SubscriptionOption _option(String id, {required bool basePlan}) =>
    SubscriptionOption(id, 'premium:yearly', 'premium', const [], const [],
        basePlan, null, false, null, null, null, null, null);

void _set({bool ads = false, bool trial = false, bool coach = true}) =>
    AppSwitches.instance.value =
        Switches(coach: coach, ads: ads, trial: trial);

void main() {
  tearDown(() => AppSwitches.instance.value = Switches.safe);

  testWidgets('the payment screen follows the trial switch', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: CustomPaywallSheet()),
    ));
    await tester.pump(const Duration(seconds: 1));
    _set(trial: true);
    await tester.pump();
    expect(find.textContaining('free trial'), findsWidgets);

    _set();
    await tester.pump();
    expect(find.textContaining('free trial'), findsNothing);
    expect(find.textContaining('days free'), findsNothing);
    expect(find.textContaining('Get Premium'), findsWidgets);

    // A coach that is switched off is not sold either.
    expect(find.textContaining('AI coach'), findsNWidgets(2));
    _set(coach: false);
    await tester.pump();
    expect(find.textContaining('AI coach'), findsNothing);
  });

  test('without the trial, the plan at full price is bought', () {
    final product = StoreProduct(
        'premium:yearly', '', '', 19.99, r'$19.99', 'USD',
        subscriptionOptions: [
          _option('yearly:trial', basePlan: false),
          _option('yearly', basePlan: true),
        ]);
    expect(PurchaseService.planWithoutTrial(product)?.id, 'yearly');
    expect(
        PurchaseService.planWithoutTrial(
            const StoreProduct('x', '', '', 1, r'$1', 'USD')),
        isNull);
  });

  test('no full-screen ad while ads are off', () {
    AdMobInterstitialHelper.accountCreatedAt = DateTime(2020);
    addTearDown(() => AdMobInterstitialHelper.accountCreatedAt = null);
    _set(ads: true);
    expect(AdMobInterstitialHelper.canShowAdNow, isTrue);
    _set();
    expect(AdMobInterstitialHelper.canShowAdNow, isFalse);
  });
}
