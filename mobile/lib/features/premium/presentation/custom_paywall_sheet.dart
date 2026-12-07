// lib/features/premium/presentation/custom_paywall_sheet.dart

import '../../../core/services/analytics_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../../../core/error/error_handler.dart';
import '../data/services/purchase_service.dart';

class CustomPaywallSheet extends StatefulWidget {
  const CustomPaywallSheet({super.key, this.trigger = 'other'});

  /// What opened the paywall (scan_limit, coach_limit, first_scan, settings…). Analytics only.
  final String trigger;

  @override
  State<CustomPaywallSheet> createState() => _CustomPaywallSheetState();
}

class _CustomPaywallSheetState extends State<CustomPaywallSheet> {
  Offerings? _offerings;
  bool _loadingOfferings = true;
  String? _offeringsError;
  bool _isUpgrading = false;
  bool _isAnnualSelected = true;

  @override
  void initState() {
    super.initState();
    _loadOfferings();
  }

  Future<void> _loadOfferings() async {
    try {
      final offerings = await PurchaseService.instance.fetchOfferings();
      if (mounted) {
        setState(() {
          _offerings = offerings;
          _loadingOfferings = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _offeringsError = e.toString();
          _loadingOfferings = false;
        });
      }
    }
  }

  Future<void> _handleSubscribe(Package? package) async {
    if (package == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Subscription plans are currently unavailable. Please try again shortly.'),
          backgroundColor: AppColors.error,
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    AnalyticsService.instance.paywallCtaClicked(
      plan: package.packageType == PackageType.annual ? 'annual' : 'monthly',
      trigger: widget.trigger,
    );
    setState(() => _isUpgrading = true);
    try {
      final bool success = await PurchaseService.instance.purchasePackage(package);

      if (!success) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Purchase was not completed.'),
              backgroundColor: AppColors.warning,
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }

      final dio = ApiClient().dio;
      final response = await dio.post('/users/subscribe');
      
      final data = response.data;
      final bool isBackendSuccess = response.statusCode == 200 || 
                                    response.statusCode == 201 ||
                                    (data != null && data['success'] == true);

      if (isBackendSuccess) {
        PurchaseService.instance.setMockPremiumStatus(true);
        if (mounted) {
          context.read<ProfileBloc>().add(const UpdatePremiumStatus(true));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Welcome to Aura Premium!'),
              backgroundColor: AppColors.success,
              duration: Duration(seconds: 2),
            ),
          );
          Navigator.pop(context, true);
        }
      } else {
        throw Exception('Backend failed to confirm premium subscription.');
      }
    } catch (e) {
      if (mounted) {
        final cleanMsg = AppErrorHandler.getUserMessage(e, 'Purchase could not be completed. Please try again.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(cleanMsg),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpgrading = false);
      }
    }
  }

  // ── Store-driven pricing & trial helpers ───────────────────

  /// Free-trial length in days for this package, if Google Play / App Store
  /// currently offers one to THIS user (stores only return eligible offers).
  static int? _trialDays(Package? p) {
    final product = p?.storeProduct;
    if (product == null) return null;
    final period = product.defaultOption?.freePhase?.billingPeriod;
    if (period != null) return _periodToDays(period.unit, period.value);
    final intro = product.introductoryPrice;
    if (intro != null && intro.price == 0) {
      return _periodToDays(intro.periodUnit, intro.periodNumberOfUnits);
    }
    return null;
  }

  static int _periodToDays(PeriodUnit unit, int value) {
    switch (unit) {
      case PeriodUnit.day:
        return value;
      case PeriodUnit.week:
        return value * 7;
      case PeriodUnit.month:
        return value * 30;
      case PeriodUnit.year:
        return value * 365;
      default:
        return value;
    }
  }

  static String _trialLabel(int days) => days % 7 == 0 && days >= 7
      ? '${days ~/ 7 == 1 ? '7-day' : '${days ~/ 7}-week'} free trial'
      : '$days-day free trial';

  @override
  Widget build(BuildContext context) {
    final monthly = _offerings?.current?.monthly;
    final annual = _offerings?.current?.annual;
    final mediaQuery = MediaQuery.of(context);

    // Prices always come from the store (localized); fallbacks only show
    // while offerings are loading/unavailable.
    final monthlyPrice = monthly?.storeProduct.priceString ?? '\$5';
    final annualPrice = annual?.storeProduct.priceString ?? '\$20';
    final annualPerMonth = annual?.storeProduct.pricePerMonthString;

    int? savePct;
    if (monthly != null && annual != null && monthly.storeProduct.price > 0) {
      final yearlyAtMonthly = monthly.storeProduct.price * 12;
      savePct = (((yearlyAtMonthly - annual.storeProduct.price) / yearlyAtMonthly) * 100).round();
      if (savePct <= 0) savePct = null;
    }

    final selected = _isAnnualSelected ? (annual ?? monthly) : monthly;
    final trialDays = _trialDays(selected);
    final annualTrial = _trialDays(annual);
    final monthlyTrial = _trialDays(monthly);

    final ctaText = trialDays != null
        ? 'Start ${_trialLabel(trialDays)}'
        : (_isAnnualSelected ? 'Get Premium — $annualPrice/year' : 'Get Premium — $monthlyPrice/month');

    final finePrint = trialDays != null
        ? '$trialDays days free, then ${_isAnnualSelected ? '$annualPrice/year' : '$monthlyPrice/month'}. '
            'Cancel anytime in Google Play before the trial ends and you won\'t be charged.'
        : (_isAnnualSelected
            ? '$annualPrice billed yearly. Renews automatically. Cancel anytime in Google Play.'
            : '$monthlyPrice billed monthly. Renews automatically. Cancel anytime in Google Play.');

    return Container(
      constraints: BoxConstraints(
        maxHeight: mediaQuery.size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFFF6F8F5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x20000000),
            blurRadius: 30,
            spreadRadius: 5,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD3E4D7),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12.0),
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Color(0xFF5A6E5D), size: 24),
                  onPressed: () => Navigator.pop(context, false),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24.0),
                child: Column(
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFEAF5EE),
                        border: Border.all(color: const Color(0xFF235A42), width: 2),
                        boxShadow: const [
                          BoxShadow(color: Color(0x15235A42), blurRadius: 18, spreadRadius: 2),
                        ],
                      ),
                      child: const Center(
                        child: Icon(Icons.workspace_premium_rounded, size: 42, color: Color(0xFF235A42)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _headline(),
                      style: GoogleFonts.outfit(
                        color: const Color(0xFF1C2B1E),
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Go Premium for unlimited AI food scans, an unlimited AI coach and personalized workout plans.',
                      style: GoogleFonts.inter(color: const Color(0xFF5A6E5D), fontSize: 13.5, height: 1.4),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    _buildFeatureItem(
                      icon: Icons.auto_awesome_rounded,
                      iconColor: const Color(0xFF235A42),
                      title: 'Unlimited AI food scans',
                      subtitle: 'Snap any meal and get calories and macros in seconds, as often as you like.',
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureItem(
                      icon: Icons.chat_bubble_outline_rounded,
                      iconColor: const Color(0xFF235A42),
                      title: 'Unlimited AI coach',
                      subtitle: 'Ask anything, swap exercises and adjust your plan any time of day.',
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureItem(
                      icon: Icons.fitness_center_rounded,
                      iconColor: const Color(0xFF235A42),
                      title: 'Personalized workout plans',
                      subtitle: 'Plans built around your goal, schedule and equipment, that adapt as you progress.',
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureItem(
                      icon: Icons.block_rounded,
                      iconColor: const Color(0xFF235A42),
                      title: 'No ads',
                      subtitle: 'A clean, distraction-free experience.',
                    ),
                    const SizedBox(height: 24),
                    _buildPlanOptionTile(
                      isAnnual: true,
                      isSelected: _isAnnualSelected,
                      badgeText: savePct != null ? 'BEST VALUE · SAVE $savePct%' : 'BEST VALUE',
                      title: 'Yearly',
                      subtitle: annualTrial != null
                          ? '${_trialLabel(annualTrial)}, then $annualPrice/year'
                          : (annualPerMonth != null ? 'Just $annualPerMonth/month, billed yearly' : 'Billed yearly'),
                      priceText: annualPrice,
                      periodText: '/year',
                      comparisonText: annualPerMonth != null && annualTrial != null
                          ? 'Only $annualPerMonth/month'
                          : null,
                      onTap: () => setState(() => _isAnnualSelected = true),
                    ),
                    const SizedBox(height: 12),
                    _buildPlanOptionTile(
                      isAnnual: false,
                      isSelected: !_isAnnualSelected,
                      badgeText: null,
                      title: 'Monthly',
                      subtitle: monthlyTrial != null
                          ? '${_trialLabel(monthlyTrial)}, then $monthlyPrice/month'
                          : 'Billed monthly',
                      priceText: monthlyPrice,
                      periodText: '/month',
                      comparisonText: null,
                      onTap: () => setState(() => _isAnnualSelected = false),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: _loadingOfferings
                          ? const Center(child: CircularProgressIndicator(color: Color(0xFF235A42)))
                          : ElevatedButton(
                              onPressed: _isUpgrading ? null : () => _handleSubscribe(selected),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF235A42),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                              child: _isUpgrading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        ctaText,
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                            ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      finePrint,
                      style: GoogleFonts.inter(color: const Color(0xFF7A8B7B), fontSize: 12, height: 1.35),
                      textAlign: TextAlign.center,
                    ),
                    if (_offeringsError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Couldn\'t load prices from Google Play. Check your connection and try again.',
                        style: GoogleFonts.inter(color: AppColors.error, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _headline() {
    switch (widget.trigger) {
      case 'scan_limit':
        return "You've used today's free scans";
      case 'coach_limit':
        return "You've used today's free coach messages";
      case 'first_scan':
        return 'Nice! Keep the momentum going';
      default:
        return 'Unlock Aura Premium';
    }
  }

  Widget _buildFeatureItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2EBE4)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF5EE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF235A42), size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    color: const Color(0xFF1C2B1E),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    color: const Color(0xFF5A6E5D),
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanOptionTile({
    required bool isAnnual,
    required bool isSelected,
    required String? badgeText,
    required String title,
    required String subtitle,
    required String priceText,
    required String periodText,
    required String? comparisonText,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFEAF5EE) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? const Color(0xFF235A42) : const Color(0xFFE2EBE4),
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  const BoxShadow(
                    color: Color(0x12235A42),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (badgeText != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF235A42),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badgeText,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Icon(
                  isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: isSelected ? const Color(0xFF235A42) : const Color(0xFF7A8B7B),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.outfit(
                          color: const Color(0xFF1C2B1E),
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.inter(
                          color: const Color(0xFF5A6E5D),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      priceText,
                      style: GoogleFonts.outfit(
                        color: const Color(0xFF235A42),
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                    Text(
                      periodText,
                      style: GoogleFonts.inter(
                        color: const Color(0xFF5A6E5D),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (comparisonText != null) ...[
              const SizedBox(height: 8),
              Text(
                comparisonText,
                style: GoogleFonts.inter(
                  color: const Color(0xFF235A42),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
