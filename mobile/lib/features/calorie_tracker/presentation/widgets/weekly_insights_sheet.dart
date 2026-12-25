// lib/features/calorie_tracker/presentation/widgets/weekly_insights_sheet.dart
// Aura — Weekly AI Health & Fitness Insights Sheet (Aura Light Theme)

import '../../../../core/widgets/press_scale.dart';
import '../../../../core/theme/app_colors.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/local_day.dart';
import '../../../../core/utils/unit_converter.dart';
import '../../../../core/cubit/unit_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class WeeklyInsightsSheet extends StatefulWidget {
  final Map<String, dynamic>? yesterdayData;
  const WeeklyInsightsSheet({super.key, this.yesterdayData});

  @override
  State<WeeklyInsightsSheet> createState() => _WeeklyInsightsSheetState();
}

class _WeeklyInsightsSheetState extends State<WeeklyInsightsSheet> {
  static const String _cacheKey = 'cached_weekly_insights_data';

  bool _isLoading = true;
  int _consistencyScore = 0;
  String _headline = 'Weekly Progress Overview';
  String _summary = '';
  String _keyWin = '';
  String _nextWeekFocus = '';
  int _totalWorkouts = 0;
  int _avgDailyCalories = 0;
  int _calorieTarget = 2000;
  int _daysLogged = 0;
  double? _weightDelta;
  Map<String, dynamic>? _yesterdayStats;

  @override
  void initState() {
    super.initState();
    if (widget.yesterdayData != null) {
      _yesterdayStats = widget.yesterdayData;
    }
    _loadFromCache();
    _fetchWeeklyInsights();
  }

  void _applyInsightsData(Map<String, dynamic> root) {
    final stats = root['stats'] as Map<String, dynamic>? ?? {};

    int workouts = (stats['totalWorkouts'] as num?)?.toInt() ?? 0;
    int days = (stats['daysLoggedCount'] as num?)?.toInt() ?? 0;
    int avgCals = (stats['avgDailyCalories'] as num?)?.toInt() ?? 0;
    int calGoal = (stats['calorieTarget'] as num?)?.toInt() ?? 2000;
    double? wDelta = (stats['weightDeltaKg'] as num?)?.toDouble();

    // Workouts count as active days
    if (workouts > 0 && days == 0) {
      days = workouts;
    }

    int score = (root['consistencyScore'] as num?)?.toInt() ?? 0;
    if (score == 0 && (workouts > 0 || days > 0)) {
      final workoutFactor = (workouts / 5.0).clamp(0.0, 1.0);
      final logFactor = (days / 7.0).clamp(0.0, 1.0);
      score = ((workoutFactor * 0.5 + logFactor * 0.5) * 100).round().clamp(20, 100);
    }

    String headline = root['headline'] as String? ?? '';
    if (headline.isEmpty || headline.contains('Progress Overview') || (headline.contains('Building') && workouts > 0)) {
      headline = workouts > 0 ? 'Workout Momentum Rolling! 🏋️' : 'Building Weekly Momentum 📈';
    }

    String summary = root['summary'] as String? ?? '';
    if (summary.isEmpty || summary.contains('0 days') || summary.contains('1 workouts')) {
      if (workouts > 0 && avgCals == 0) {
        summary =
            'You crushed $workouts workout session${workouts > 1 ? "s" : ""} this week! Remember to log your meals to track nutrition alongside your training.';
      } else if (workouts > 0) {
        summary =
            'You logged $days active day${days > 1 ? "s" : ""} this week with $workouts workout session${workouts > 1 ? "s" : ""} completed.';
      } else if (days > 0) {
        summary = 'You logged $days active day${days > 1 ? "s" : ""} this week with a $avgCals kcal daily average.';
      } else {
        summary = 'Log your daily meals and workout sessions to track consistency and hit your goals.';
      }
    }

    String keyWin = root['keyWin'] as String? ?? '';
    if (keyWin.isEmpty || keyWin.contains('0 active')) {
      if (workouts > 0) {
        keyWin = '$workouts workout session${workouts > 1 ? "s" : ""} crushed';
      } else if (days > 0) {
        keyWin = '$days active tracking day${days > 1 ? "s" : ""}';
      } else {
        keyWin = 'Dashboard ready to record your progress';
      }
    }

    String nextFocus = root['nextWeekFocus'] as String? ?? '';
    if (nextFocus.isEmpty || (workouts > 0 && avgCals == 0 && nextFocus.contains('Aim for 2'))) {
      if (workouts > 0 && avgCals == 0) {
        nextFocus = 'Log your meals today to fuel your recovery and hit your $calGoal kcal target';
      } else {
        nextFocus = 'Aim for ${(days + 1).clamp(3, 7)} active tracking days next week';
      }
    }

    if (mounted) {
      setState(() {
        _consistencyScore = score;
        _headline = headline;
        _summary = summary;
        _keyWin = keyWin;
        _nextWeekFocus = nextFocus;
        _totalWorkouts = workouts;
        _avgDailyCalories = avgCals;
        _calorieTarget = calGoal;
        _daysLogged = days;
        _weightDelta = wDelta;
        _isLoading = false;
      });
    }

    final yesterday = root['yesterday'] as Map<String, dynamic>?;
    if (yesterday != null) {
      _yesterdayStats = yesterday;
    }
  }

  Future<void> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_cacheKey);
      if (cached != null) {
        final root = jsonDecode(cached) as Map<String, dynamic>;
        // "Yesterday" only holds for the day it was fetched on.
        if (root['forDay'] != todayKey()) root.remove('yesterday');
        _applyInsightsData(root);
      }
      final cachedY = prefs.getString('cached_yesterday_stats');
      if (cachedY != null && _yesterdayStats == null) {
        try {
          final parsed = jsonDecode(cachedY) as Map<String, dynamic>;
          if (parsed['forDay'] == todayKey()) _yesterdayStats = parsed;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _fetchWeeklyInsights() async {
    try {
      final response = await ApiClient().dio.get(
            '/coach/weekly-insights',
            options: Options(receiveTimeout: const Duration(seconds: 15)),
          );

      if (response.statusCode == 200 && response.data['success'] == true) {
        final data = response.data['data'] as Map<String, dynamic>;
        _applyInsightsData(data);
        if (data['yesterday'] is Map<String, dynamic>) {
          _yesterdayStats = data['yesterday'] as Map<String, dynamic>;
        }

        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
              _cacheKey, jsonEncode({...data, 'forDay': todayKey()}));
        } catch (_) {}
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          // If no cache was present, provide a friendly default so it doesn't spin forever
          if (_summary.isEmpty) {
            _headline = 'Start Your Weekly Journey 🚀';
            _summary = 'Log your daily meals and workout sessions to track consistency and hit your goals.';
            _keyWin = 'Dashboard ready to record your progress';
            _nextWeekFocus = 'Log your first meal and workout today';
          }
          _isLoading = false;
        });
      }
    }
  }

  String _weightDeltaText() {
    final units = context.read<UnitCubit>().state;
    return '${_weightDelta! > 0 ? "+" : ""}${UnitConverter.formatWeight(_weightDelta, units)}';
  }

  String _generateShareText() {
    final weightStr = _weightDelta != null
        ? '\n• Weight Change: ${_weightDeltaText()}'
        : '';
    final winStr = _keyWin.isNotEmpty ? '\n🏆 Key Win: $_keyWin' : '';
    return '''✨ My Weekly Progress on Aura ✨
🎯 $_headline

📊 This Week's Highlights:
• Consistency: $_consistencyScore%
• Workouts: $_totalWorkouts sessions
• Avg Calories: $_avgDailyCalories kcal (Goal: $_calorieTarget kcal)
• Days Logged: $_daysLogged / 7 days$weightStr$winStr

Transform your nutrition & fitness with Aura:
https://aura-fit.com''';
  }

  Future<void> _shareToWhatsApp() async {
    final text = _generateShareText();
    final url = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
    try {
      final launched = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(url, mode: LaunchMode.platformDefault);
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('WhatsApp not detected. Summary copied to clipboard!'),
            backgroundColor: context.auraTheme.primary,
          ),
        );
      }
    }
  }

  Future<void> _shareToInstagram() async {
    final text = _generateShareText();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progress summary copied! Opening Instagram...'),
          backgroundColor: Color(0xFFE1306C),
          duration: Duration(seconds: 2),
        ),
      );
    }
    final instaAppUrl = Uri.parse('instagram://app');
    final instaWebUrl = Uri.parse('https://instagram.com');
    try {
      final launched = await launchUrl(instaAppUrl, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(instaWebUrl, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      await launchUrl(instaWebUrl, mode: LaunchMode.platformDefault);
    }
  }

  // ignore: unused_element
  void _shareViaSystem() {}

  Future<void> _copyToClipboard() async {
    final text = _generateShareText();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text('Progress summary & link copied to clipboard!'),
            ],
          ),
          backgroundColor: context.auraTheme.primary,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _saveScreenshot(GlobalKey boundaryKey) async {
    try {
      final boundary = boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();

      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/aura_progress_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.download_done_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('Card screenshot saved (${file.path.split('/').last})!')),
              ],
            ),
            backgroundColor: context.auraTheme.primary,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save screenshot image.')),
        );
      }
    }
  }

  void _showShareProgressDialog() {
    final boundaryKey = GlobalKey();

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border, width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1E312B27),
                blurRadius: 30,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header with close button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Share Weekly Card',
                      style: GoogleFonts.sora(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.auraTheme.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: context.auraTheme.textSecondary, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Card Preview (captured for screenshot)
                RepaintBoundary(
                  key: boundaryKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppColors.border, width: 1.2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0C312B27),
                          blurRadius: 16,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Aura Brand Logo & Title
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x12312B27),
                                    blurRadius: 6,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.asset(
                                'assets/images/aura_logo.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Text(
                              'AURA',
                              style: GoogleFonts.sora(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.5,
                                color: context.auraTheme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        Text(
                          'WEEKLY HIGHLIGHTS',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                            color: context.auraTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _headline,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.sora(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 4 Stats Grid
                        Row(
                          children: [
                            Expanded(
                              child: _buildShareStatBox(
                                label: 'Consistency',
                                value: '$_consistencyScore%',
                                icon: Icons.check_circle_outline_rounded,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildShareStatBox(
                                label: 'Workouts',
                                value: '$_totalWorkouts sessions',
                                icon: Icons.fitness_center_rounded,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _buildShareStatBox(
                                label: 'Avg Calories',
                                value: '$_avgDailyCalories kcal',
                                icon: Icons.local_fire_department_rounded,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildShareStatBox(
                                label: 'Days Logged',
                                value: '$_daysLogged / 7 days',
                                icon: Icons.calendar_today_rounded,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Share To Label
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'SHARE TO',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: context.auraTheme.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Social Sharing Buttons Row: WhatsApp & Instagram
                Row(
                  children: [
                    // WhatsApp
                    Expanded(
                      child: InkWell(
                        onTap: _shareToWhatsApp,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF25D366),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x2825D366),
                                blurRadius: 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const CustomPaint(
                                size: Size(20, 20),
                                painter: _WhatsAppLogoPainter(color: Colors.white),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'WhatsApp',
                                style: GoogleFonts.sora(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Instagram
                    Expanded(
                      child: InkWell(
                        onTap: _shareToInstagram,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF833AB4), Color(0xFFFD1D1D), Color(0xFFFCAF45)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x28E1306C),
                                blurRadius: 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const CustomPaint(
                                size: Size(20, 20),
                                painter: _InstagramLogoPainter(color: Colors.white),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Instagram',
                                style: GoogleFonts.sora(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Secondary Action Row: Copy Link & Save Image
                Row(
                  children: [
                    Expanded(
                      child: PressScale(
                          scale: 0.97,
                          child: OutlinedButton.icon(
                            onPressed: _copyToClipboard,
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppColors.borderMid, width: 1.1),
                              backgroundColor: context.auraTheme.card,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: Icon(Icons.copy_rounded, color: context.auraTheme.primary, size: 15),
                            label: Text(
                              'Copy Summary',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: context.auraTheme.primary,
                              ),
                            ),
                          )),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PressScale(
                          scale: 0.97,
                          child: OutlinedButton.icon(
                            onPressed: () => _saveScreenshot(boundaryKey),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppColors.borderMid, width: 1.1),
                              backgroundColor: context.auraTheme.card,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: Icon(Icons.download_rounded, color: context.auraTheme.primary, size: 15),
                            label: Text(
                              'Save Image',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: context.auraTheme.primary,
                              ),
                            ),
                          )),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShareStatBox({
    required String label,
    required String value,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.auraTheme.surface),
        boxShadow: const [
          BoxShadow(color: Color(0x06312B27), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, color: context.auraTheme.primary, size: 18),
          const SizedBox(height: 6),
          Text(
            value,
            style: GoogleFonts.sora(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: context.auraTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: context.auraTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: context.auraTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: _isLoading
          ? Center(
              child: SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(color: context.auraTheme.primary),
              ),
            )
          : SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderMid,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Title Row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: context.auraTheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.auto_graph_rounded, color: context.auraTheme.primary, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Weekly Insights',
                            style: GoogleFonts.sora(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: context.auraTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: context.auraTheme.textSecondary, size: 22),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Yesterday's Performance Card (if logged data exists)
                  if (_yesterdayStats != null &&
                      ((_yesterdayStats!['mealCount'] as num? ?? 0) > 0 ||
                          (_yesterdayStats!['calories'] as num? ?? 0) > 0)) ...[
                    _buildYesterdayPerformanceCard(),
                    const SizedBox(height: 16),
                  ],

                  // Headline Banner
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: context.auraTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                _headline,
                                style: GoogleFonts.sora(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: context.auraTheme.textPrimary,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: context.auraTheme.card,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '$_consistencyScore% Score',
                                style: GoogleFonts.sora(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: context.auraTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_summary.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            UnitConverter.textInUnits(
                                _summary, context.read<UnitCubit>().state),
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Metric Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          title: 'Workouts Crushed',
                          value: '$_totalWorkouts',
                          subtitle: 'sessions this week',
                          icon: Icons.fitness_center_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          title: 'Avg Daily Cals',
                          value: _avgDailyCalories > 0 ? '$_avgDailyCalories' : '--',
                          subtitle: 'goal: $_calorieTarget kcal',
                          icon: Icons.local_fire_department_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          title: 'Days Logged',
                          value: '$_daysLogged / 7',
                          subtitle: 'tracking adherence',
                          icon: Icons.calendar_month_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildMetricCard(
                          title: 'Weight Delta',
                          value: _weightDelta != null
                              ? _weightDeltaText()
                              : 'Steady',
                          subtitle: '7-day trend',
                          icon: Icons.monitor_weight_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Key Win Callout
                  if (_keyWin.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.auraTheme.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.emoji_events_rounded, color: Color(0xFFD4A017), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'KEY WIN THIS WEEK',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: const Color(0xFF9A7410),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  UnitConverter.textInUnits(
                                      _keyWin, context.read<UnitCubit>().state),
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.auraTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Next Week Focus
                  if (_nextWeekFocus.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.auraTheme.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.track_changes_rounded, color: context.auraTheme.primary, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'NEXT WEEK\'S FOCUS',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: context.auraTheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  UnitConverter.textInUnits(_nextWeekFocus,
                                      context.read<UnitCubit>().state),
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.auraTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],

                  // Share Progress Button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: PressScale(
                        scale: 0.97,
                        child: ElevatedButton.icon(
                          onPressed: _showShareProgressDialog,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: context.auraTheme.primary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 0,
                          ),
                          icon: const Icon(Icons.share_rounded, color: Colors.white, size: 18),
                          label: Text(
                            'Share Progress Card',
                            style: GoogleFonts.sora(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        )),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
    );
  }

  Widget _buildYesterdayPerformanceCard() {
    if (_yesterdayStats == null) return const SizedBox.shrink();

    final cals = (_yesterdayStats!['calories'] as num? ?? 0).round();
    final prot = (_yesterdayStats!['protein'] as num? ?? 0).round();
    final carbs = (_yesterdayStats!['carbs'] as num? ?? 0).round();
    final fats = (_yesterdayStats!['fats'] as num? ?? 0).round();
    final meals = (_yesterdayStats!['mealCount'] as num? ?? 0).toInt();
    final calGoal = (_yesterdayStats!['calorieTarget'] as num? ?? _calorieTarget).toInt();
    final protGoal = (_yesterdayStats!['proteinTarget'] as num? ?? 150).toInt();

    final pct = calGoal > 0 ? ((cals / calGoal) * 100).round().clamp(0, 150) : 0;
    final progress = calGoal > 0 ? (cals / calGoal).clamp(0.0, 1.0) : 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08312B27),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.history_rounded,
                      color: context.auraTheme.primary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Yesterday at a Glance',
                        style: GoogleFonts.sora(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: context.auraTheme.textPrimary,
                        ),
                      ),
                      Text(
                        'Closed Daily Log',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: context.auraTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: pct >= 90 ? AppColors.surface : context.auraTheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: pct >= 90 ? context.auraTheme.border : context.auraTheme.border,
                    width: 0.8,
                  ),
                ),
                child: Text(
                  pct >= 90 && pct <= 110 ? 'Goal Hit 🏆' : '$pct% of Goal',
                  style: GoogleFonts.sora(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: pct >= 90 ? context.auraTheme.primary : context.auraTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Calorie Bar Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Calories Consumed',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                '$cals / $calGoal kcal',
                style: GoogleFonts.sora(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: context.auraTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: AppColors.border,
              valueColor: AlwaysStoppedAnimation<Color>(context.auraTheme.primary),
            ),
          ),
          const SizedBox(height: 14),

          // 4-Macro Grid
          Row(
            children: [
              Expanded(
                child: _buildYesterdayMiniStat(
                  label: 'Protein',
                  value: '${prot}g',
                  target: protGoal > 0 ? '/${protGoal}g' : '',
                  color: context.auraTheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildYesterdayMiniStat(
                  label: 'Carbs',
                  value: '${carbs}g',
                  target: '',
                  color: const Color(0xFFC07020),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildYesterdayMiniStat(
                  label: 'Fats',
                  value: '${fats}g',
                  target: '',
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildYesterdayMiniStat(
                  label: 'Meals',
                  value: '$meals',
                  target: ' logged',
                  color: context.auraTheme.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildYesterdayMiniStat({
    required String label,
    required String value,
    required String target,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: context.auraTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: context.auraTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          RichText(
            text: TextSpan(
              text: value,
              style: GoogleFonts.sora(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: color,
              ),
              children: [
                if (target.isNotEmpty)
                  TextSpan(
                    text: target,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: context.auraTheme.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06312B27),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: context.auraTheme.primary, size: 18),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.sora(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.auraTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.auraTheme.textPrimary),
          ),
          Text(
            subtitle,
            style: GoogleFonts.inter(fontSize: 10.5, color: context.auraTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Authentic official vector WhatsApp silhouette logo
class _WhatsAppLogoPainter extends CustomPainter {
  final Color color;
  const _WhatsAppLogoPainter({this.color = Colors.white});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final path = Path()
      ..moveTo(12.04, 2.0)
      ..cubicTo(6.58, 2.0, 2.13, 6.45, 2.13, 11.91)
      ..cubicTo(2.13, 13.66, 2.59, 15.36, 3.45, 16.86)
      ..lineTo(2.05, 22.0)
      ..lineTo(7.3, 20.62)
      ..cubicTo(8.75, 21.41, 10.38, 21.83, 12.04, 21.83)
      ..cubicTo(17.5, 21.83, 21.95, 17.38, 21.95, 11.92)
      ..cubicTo(21.95, 6.46, 17.5, 2.0, 12.04, 2.0)
      ..close()
      ..moveTo(12.04, 20.15)
      ..cubicTo(10.56, 20.15, 9.11, 19.76, 7.85, 19.0)
      ..lineTo(7.55, 18.82)
      ..lineTo(4.43, 19.64)
      ..lineTo(5.26, 16.6)
      ..lineTo(5.06, 16.29)
      ..cubicTo(4.24, 14.98, 3.81, 13.47, 3.81, 11.91)
      ..cubicTo(3.81, 7.37, 7.5, 3.68, 12.04, 3.68)
      ..cubicTo(16.58, 3.68, 20.27, 7.37, 20.27, 11.91)
      ..cubicTo(20.27, 16.45, 16.58, 20.15, 12.04, 20.15)
      ..close()
      ..moveTo(16.56, 14.41)
      ..cubicTo(16.31, 14.29, 15.09, 13.69, 14.86, 13.61)
      ..cubicTo(14.63, 13.52, 14.47, 13.48, 14.3, 13.73)
      ..cubicTo(14.14, 13.98, 13.66, 14.54, 13.51, 14.71)
      ..cubicTo(13.37, 14.87, 13.22, 14.9, 12.97, 14.77)
      ..cubicTo(12.72, 14.65, 11.92, 14.39, 10.97, 13.54)
      ..cubicTo(10.23, 12.88, 9.73, 12.06, 9.58, 11.81)
      ..cubicTo(9.44, 11.57, 9.56, 11.43, 9.69, 11.31)
      ..cubicTo(9.8, 11.2, 9.93, 11.02, 10.05, 10.88)
      ..cubicTo(10.18, 10.74, 10.22, 10.63, 10.3, 10.47)
      ..cubicTo(10.38, 10.3, 10.34, 10.16, 10.28, 10.04)
      ..cubicTo(10.22, 9.92, 9.73, 8.71, 9.52, 8.22)
      ..cubicTo(9.32, 7.73, 9.12, 7.8, 8.97, 7.79)
      ..cubicTo(8.83, 7.79, 8.67, 7.78, 8.5, 7.78)
      ..cubicTo(8.34, 7.78, 8.07, 7.84, 7.84, 8.09)
      ..cubicTo(7.62, 8.34, 6.98, 8.94, 6.98, 10.15)
      ..cubicTo(6.98, 11.37, 7.86, 12.54, 7.99, 12.71)
      ..cubicTo(8.11, 12.87, 9.73, 15.37, 12.21, 16.44)
      ..cubicTo(12.8, 16.69, 13.26, 16.85, 13.62, 16.96)
      ..cubicTo(14.22, 17.15, 14.76, 17.12, 15.19, 17.06)
      ..cubicTo(15.67, 16.99, 16.67, 16.45, 16.88, 15.86)
      ..cubicTo(17.09, 15.27, 17.09, 14.77, 17.02, 14.65)
      ..cubicTo(16.96, 14.54, 16.81, 14.48, 16.56, 14.41)
      ..close();

    path.fillType = PathFillType.evenOdd;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WhatsAppLogoPainter oldDelegate) => oldDelegate.color != color;
}

/// Authentic official vector Instagram camera logo
class _InstagramLogoPainter extends CustomPainter {
  final Color color;
  const _InstagramLogoPainter({this.color = Colors.white});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Outer rounded square
    final outerRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3.0, 3.0, 18.0, 18.0),
      const Radius.circular(5.5),
    );
    canvas.drawRRect(outerRect, strokePaint);

    // Inner camera lens circle
    canvas.drawCircle(const Offset(12.0, 12.0), 4.5, strokePaint);

    // Top-right camera dot
    canvas.drawCircle(const Offset(16.8, 7.2), 1.25, fillPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InstagramLogoPainter oldDelegate) => oldDelegate.color != color;
}
