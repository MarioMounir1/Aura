// lib/features/premium/data/services/purchase_service.dart
// Aura — RevenueCat Integration Service Singleton

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../core/widgets/ad_banner.dart';
import '../../../profile/presentation/bloc/profile_bloc.dart';
import '../../../profile/presentation/bloc/profile_event.dart';
import '../../presentation/custom_paywall_sheet.dart';
import '../creator_offer.dart';
import '../../presentation/premium_upgrade_screen.dart';

class PurchaseService {
  PurchaseService._();
  static final PurchaseService instance = PurchaseService._();

  static const bool isTestMode = false; // Set to false to enforce real RevenueCat purchases and entitlement checks

  // Public API Keys for Mobile App SDK
  static const _googleApiKey = String.fromEnvironment('REVENUECAT_GOOGLE_KEY', defaultValue: 'goog_yltfLffqMriTAuxEGOoODmTexnN');
  // Set via --dart-define=REVENUECAT_APPLE_KEY=appl_... once App Store Connect / RevenueCat iOS key is ready
  static const _appleApiKey  = String.fromEnvironment('REVENUECAT_APPLE_KEY', defaultValue: '');

  final _premiumStreamController = StreamController<bool>.broadcast();
  bool? _currentMockStatus;
  bool _isConfigured = false;

  /// Stream to listen to real-time subscription status changes (isPremium)
  Stream<bool> get premiumStream => _premiumStreamController.stream;

  /// Initialize the SDK with the correct platform key
  Future<void> init({String? appUserId}) async {
    try {
      await Purchases.setLogLevel(LogLevel.debug);
      
      if (!Platform.isAndroid && !Platform.isIOS) {
        return; // Platform not supported by RevenueCat
      }

      final apiKey = Platform.isAndroid ? _googleApiKey : _appleApiKey;
      if (apiKey.isEmpty || (Platform.isIOS && apiKey.startsWith('goog_'))) {
        debugPrint('⚠️ [RevenueCat] Missing iOS Apple API key (REVENUECAT_APPLE_KEY). Skipping Purchases.configure on iOS.');
        return;
      }
      if (apiKey.startsWith('test_') && kReleaseMode) {
        print('⚠️ [RevenueCat] Test key detected in release mode. Skipping Purchases.configure to allow app testing.');
        return;
      }

      final configuration = PurchasesConfiguration(apiKey)..appUserID = appUserId;
      await Purchases.configure(configuration);
      _isConfigured = true;



      // Listen for subscription updates in real-time (both upgrades and trial/subscription expirations)
      Purchases.addCustomerInfoUpdateListener((customerInfo) {
        final isActive = customerInfo.entitlements.all['premium']?.isActive ?? false;
        _handleEntitlementStatus(isActive, notifyBackendIfInactive: !isActive);
      });

      // Emit initial entitlement state (both active and expired)
      await Purchases.invalidateCustomerInfoCache();
      final currentInfo = await Purchases.getCustomerInfo();
      final isInitActive = currentInfo.entitlements.all['premium']?.isActive ?? false;
      _handleEntitlementStatus(isInitActive, notifyBackendIfInactive: !isInitActive);
    } catch (e) {
      print('❌ [RevenueCat] Initialization error: $e');
    }
  }

  /// Log in the user to sync entitlements across devices
  Future<void> logIn(String appUserId) async {
    try {
      if ((!Platform.isAndroid && !Platform.isIOS) || !_isConfigured) return;
      await Purchases.logIn(appUserId);
      await Purchases.invalidateCustomerInfoCache();
      final currentInfo = await Purchases.getCustomerInfo();
      final isActive = currentInfo.entitlements.all['premium']?.isActive ?? false;
      _handleEntitlementStatus(isActive, notifyBackendIfInactive: !isActive);
    } catch (e) {
      print('❌ [RevenueCat] LogIn error: $e');
    }
  }

  /// Log out the user from RevenueCat and clear cached premium state
  Future<void> logOut() async {
    try {
      setMockPremiumStatus(false);
      if ((!Platform.isAndroid && !Platform.isIOS) || !_isConfigured) return;
      await Purchases.logOut();
    } catch (e) {
      print('⚠️ [RevenueCat] LogOut error: $e');
    }
  }

  /// Check current entitlement status synchronously/on-demand
  Future<bool> isPremium() async {
    try {
      if ((!Platform.isAndroid && !Platform.isIOS) || !_isConfigured) return false;
      final customerInfo = await Purchases.getCustomerInfo();
      return customerInfo.entitlements.all['premium']?.isActive ?? false;
    } catch (e) {
      print('❌ [RevenueCat] check error: $e');
      return false;
    }
  }

  /// Fetch all available subscription packages/offerings
  Future<Offerings> fetchOfferings() async {
    try {
      if (!_isConfigured) throw StateError('Purchases are not available right now.');
      await Purchases.invalidateCustomerInfoCache();
      return await Purchases.getOfferings();
    } catch (e) {
      print('❌ [RevenueCat] fetchOfferings error: $e');
      rethrow;
    }
  }

  /// Check and sync customer info dynamically on launch / profile load
  Future<bool> syncCustomerInfoOnLaunch() async {
    if (isTestMode) return false;
    try {
      if ((!Platform.isAndroid && !Platform.isIOS) || !_isConfigured) return false;
      await Purchases.invalidateCustomerInfoCache();
      final customerInfo = await Purchases.getCustomerInfo();
      final isActive = customerInfo.entitlements.all['premium']?.isActive ?? false;
      _handleEntitlementStatus(isActive, notifyBackendIfInactive: !isActive);
      return isActive;
    } catch (e) {
      print('❌ [RevenueCat] syncCustomerInfoOnLaunch error: $e');
      return false;
    }
  }

  /// Purchase a package and return the updated premium entitlement status
  ///
  /// Google Play adds the free trial by itself. [withTrial] false buys the plan
  /// without it, so people get exactly what the payment screen says.
  Future<bool> purchaseSubPackage(Package package, {bool withTrial = true}) {
    final plain = withTrial ? null : planWithoutTrial(package.storeProduct);
    return _purchase(
      () => plain == null
          ? Purchases.purchasePackage(package)
          : Purchases.purchase(PurchaseParams.subscriptionOption(plain)),
      package.storeProduct,
      package.storeProduct.price,
    );
  }

  /// The full-price option of [product]. Null on iPhone, which has no options.
  @visibleForTesting
  static SubscriptionOption? planWithoutTrial(StoreProduct product) {
    for (final option in product.subscriptionOptions ?? const []) {
      if (option.isBasePlan) return option;
    }
    return null;
  }

  /// Purchase the yearly plan at the price a creator's code unlocked.
  Future<bool> purchaseCreatorOffer(Package yearly, CreatorOffer offer) =>
      _purchase(
        () => Purchases.purchase(PurchaseParams.subscriptionOption(offer.option)),
        yearly.storeProduct,
        offer.option.introPhase!.price.amountMicros / 1000000,
      );

  /// Check a creator's code with the server, which remembers who sent this user.
  Future<String> redeemCreatorCode(String code) async {
    final response = await ApiClient()
        .dio
        .post('/creator-codes/redeem', data: {'code': code});
    return response.data['data']['creatorName'] as String;
  }

  Future<bool> _purchase(Future<PurchaseResult> Function() buy,
      StoreProduct product, double price) async {
    try {
      if (!_isConfigured) throw StateError('Purchases are not available right now.');
      final purchaseResult = await buy();
      final entitlement = purchaseResult.customerInfo.entitlements.all['premium'];
      final isNowPremium = entitlement?.isActive ?? false;
      if (isNowPremium) {
        unawaited(AnalyticsService.instance.subscriptionStarted(
          productId: product.identifier,
          isTrial: entitlement?.periodType == PeriodType.trial,
          price: price,
          currency: product.currencyCode,
        ));
      }
      return isNowPremium;
    } on PlatformException catch (e) {
      final errorCode = PurchasesErrorHelper.getErrorCode(e);
      if (errorCode == PurchasesErrorCode.purchaseCancelledError) {
        print('ℹ️ [RevenueCat] User cancelled purchase.');
        return false;
      }
      print('❌ [RevenueCat] purchase error: ${e.message}');
      rethrow;
    } catch (e) {
      print('❌ [RevenueCat] purchase error: $e');
      rethrow;
    }
  }

  /// Purchase a package (alias to match verification requirements)
  Future<bool> purchasePackage(Package package, {bool withTrial = true}) =>
      purchaseSubPackage(package, withTrial: withTrial);

  /// Restore purchases (useful for Apple App Store/Google Play Store reviews)
  Future<bool> restorePurchases() async {
    try {
      if (!_isConfigured) throw StateError('Purchases are not available right now.');
      final customerInfo = await Purchases.restorePurchases();
      final isNowPremium = customerInfo.entitlements.all['premium']?.isActive ?? false;
      _handleEntitlementStatus(isNowPremium, notifyBackendIfInactive: !isNowPremium);
      return isNowPremium;
    } catch (e) {
      print('❌ [RevenueCat] restore error: $e');
      rethrow;
    }
  }

  /// Present the custom Flutter Paywall BottomSheet.
  /// If the purchase is successful, syncs to backend and refreshes profile.
  /// If the user dismisses the paywall without subscribing (stays on Free Tier),
  /// displays a full-screen Google AdMob Interstitial Ad (never on the
  /// account's first day).
  ///
  /// Only call this when the user asked for something Premium: a scan or coach
  /// message with none left, a locked feature, or the upgrade buttons.
  ///
  /// [trigger] says what opened it (scan_limit, coach_limit, settings,
  /// banner, other) and is used for analytics + headline copy.
  Future<bool> presentPaywall(
    BuildContext context, {
    bool showAdOnDismiss = true,
    String trigger = 'other',
  }) async {
    if (context.mounted) {
      AdMobInterstitialHelper.preload();
      unawaited(AnalyticsService.instance.paywallViewed(trigger: trigger));
      final isNowPremium = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => CustomPaywallSheet(trigger: trigger),
      );
      final subscribed = isNowPremium ?? false;
      if (!subscribed && showAdOnDismiss) {
        await AdMobInterstitialHelper.showOnLimitExceeded();
      }
      return subscribed;
    }
    return false;
  }

  /// Handle entitlement updates from RevenueCat and sync expired trials to backend
  void _handleEntitlementStatus(bool isActive, {bool notifyBackendIfInactive = false}) {
    setMockPremiumStatus(isActive);
    if (!isActive && notifyBackendIfInactive) {
      unawaited(_syncExpiredStatusWithBackend());
    }
  }

  /// Ask backend to re-verify RevenueCat entitlement when client detects expiration
  Future<void> _syncExpiredStatusWithBackend() async {
    try {
      final isAuthenticated = await ApiClient().isAuthenticated();
      if (!isAuthenticated) return;
      await ApiClient().dio.post('/users/sync-subscription');
    } catch (e) {
      print('⚠️ [RevenueCat] Backend subscription sync failed: $e');
    }
  }

  /// Update local cached status and notify listeners
  void setMockPremiumStatus(bool isPremium) {
    unawaited(ApiClient().saveIsPremium(isPremium));
    if (_currentMockStatus != isPremium) {
      _currentMockStatus = isPremium;
      _premiumStreamController.add(isPremium);
    }
  }
}
