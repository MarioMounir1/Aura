// lib/features/calorie_tracker/presentation/meals_dashboard_screen.dart
// Aura — Meals Dashboard (Smart Scanner Rebuild)
//
// Architecture: StatefulWidget with 3 LayoutStates
//   - LayoutState.idle       â†’ Clean slate with Snap/Upload action cards
//   - LayoutState.processing â†’ Shimmer + pulsing analysis text
//   - LayoutState.resultLoaded â†’ Analysis Result Card + contextual banner
//
// Networking: LocalLlamaService (Dio multipart/form-data)
// Data Model: LlamaMealResponse (fully typed)
// Manual Logging: ManualMealService (Dio JSON POST to /meals/manual)

import 'package:aura/core/services/home_widget_service.dart';
import 'package:aura/features/calorie_tracker/presentation/widgets/widget_tip.dart';
import '../../../core/widgets/press_scale.dart';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_tokens.dart';
import 'widgets/home_today.dart';
import 'widgets/log_food_sheet.dart';
import 'widgets/favorites_sheet.dart';
import '../data/services/meal_shortcuts_service.dart';
import 'home_shell_screen.dart';
import '../../../core/services/notification_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/entities/meal_log_entity.dart';
import '../domain/scan_tip.dart';
import '../data/models/llama_meal_response.dart';
import '../../../core/services/analytics_service.dart';
import '../../../core/services/app_switches.dart';
import 'widgets/scan_share_card.dart';
import '../data/models/ai_usage_quota.dart';
import '../data/models/barcode_product.dart';
import '../../premium/data/services/purchase_service.dart';
import '../data/services/local_llama_service.dart';
import '../data/services/barcode_service.dart';
import 'barcode_confirmation_sheet.dart';
import 'widgets/ai_coach_briefing_card.dart';
import 'widgets/calorie_suggestion_card.dart';
import 'widgets/health_sync_widgets.dart';
import '../../../../core/error/error_handler.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/server_route.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/number_input.dart';
import '../../../../core/widgets/app_button.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import 'bloc/dashboard_bloc.dart';
import 'bloc/dashboard_event.dart';
import 'bloc/dashboard_state.dart';

part 'meals_dashboard_processing_result.dart';
part 'meals_dashboard_scanner.dart';
part 'meals_dashboard_manual_log.dart';
part 'meals_dashboard_meal_widgets.dart';
part 'meals_dashboard_diet_plan.dart';

// â”€â”€ Layout State Enum â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

enum LayoutState { idle, processing, resultLoaded }

// â”€â”€ Theme Constants (Delegated to AppColors) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

typedef DashboardThemeColors = AppColors;

// â”€â”€ Existing MealWarning / MealEntry models (preserved) â”€â”€â”€â”€â”€â”€â”€

class MealWarning {
  final String warningText;
  final bool isSevere;
  const MealWarning({required this.warningText, required this.isSevere});
  factory MealWarning.fromJson(Map<String, dynamic> json) => MealWarning(
        warningText: json['warningText'] as String? ?? '',
        isSevere: json['isSevere'] as bool? ?? false,
      );
  Map<String, dynamic> toJson() =>
      {'warningText': warningText, 'isSevere': isSevere};
}

class MealCategoryHelper {
  static const List<Map<String, String>> categoryOptions = [
    {'label': 'Coffee', 'icon': '☕'},
    {'label': 'Breakfast', 'icon': '🥐'},
    {'label': 'Lunch', 'icon': '🥗'},
    {'label': 'Dinner', 'icon': '🍲'},
    {'label': 'Snack', 'icon': '🥪'},
    {'label': 'Beverage', 'icon': '🥤'},
  ];

  static bool isCoffee(String name) {
    final lower = name.toLowerCase();
    const keywords = [
      'coffee',
      'iced coffee',
      'latte',
      'cappuccino',
      'espresso',
      'cold brew',
      'macchiato',
      'mocha',
      'americano',
      'frappe',
      'frappuccino',
      'second cup'
    ];
    return keywords.any((k) => lower.contains(k));
  }

  static bool isBeverageOrCoffee(String name) {
    if (isCoffee(name)) return true;
    final lower = name.toLowerCase();
    const fullWordKeywords = [
      'smoothie',
      'juice',
      'beverage',
      'drink',
      'shake',
      'boba',
      'lemonade',
      'kombucha',
      'pepsi'
    ];
    if (fullWordKeywords.any((k) => lower.contains(k))) return true;

    // Token-based matching for short words so "tea" doesn't match "steak"
    final tokens = lower.split(RegExp(r'[^a-zA-Z0-9]+'));
    const exactWords = {'tea', 'matcha', 'chai', 'soda', 'coke', 'water'};
    return tokens.any((t) => exactWords.contains(t));
  }

  static String detectCategory(String foodName, DateTime time) {
    final lower = foodName.toLowerCase().trim();
    if (isCoffee(lower)) return 'Coffee';
    if (isBeverageOrCoffee(lower)) return 'Beverage';

    final hour = time.hour;
    if (hour >= 5 && hour < 11) return 'Breakfast';
    if (hour >= 11 && hour < 15) return 'Lunch';
    if (hour >= 15 && hour < 18) return 'Snack';
    if (hour >= 18 && hour < 23) return 'Dinner';
    return 'Snack';
  }

  static String detectBadgeText(String foodName, DateTime time) {
    return detectCategory(foodName, time).toUpperCase();
  }

  static String getPlaceholderEmoji(String foodName, [String? category]) {
    final lower = foodName.toLowerCase();
    if (isCoffee(lower) ||
        (category != null && category.toLowerCase().contains('coffee'))) {
      return '☕';
    }
    if (isBeverageOrCoffee(lower) ||
        (category != null && category.toLowerCase().contains('beverage'))) {
      return '🥤';
    }
    if (lower.contains('burger') || lower.contains('sandwich')) return '🍔';
    if (lower.contains('pizza')) return '🍕';
    if (lower.contains('salad')) return '🥗';
    if (lower.contains('egg') ||
        lower.contains('toast') ||
        lower.contains('pancake')) return '🍳';
    if (lower.contains('chicken') ||
        lower.contains('meat') ||
        lower.contains('steak')) return '🥩';
    if (lower.contains('cake') ||
        lower.contains('dessert') ||
        lower.contains('cookie') ||
        lower.contains('chocolate')) return '🍪';
    if (lower.contains('fruit') ||
        lower.contains('apple') ||
        lower.contains('banana')) return '🍎';
    if (category != null) {
      final catLower = category.toLowerCase();
      if (catLower.contains('breakfast')) return '🥐';
      if (catLower.contains('lunch')) return '🥪';
      if (catLower.contains('dinner')) return '🍲';
      if (catLower.contains('snack')) return '🍎';
    }
    return '🥗';
  }
}

class MealEntry {
  final String id;
  final String foodName;
  final String restaurantName;
  final double protein;
  final double carbs;
  final double fat;
  final double calories;
  final List<MealWarning> warnings;
  final bool isHighlyNutritious;
  final DateTime createdAt;
  final String source;
  final String? imagePath;
  final List<IngredientBreakdown> ingredientsBreakdown;
  final String? mealCategory;
  final double servings; // only food-database entries have more or less than 1

  MealEntry({
    required this.id,
    required this.foodName,
    required this.restaurantName,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.calories,
    required this.warnings,
    required this.isHighlyNutritious,
    required DateTime createdAt,
    required this.source,
    this.imagePath,
    required this.ingredientsBreakdown,
    this.mealCategory,
    this.servings = 1,
    // The server sends UTC; everything here shows and groups by local time.
  }) : createdAt = createdAt.toLocal();

  MealEntry copyWith({
    String? id,
    String? foodName,
    String? restaurantName,
    double? protein,
    double? carbs,
    double? fat,
    double? calories,
    List<MealWarning>? warnings,
    bool? isHighlyNutritious,
    DateTime? createdAt,
    String? source,
    String? imagePath,
    List<IngredientBreakdown>? ingredientsBreakdown,
    String? mealCategory,
    double? servings,
  }) {
    return MealEntry(
      id: id ?? this.id,
      foodName: foodName ?? this.foodName,
      restaurantName: restaurantName ?? this.restaurantName,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      calories: calories ?? this.calories,
      warnings: warnings ?? this.warnings,
      isHighlyNutritious: isHighlyNutritious ?? this.isHighlyNutritious,
      createdAt: createdAt ?? this.createdAt,
      source: source ?? this.source,
      imagePath: imagePath ?? this.imagePath,
      ingredientsBreakdown: ingredientsBreakdown ?? this.ingredientsBreakdown,
      mealCategory: mealCategory ?? this.mealCategory,
      servings: servings ?? this.servings,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'foodName': foodName,
        'restaurantName': restaurantName,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'calories': calories,
        'warnings': warnings.map((w) => w.toJson()).toList(),
        'isHighlyNutritious': isHighlyNutritious,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'source': source,
        'imagePath': imagePath,
        'mealCategory': mealCategory,
        'servings': servings,
      };

  factory MealEntry.fromJson(Map<String, dynamic> json) {
    final rawWarnings = json['warnings'] as List<dynamic>? ?? const [];
    return MealEntry(
      id: json['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      foodName: json['foodName'] as String? ?? 'Meal Log',
      restaurantName: json['restaurantName'] as String? ?? 'Meal Log',
      protein: (json['protein'] as num?)?.toDouble() ?? 0.0,
      carbs: (json['carbs'] as num?)?.toDouble() ?? 0.0,
      fat: (json['fat'] as num?)?.toDouble() ?? 0.0,
      calories: (json['calories'] as num?)?.toDouble() ?? 0.0,
      warnings: rawWarnings
          .whereType<Map<String, dynamic>>()
          .map(MealWarning.fromJson)
          .toList(),
      isHighlyNutritious: json['isHighlyNutritious'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      source: json['source'] as String? ?? 'manual',
      imagePath: json['imagePath'] as String?,
      ingredientsBreakdown: const [],
      mealCategory: json['mealCategory'] as String?,
      servings: (json['servings'] as num?)?.toDouble() ?? 1,
    );
  }

  factory MealEntry.fromLlamaResponse(
    LlamaMealResponse r, {
    String? imagePath,
    String? mealCategory,
  }) {
    final a = r.mealAnalysis;
    final List<MealWarning> warnings = [];
    if (a.carbs > 70 && a.protein < 30) {
      warnings.add(const MealWarning(
          warningText: 'High carb / low protein ratio', isSevere: false));
    }
    if (a.calories > 800) {
      warnings.add(const MealWarning(
          warningText: 'High calorie meal detected', isSevere: true));
    }
    if (a.fats > 30) {
      warnings.add(const MealWarning(
          warningText: 'Elevated fat content', isSevere: false));
    }
    return MealEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      foodName: a.detectedFood,
      restaurantName: 'Smart Scanner',
      protein: a.protein.toDouble(),
      carbs: a.carbs.toDouble(),
      fat: a.fats.toDouble(),
      calories: a.calories.toDouble(),
      warnings: warnings,
      isHighlyNutritious: a.isNutritious,
      createdAt: DateTime.now(),
      source: 'image',
      imagePath: imagePath,
      ingredientsBreakdown: const [],
      mealCategory: mealCategory ??
          MealCategoryHelper.detectCategory(a.detectedFood, DateTime.now()),
    );
  }
}

// â”€â”€ Main Dashboard Widget â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class MealsDashboard extends StatefulWidget {
  final Map<String, dynamic>? foodSummary;
  final List<MealLogEntity>? mealLogs;

  const MealsDashboard({super.key, this.foodSummary, this.mealLogs});

  @override
  State<MealsDashboard> createState() => _MealsDashboardState();
}

class _MealsDashboardState extends State<MealsDashboard> {
  // â”€â”€ Macro totals â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  double caloriesConsumed = 0.0;
  double caloriesTarget = 2000.0;
  double proteinConsumed = 0.0;
  double proteinTarget = 150.0;
  double carbsConsumed = 0.0;
  double carbsTarget = 200.0;
  double fatsConsumed = 0.0;
  double fatsTarget = 65.0;

  // â”€â”€ Feed â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  List<MealEntry> logs = [];
  Map<String, dynamic>? _cachedUserProfile;
  Map<String, dynamic>? _cachedSummaryGoals;
  Map<String, dynamic>? _cachedSummaryTotals;
  bool _hasSyncedLogs = false;
  String _activeDietPlanLabel = 'Balanced';

  // ── Scanner State machine ─────────────────────────────────
  LayoutState _layoutState = LayoutState.idle;
  LlamaMealResponse? _llamaResult;
  String? _scanMeal; // the meal "Log Breakfast" is scanning for
  // ignore: unused_field
  String? _errorMessage;
  File? _selectedImage;
  AiUsageQuota? _quota;

  // ── Services ─────────────────────────────────────────────
  final _llamaService = LocalLlamaService();
  final _imagePicker = ImagePicker();
  final _manualService = ManualMealService();
  final _shortcuts = MealShortcutsService();
  final Map<String, String> _favoriteIdsByName = {}; // meal name -> favorite id
  bool _copyingDay = false;
  final _barcodeService = BarcodeService();

  String _todayDateKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  bool _isSameLocalDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  @override
  void dispose() {
    HomeShellScreen.quickLogRequests.removeListener(_onQuickLogRequested);
    HomeWidgetService.logRequested.removeListener(_onWidgetLogRequested);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    HomeShellScreen.quickLogRequests.addListener(_onQuickLogRequested);
    HomeWidgetService.logRequested.addListener(_onWidgetLogRequested);
    HomeWidgetService.listenForLogTaps();
    _initData();
    _loadLocalCache();
    _fetchQuota();
    _fetchTodayMeals();
    _loadFavorites();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startFirstScan();
      try {
        final profileBloc = context.read<ProfileBloc>();
        if (profileBloc.state is! ProfileLoaded) {
          profileBloc.add(LoadProfile());
        }
      } catch (_) {}
      try {
        final dashboardBloc = context.read<DashboardBloc>();
        if (dashboardBloc.state is! DashboardLoaded) {
          dashboardBloc.add(const LoadDashboard());
        }
      } catch (_) {}
    });
  }

  Future<void> _loadLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedProfileStr = prefs.getString('cached_user_profile');
      if (cachedProfileStr != null && cachedProfileStr.isNotEmpty) {
        final decoded = jsonDecode(cachedProfileStr);
        if (decoded is Map<String, dynamic>) {
          _cachedUserProfile = decoded;
        }
      }

      final todayKey = _todayDateKey();
      final cachedMealsStr = prefs.getString('cached_today_meals_$todayKey');
      if (cachedMealsStr != null && cachedMealsStr.isNotEmpty) {
        final decodedList = jsonDecode(cachedMealsStr);
        if (decodedList is List) {
          final cachedEntries = decodedList
              .whereType<Map<String, dynamic>>()
              .map(MealEntry.fromJson)
              .where((m) => _isSameLocalDay(m.createdAt, DateTime.now()))
              .toList();
          if (cachedEntries.isNotEmpty) {
            if (logs.isEmpty) {
              logs = cachedEntries;
            } else {
              _mergeIntoLogs(cachedEntries);
            }
          }
        }
      }

      final cachedTotalsStr = prefs.getString('cached_today_totals_$todayKey');
      if (cachedTotalsStr != null && cachedTotalsStr.isNotEmpty) {
        final decodedTotals = jsonDecode(cachedTotalsStr);
        if (decodedTotals is Map<String, dynamic>) {
          _cachedSummaryTotals = decodedTotals;
        }
      }

      final savedDietPlan = prefs.getString('active_diet_plan_label');
      if (savedDietPlan != null && savedDietPlan.isNotEmpty) {
        _activeDietPlanLabel = savedDietPlan;
      }

      if (mounted) {
        setState(() {
          _recalcTotals();
        });
      }
    } catch (e) {
      debugPrint('Failed to load local dashboard cache: $e');
    }
  }

  /// Setup holds the notification request back until there is a meal to
  /// remind about. Every way of saving one ends up here.
  Future<void> _askForNotificationsAfterFirstMeal() async {
    if (logs.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    const key = HomeShellScreen.askNotificationsAfterMealKey;
    if (prefs.getBool(key) != true) return;
    await prefs.remove(key);
    await NotificationService().requestPermissions();
  }

  Future<void> _saveTodayLogsToPrefs() async {
    _askForNotificationsAfterFirstMeal();
    try {
      final prefs = await SharedPreferences.getInstance();
      final todayKey = _todayDateKey();
      final todayLogs = logs
          .where((m) => _isSameLocalDay(m.createdAt, DateTime.now()))
          .toList();
      await prefs.setString(
        'cached_today_meals_$todayKey',
        jsonEncode(todayLogs.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'cached_today_totals_$todayKey',
        jsonEncode({
          'calories': caloriesConsumed,
          'protein': proteinConsumed,
          'carbs': carbsConsumed,
          'fats': fatsConsumed,
        }),
      );
    } catch (e) {
      debugPrint('Failed to save today logs to prefs: $e');
    }
  }

  Future<void> _fetchTodayMeals() async {
    try {
      final dateStr = _todayDateKey();
      final dio = ApiClient().dio;

      final results = await Future.wait<Response<dynamic>?>([
        dio.get<dynamic>('/meals/history?date=$dateStr').catchError(
            (_) => Response<dynamic>(requestOptions: RequestOptions(path: ''))),
        dio.get<dynamic>('/food-logs/today?date=$dateStr').catchError(
            (_) => Response<dynamic>(requestOptions: RequestOptions(path: ''))),
      ]);

      final historyResp = results[0];
      final foodResp = results[1];
      final prefs = await SharedPreferences.getInstance();
      final List<MealEntry> fetchedEntries = [];
      bool anyResponseSucceeded = false;

      // 1. Parse /meals/history entries (AI scan, barcode, manual)
      final historyData = historyResp?.data;
      if (historyData is Map &&
          historyData['success'] == true &&
          historyData['data'] != null) {
        anyResponseSucceeded = true;
        final rawLogs = historyData['data']['logs'] as List<dynamic>?;
        if (rawLogs != null) {
          for (final item in rawLogs) {
            if (item is! Map) continue;
            final createdAt =
                DateTime.tryParse(item['createdAt']?.toString() ?? '') ??
                    DateTime.now();
            if (!_isSameLocalDay(createdAt, DateTime.now())) continue;

            final double cal = (item['calories'] as num?)?.toDouble() ?? 0.0;
            final double p = (item['protein'] as num?)?.toDouble() ?? 0.0;
            final double c = (item['carbs'] as num?)?.toDouble() ?? 0.0;
            final double f = (item['fats'] as num?)?.toDouble() ?? 0.0;
            final isNutritious = p > 25 && cal < 400;
            final List<MealWarning> warnings = [];
            if (c > 80)
              warnings.add(const MealWarning(
                  warningText: 'High carb load detected', isSevere: false));
            if (f > 20)
              warnings.add(const MealWarning(
                  warningText: 'High saturated fat warning', isSevere: false));
            if (cal > 700)
              warnings.add(const MealWarning(
                  warningText: 'Sodium & saturated fat spike detected',
                  isSevere: true));

            final foodName = item['mealName'] as String? ?? 'Meal Log';
            final id = item['id']?.toString() ??
                DateTime.now().millisecondsSinceEpoch.toString();
            final serverImg = item['imageUrl'] as String?;

            // Restore locally persisted photo and category if server doesn't have it
            final cleanNameKey = foodName.toLowerCase().trim();
            final cachedImg = (serverImg != null && serverImg.isNotEmpty)
                ? serverImg
                : (prefs.getString('meal_photo_$id') ??
                    prefs.getString('meal_photo_$cleanNameKey'));
            final cachedCat = prefs.getString('meal_cat_$id') ??
                prefs.getString('meal_cat_$cleanNameKey');

            fetchedEntries.add(MealEntry(
              id: id,
              foodName: foodName,
              restaurantName: item['restaurantName'] as String? ?? 'AI Scan',
              protein: p,
              carbs: c,
              fat: f,
              calories: cal,
              warnings: warnings,
              isHighlyNutritious: isNutritious,
              createdAt: createdAt,
              source: item['source'] as String? ?? 'image',
              imagePath: (cachedImg != null && cachedImg.isNotEmpty)
                  ? cachedImg
                  : null,
              ingredientsBreakdown: const [],
              mealCategory: cachedCat,
            ));
          }
        }
      }

      // 2. Parse /food-logs/today entries (Food DB search & meal plan items + summary totals/goals)
      final foodData = foodResp?.data;
      if (foodData is Map &&
          foodData['success'] == true &&
          foodData['data'] is Map) {
        anyResponseSucceeded = true;
        final payload = foodData['data'] as Map<String, dynamic>;
        if (payload['goals'] is Map<String, dynamic>) {
          _cachedSummaryGoals = payload['goals'] as Map<String, dynamic>;
        }
        if (payload['totals'] is Map<String, dynamic>) {
          _cachedSummaryTotals = payload['totals'] as Map<String, dynamic>;
        }
        final rawFoodLogs = payload['logs'] as List<dynamic>?;
        if (rawFoodLogs != null) {
          for (final item in rawFoodLogs) {
            if (item is! Map) continue;
            final createdAt =
                DateTime.tryParse(item['loggedAt']?.toString() ?? '') ??
                    DateTime.now();
            if (!_isSameLocalDay(createdAt, DateTime.now())) continue;

            final food = item['food'] as Map<String, dynamic>? ?? {};
            final double servings =
                (item['servings'] as num?)?.toDouble() ?? 1.0;
            final double cal =
                ((food['calories'] as num?)?.toDouble() ?? 0.0) * servings;
            final double p =
                ((food['protein'] as num?)?.toDouble() ?? 0.0) * servings;
            final double c =
                ((food['carbs'] as num?)?.toDouble() ?? 0.0) * servings;
            final double f =
                ((food['fats'] as num?)?.toDouble() ?? 0.0) * servings;
            final isNutritious = p > 25 && cal < 400;
            final List<MealWarning> warnings = [];
            if (c > 80)
              warnings.add(const MealWarning(
                  warningText: 'High carb load detected', isSevere: false));
            if (f > 20)
              warnings.add(const MealWarning(
                  warningText: 'High saturated fat warning', isSevere: false));
            if (cal > 700)
              warnings.add(const MealWarning(
                  warningText: 'Sodium & saturated fat spike detected',
                  isSevere: true));

            final foodName = food['name'] as String? ?? 'Logged Food';
            final id = item['id']?.toString() ??
                DateTime.now().millisecondsSinceEpoch.toString();
            final cleanNameKey = foodName.toLowerCase().trim();
            // Picked for this very entry, so it beats what the same food was
            // logged as another time.
            final cachedCat = prefs.getString('meal_cat_$id') ??
                (item['mealType'] as String?) ??
                prefs.getString('meal_cat_$cleanNameKey');

            fetchedEntries.add(MealEntry(
              id: id,
              foodName: foodName,
              restaurantName: food['brand'] as String? ?? 'Food Database',
              protein: p,
              carbs: c,
              fat: f,
              calories: cal,
              warnings: warnings,
              isHighlyNutritious: isNutritious,
              createdAt: createdAt,
              source: 'food_db',
              imagePath: null,
              ingredientsBreakdown: const [],
              mealCategory: cachedCat,
              servings: servings,
            ));
          }
        }
      }

      if (anyResponseSucceeded && mounted) {
        _hasSyncedLogs = true;
        setState(() {
          _mergeIntoLogs(fetchedEntries);
          _recalcTotals();
        });
        await _saveTodayLogsToPrefs();
      }
    } catch (e) {
      debugPrint('Failed to sync today meals: $e');
    }
  }

  /// Meals deleted here, so an answer that was already on its way when they
  /// were deleted doesn't bring them back.
  final Set<String> _deletedMealIds = {};

  void _mergeIntoLogs(List<MealEntry> fetched) {
    final incoming =
        fetched.where((m) => !_deletedMealIds.contains(m.id)).toList();
    if (incoming.isEmpty) return;
    final Map<String, MealEntry> map = {};

    // 1. Map incoming server-confirmed entries
    for (final inc in incoming) {
      final key = inc.id.isNotEmpty
          ? inc.id
          : '${inc.foodName}_${inc.createdAt.millisecondsSinceEpoch}';
      map[key] = inc;
    }

    // 2. Reconcile with local entries and preserve local photos & categories
    for (final loc in logs) {
      if (!_isSameLocalDay(loc.createdAt, DateTime.now())) continue;
      final key = loc.id.isNotEmpty
          ? loc.id
          : '${loc.foodName}_${loc.createdAt.millisecondsSinceEpoch}';
      final matchingKey = map.containsKey(key)
          ? key
          : map.keys.firstWhere(
              (k) {
                final inc = map[k]!;
                return inc.foodName.toLowerCase().trim() ==
                        loc.foodName.toLowerCase().trim() &&
                    (inc.calories - loc.calories).abs() < 2.0 &&
                    inc.createdAt.difference(loc.createdAt).abs().inMinutes <
                        10;
              },
              orElse: () => '',
            );

      if (matchingKey.isNotEmpty) {
        final inc = map[matchingKey]!;
        final resolvedImg = (inc.imagePath != null && inc.imagePath!.isNotEmpty)
            ? inc.imagePath
            : loc.imagePath;
        final resolvedCat = inc.mealCategory ?? loc.mealCategory;
        map[matchingKey] = inc.copyWith(
          imagePath: resolvedImg,
          mealCategory: resolvedCat,
        );
      } else {
        map[key] = loc;
      }
    }

    final mergedList = map.values
        .where((m) => _isSameLocalDay(m.createdAt, DateTime.now()))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    logs = mergedList;
  }

  Future<void> _fetchQuota() async {
    try {
      final quota = await _llamaService.fetchAiUsage();
      if (mounted) {
        setState(() {
          _quota = quota;
        });
      }
    } catch (e) {
      debugPrint('Quota fetch error: $e');
    }
  }

  @override
  void didUpdateWidget(MealsDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mealLogs != oldWidget.mealLogs ||
        widget.foodSummary != oldWidget.foodSummary) {
      _initData();
      _saveTodayLogsToPrefs();
    }
  }

  // ── Data initialization (preserved from original) ─────────

  void _initData() {
    if (widget.mealLogs != null && widget.mealLogs!.isNotEmpty) {
      final sortedEntities = List<MealLogEntity>.from(widget.mealLogs!)
          .where((e) => _isSameLocalDay(e.createdAt, DateTime.now()))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      // The type picked when logging, for a phone that has no copy of it.
      const categories = {
        'breakfast': 'Breakfast',
        'lunch': 'Lunch',
        'dinner': 'Dinner',
        'snack': 'Snack',
      };
      final entries = widget.foodSummary?['entries'];
      final categoryById = {
        if (entries is List)
          for (final e in entries.whereType<Map>())
            e['id']: categories[e['mealType']],
      };
      final incoming = sortedEntities.map((entity) {
        final isNutritious = entity.protein > 25 && entity.calories < 400;
        final List<MealWarning> warnings = [];
        if (entity.carbs > 80)
          warnings.add(const MealWarning(
              warningText: 'High carb load detected', isSevere: false));
        if (entity.fats > 20)
          warnings.add(const MealWarning(
              warningText: 'High saturated fat warning', isSevere: false));
        if (entity.calories > 700)
          warnings.add(const MealWarning(
              warningText: 'Sodium & saturated fat spike detected',
              isSevere: true));
        return MealEntry(
          id: entity.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
          foodName: entity.mealName,
          restaurantName: entity.restaurantName,
          protein: entity.protein,
          carbs: entity.carbs,
          fat: entity.fats,
          calories: entity.calories,
          warnings: warnings,
          isHighlyNutritious: isNutritious,
          createdAt: entity.createdAt,
          source: entity.source,
          imagePath: entity.imageUrl,
          ingredientsBreakdown: entity.ingredientsBreakdown,
          servings: entity.servings,
          mealCategory: categoryById[entity.id],
        );
      }).toList();

      _mergeIntoLogs(incoming);
    }
    _recalcTotals();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _recalcTotals();
  }

  void _recalcTotals() {
    try {
      final goals = widget.foodSummary?['goals'] as Map<String, dynamic>? ??
          _cachedSummaryGoals ??
          {};

      double? userCalGoal;
      double? userProteinGoal;
      double? userCarbsGoal;
      double? userFatsGoal;

      Map<String, dynamic>? userMap;
      try {
        final profileState = context.read<ProfileBloc>().state;
        if (profileState is ProfileLoaded) {
          userMap = profileState.user;
          _cachedUserProfile = userMap;
        }
      } catch (_) {}
      userMap ??= _cachedUserProfile;

      if (userMap != null) {
        final user = userMap;

        // 1. Direct or nested dailyCalorieGoal from user profile (e.g. 2300 or 3484)
        final directCal = user['dailyCalorieGoal'] ??
            user['targetCalories'] ??
            user['calories'];
        if (directCal != null) {
          final parsed = (directCal is num)
              ? directCal.toDouble()
              : double.tryParse(directCal.toString());
          if (parsed != null && parsed > 0) userCalGoal = parsed;
        }

        if (userCalGoal == null) {
          final goalsMap = user['goals'];
          if (goalsMap is Map) {
            final gCal = goalsMap['dailyCalories'] ??
                goalsMap['calories'] ??
                goalsMap['dailyCalorieGoal'];
            if (gCal != null) {
              final parsed = (gCal is num)
                  ? gCal.toDouble()
                  : double.tryParse(gCal.toString());
              if (parsed != null && parsed > 0) userCalGoal = parsed;
            }
          }
        }

        final rawP =
            user['dailyProteinGoal'] ?? user['proteinGoal'] ?? user['protein'];
        if (rawP != null) {
          final parsed = (rawP is num)
              ? rawP.toDouble()
              : double.tryParse(rawP.toString());
          if (parsed != null && parsed > 0) userProteinGoal = parsed;
        }

        final rawC =
            user['dailyCarbsGoal'] ?? user['carbsGoal'] ?? user['carbs'];
        if (rawC != null) {
          final parsed = (rawC is num)
              ? rawC.toDouble()
              : double.tryParse(rawC.toString());
          if (parsed != null && parsed > 0) userCarbsGoal = parsed;
        }

        final rawF = user['dailyFatsGoal'] ?? user['fatsGoal'] ?? user['fats'];
        if (rawF != null) {
          final parsed = (rawF is num)
              ? rawF.toDouble()
              : double.tryParse(rawF.toString());
          if (parsed != null && parsed > 0) userFatsGoal = parsed;
        }

        // 2. If dailyCalorieGoal was not set in profile, compute from user stats
        if (userCalGoal == null) {
          final w = double.tryParse((user['weightKg'] ?? '').toString());
          final h = double.tryParse((user['heightCm'] ?? '').toString());
          final a = int.tryParse((user['age'] ?? '').toString());
          final g = (user['gender'] ?? 'male').toString().toLowerCase();
          final act = (user['activityLevel'] ?? 'moderate').toString();
          final goalType = (user['goal'] ?? 'maintain').toString();

          if (w != null && h != null && a != null) {
            final double bmr =
                (10 * w) + (6.25 * h) - (5 * a) + (g == 'male' ? 5 : -161);
            final double mult = act == 'sedentary'
                ? 1.2
                : act == 'lightly_active'
                    ? 1.375
                    : act == 'very_active'
                        ? 1.725
                        : 1.55;
            final double adj = goalType == 'lose'
                ? -500
                : goalType == 'gain'
                    ? 500
                    : 0;

            final computedTdee =
                (bmr * mult + adj).roundToDouble().clamp(1200.0, 5000.0);
            userCalGoal = computedTdee;
            userProteinGoal ??= (w * 2.0).roundToDouble().clamp(80.0, 250.0);
            userFatsGoal ??= ((computedTdee * 0.25) / 9.0).roundToDouble();
            userCarbsGoal ??=
                ((computedTdee - (userProteinGoal * 4.0 + userFatsGoal * 9.0)) /
                        4.0)
                    .roundToDouble()
                    .clamp(50.0, 600.0);
          }
        }
      }

      final summaryCal = (goals['calories'] as num?)?.toDouble();
      caloriesTarget = userCalGoal ??
          ((summaryCal != null && summaryCal > 0) ? summaryCal : 2000.0);

      final summaryProtein = (goals['protein'] as num?)?.toDouble();
      proteinTarget = userProteinGoal ??
          ((summaryProtein != null && summaryProtein > 0)
              ? summaryProtein
              : 150.0);

      // If proteinTarget is default 150.0 but calories are high or user has biometrics, calculate accurate target
      if (proteinTarget <= 150.0 && caloriesTarget > 2400) {
        final w = userMap != null
            ? double.tryParse((userMap['weightKg'] ?? '').toString())
            : null;
        if (w != null && w > 0) {
          final pWeight = (w * 2.0).roundToDouble();
          final pCal = ((caloriesTarget * 0.25) / 4.0).roundToDouble();
          proteinTarget = (pWeight > pCal ? pWeight : pCal).clamp(80.0, 250.0);
        } else {
          proteinTarget = (((caloriesTarget * 0.25) / 4.0).roundToDouble())
              .clamp(80.0, 250.0);
        }
      }

      final summaryCarbs = (goals['carbs'] as num?)?.toDouble();
      carbsTarget = userCarbsGoal ??
          ((summaryCarbs != null && summaryCarbs > 0) ? summaryCarbs : 200.0);
      if (carbsTarget <= 200.0 && caloriesTarget > 2400) {
        final f = ((caloriesTarget * 0.25) / 9.0).roundToDouble();
        carbsTarget =
            (((caloriesTarget - (proteinTarget * 4.0 + f * 9.0)) / 4.0)
                    .roundToDouble())
                .clamp(50.0, 700.0);
      }

      final summaryFats = (goals['fats'] as num?)?.toDouble();
      fatsTarget = userFatsGoal ??
          ((summaryFats != null && summaryFats > 0) ? summaryFats : 65.0);
      if (fatsTarget <= 65.0 && caloriesTarget > 2400) {
        fatsTarget = ((caloriesTarget * 0.25) / 9.0).roundToDouble();
      }

      final todayLogs = logs
          .where((m) => _isSameLocalDay(m.createdAt, DateTime.now()))
          .toList();
      if (todayLogs.isNotEmpty) {
        caloriesConsumed = todayLogs.fold(0.0, (s, m) => s + m.calories);
        proteinConsumed = todayLogs.fold(0.0, (s, m) => s + m.protein);
        carbsConsumed = todayLogs.fold(0.0, (s, m) => s + m.carbs);
        fatsConsumed = todayLogs.fold(0.0, (s, m) => s + m.fat);
      } else if (!_hasSyncedLogs) {
        final totals = widget.foodSummary?['totals'] as Map<String, dynamic>? ??
            _cachedSummaryTotals;
        caloriesConsumed = (totals?['calories'] as num?)?.toDouble() ?? 0.0;
        proteinConsumed = (totals?['protein'] as num?)?.toDouble() ?? 0.0;
        carbsConsumed = (totals?['carbs'] as num?)?.toDouble() ?? 0.0;
        fatsConsumed = (totals?['fats'] as num?)?.toDouble() ?? 0.0;
      } else {
        caloriesConsumed = 0.0;
        proteinConsumed = 0.0;
        carbsConsumed = 0.0;
        fatsConsumed = 0.0;
      }
    } catch (e) {
      debugPrint('Error in _recalcTotals: $e');
    }
  }

  // â”€â”€ Image Pick & Upload â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  bool _isPickingImage = false;

  /// Runs what was picked on the last setup screen, once.
  void _startFirstScan() {
    final choice = HomeShellScreen.firstScan;
    HomeShellScreen.firstScan = null;
    switch (choice) {
      case FirstScan.camera:
        _pickAndAnalyze(ImageSource.camera);
      case FirstScan.gallery:
        _pickAndAnalyze(ImageSource.gallery);
      case FirstScan.sample:
        _showSampleMeal();
      case null:
        break;
    }
  }

  static const _sampleMeal = LlamaMealResponse(
    saved: false,
    success: true,
    source: 'sample',
    mealAnalysis: LlamaMealAnalysis(
      detectedFood: 'Grilled chicken, rice and salad',
      calories: 560,
      protein: 42,
      carbs: 58,
      fats: 17,
    ),
    llamaRecommendation: LlamaRecommendation(triggerWarning: false, message: ''),
  );

  /// Shows what a scan looks like. Nothing is sent or saved, and no free scan
  /// is used.
  void _showSampleMeal() {
    setState(() {
      _selectedImage = null;
      _llamaResult = _sampleMeal;
      _layoutState = LayoutState.resultLoaded;
    });
  }

  void _showPhotoSourceSheet() {
    final t = context.auraTheme;
    showLogFoodSheet(
      context,
      title: 'Scan a Meal',
      featured: [
        LogFoodOption(
          icon: Icons.photo_camera_rounded,
          tint: t.primary,
          title: 'Take photo',
          subtitle: 'Of the meal in front of you',
          onSelected: () => _pickAndAnalyze(ImageSource.camera),
        ),
        LogFoodOption(
          icon: Icons.photo_library_rounded,
          tint: t.fats,
          title: 'Pick from gallery',
          subtitle: 'A photo you already took',
          onSelected: () => _pickAndAnalyze(ImageSource.gallery),
        ),
      ],
    );
  }

  /// [meal] is the meal the user chose to log. Without one, the food and the
  /// time of day decide.
  Future<void> _pickAndAnalyze(ImageSource source, {String? meal}) async {
    final scanType = source == ImageSource.camera ? 'camera' : 'gallery';

    if (_quota != null) {
      final isExceeded = scanType == 'camera'
          ? _quota!.isCameraExceeded
          : _quota!.isGalleryExceeded;
      if (isExceeded) {
        _showUpgradeDialog(scanType, _quota!);
        return;
      }
    }

    if (_isPickingImage) return;
    _isPickingImage = true;

    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (picked == null) {
        _isPickingImage = false;
        return;
      }

      setState(() {
        _scanMeal = meal;
        _selectedImage = File(picked.path);
        _layoutState = LayoutState.processing;
        _llamaResult = null;
        _errorMessage = null;
      });

      final result =
          await _llamaService.scanMealImage(_selectedImage!, scanType);

      if (!mounted) return;
      setState(() {
        _llamaResult = result;
        _layoutState = LayoutState.resultLoaded;
      });
      AnalyticsService.instance.scanCompleted(
        source: scanType,
        calories: result.mealAnalysis.calories,
      );
      _fetchQuota();
    } on LlamaApiException catch (e) {
      if (!mounted) return;
      if (e.message.toLowerCase().contains('limit') ||
          e.message.toLowerCase().contains('upgrade')) {
        final clean =
            AppErrorHandler.getUserMessage(e.message, 'Scan limit reached.');
        setState(() {
          _errorMessage = clean;
          _layoutState = LayoutState.idle;
        });
        AnalyticsService.instance.scanLimitHit(source: scanType);
        PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
        return;
      }
      setState(() {
        _errorMessage = e.message;
        _layoutState = LayoutState.idle;
      });
      _showErrorSnackbar(e.message);
    } on LlamaNetworkException catch (e) {
      if (!mounted) return;
      if (e.message.toLowerCase().contains('limit') ||
          e.message.toLowerCase().contains('upgrade')) {
        final clean =
            AppErrorHandler.getUserMessage(e.message, 'Scan limit reached.');
        setState(() {
          _errorMessage = clean;
          _layoutState = LayoutState.idle;
        });
        AnalyticsService.instance.scanLimitHit(source: scanType);
        PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
        return;
      }
      setState(() {
        _errorMessage = e.message;
        _layoutState = LayoutState.idle;
      });
      _showErrorSnackbar(e.message);
    } catch (e) {
      debugPrint('Scan failed: $e');
      if (!mounted) return;
      final permissionMessage = AppErrorHandler.permissionDeniedMessage(e);
      final message = permissionMessage ?? 'Scan failed. Please try again.';
      setState(() {
        _errorMessage = message;
        _layoutState = LayoutState.idle;
      });
      _showErrorSnackbar(message, showSettings: permissionMessage != null);
    } finally {
      _isPickingImage = false;
    }
  }

  void _showUpgradeDialog(String scanType, AiUsageQuota quota) {
    final isPremium = quota.isPremium;
    if (!isPremium) {
      AnalyticsService.instance.scanLimitHit(source: scanType);
      PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
      return;
    }

    final typeLabel = scanType == 'camera'
        ? 'camera'
        : scanType == 'gallery'
            ? 'gallery'
            : 'barcode';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF26211E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Daily Limit Reached',
          style: GoogleFonts.sora(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'You have reached your daily limit for $typeLabel. Your quota will reset tomorrow at midnight UTC.',
          style: GoogleFonts.inter(
              color: Colors.white70, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                Text('Got it', style: GoogleFonts.inter(color: Colors.white60)),
          ),
        ],
      ),
    );
  }

  bool _isSavingScan = false;

  Future<void> _logResultToFeed(
      [LlamaMealResponse? updatedResult, String? category]) async {
    if (_isSavingScan) return; // a second tap on Done would log the meal twice
    _isSavingScan = true;
    try {
      await _saveResultToFeed(updatedResult, category);
    } finally {
      _isSavingScan = false;
    }
  }

  Future<void> _saveResultToFeed(
      LlamaMealResponse? updatedResult, String? category) async {
    final originalScan = _llamaResult;
    final resultToUse = updatedResult ?? _llamaResult;
    if (resultToUse == null) return;

    // Persist scanned image to permanent application documents directory
    String? permanentImagePath;
    if (_selectedImage != null && _selectedImage!.existsSync()) {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        final scansDir = Directory('${docsDir.path}/scanned_meals');
        if (!await scansDir.exists()) {
          await scansDir.create(recursive: true);
        }
        final fileName =
            'meal_scan_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final savedFile =
            await _selectedImage!.copy('${scansDir.path}/$fileName');
        permanentImagePath = savedFile.path;
      } catch (e) {
        permanentImagePath = _selectedImage!.path;
      }
    }

    final resolvedCategory = category ??
        MealCategoryHelper.detectCategory(
            resultToUse.mealAnalysis.detectedFood, DateTime.now());

    String? savedId;
    if (originalScan != null && !originalScan.saved) {
      try {
        savedId = await _manualService.saveScannedMeal(
            resultToUse.mealAnalysis, resolvedCategory);
      } catch (e) {
        // Stay on the result screen so Done can be tapped again.
        if (mounted) {
          _showErrorSnackbar(AppErrorHandler.getUserMessage(
              e, 'Could not save this meal. Please try again.'));
        }
        return;
      }
      if (!mounted) return;
    }

    final entry = MealEntry.fromLlamaResponse(
      resultToUse,
      imagePath: permanentImagePath ?? _selectedImage?.path,
      mealCategory: resolvedCategory,
    ).copyWith(id: savedId);

    // Save image & category mapping locally so it persists across syncs & launches
    try {
      final prefs = await SharedPreferences.getInstance();
      if (permanentImagePath != null) {
        await prefs.setString('meal_photo_${entry.id}', permanentImagePath);
        await prefs.setString(
            'meal_photo_${entry.foodName.toLowerCase().trim()}',
            permanentImagePath);
      }
      await prefs.setString('meal_cat_${entry.id}', resolvedCategory);
      await prefs.setString(
          'meal_cat_${entry.foodName.toLowerCase().trim()}', resolvedCategory);
    } catch (_) {}

    setState(() {
      logs.insert(0, entry);
      _recalcTotals();
      _layoutState = LayoutState.idle;
      _llamaResult = null;
      _selectedImage = null;
    });
    await _saveTodayLogsToPrefs();

    // If user customized the meal name, macros, or serving multiplier before tapping Done,
    // update the backend MealLog row created during /ai/scan-meal so server & local match.
    if (originalScan != null && originalScan.saved && updatedResult != null) {
      final origA = originalScan.mealAnalysis;
      final newA = updatedResult.mealAnalysis;
      final wasEdited = origA.detectedFood != newA.detectedFood ||
          origA.calories != newA.calories ||
          origA.protein != newA.protein ||
          origA.carbs != newA.carbs ||
          origA.fats != newA.fats;
      if (wasEdited) {
        try {
          final dateStr = _todayDateKey();
          final resp = await ApiClient()
              .dio
              .get<dynamic>('/meals/history?date=$dateStr');
          final rawLogs = resp.data?['data']?['logs'] as List<dynamic>?;
          if (rawLogs != null) {
            for (final item in rawLogs) {
              if (item is! Map) continue;
              final itemName =
                  (item['mealName'] as String? ?? '').toLowerCase().trim();
              final itemCal = (item['calories'] as num?)?.toInt() ?? 0;
              final itemId = item['id']?.toString() ?? '';
              if (itemId.isNotEmpty &&
                  itemName == origA.detectedFood.toLowerCase().trim() &&
                  (itemCal - origA.calories).abs() <= 2) {
                await _manualService.updateMealLog(
                  itemId,
                  mealName: newA.detectedFood,
                  calories: newA.calories.toDouble(),
                  protein: newA.protein.toDouble(),
                  carbs: newA.carbs.toDouble(),
                  fats: newA.fats.toDouble(),
                );
                final prefs = await SharedPreferences.getInstance();
                if (permanentImagePath != null) {
                  await prefs.setString(
                      'meal_photo_$itemId', permanentImagePath);
                }
                await prefs.setString('meal_cat_$itemId', resolvedCategory);
                break;
              }
            }
          }
        } catch (e) {
          debugPrint('Failed to sync edited scan result to server: $e');
        }
      }
    }

    try {
      if (mounted) {
        context.read<DashboardBloc>().add(const RefreshDashboard());
      }
    } catch (_) {}
    await _fetchTodayMeals();
    await _fetchQuota();
  }

  Future<void> _discardResult() async {
    final discardedScan = _llamaResult;
    setState(() {
      _layoutState = LayoutState.idle;
      _llamaResult = null;
      _selectedImage = null;
    });

    // Remove the auto-saved scan entry from backend so Weekly Insights & Dashboard stay in sync
    if (discardedScan != null && discardedScan.saved) {
      try {
        final origA = discardedScan.mealAnalysis;
        final dateStr = _todayDateKey();
        final resp =
            await ApiClient().dio.get<dynamic>('/meals/history?date=$dateStr');
        final rawLogs = resp.data?['data']?['logs'] as List<dynamic>?;
        if (rawLogs != null) {
          for (final item in rawLogs) {
            if (item is! Map) continue;
            final itemName =
                (item['mealName'] as String? ?? '').toLowerCase().trim();
            final itemCal = (item['calories'] as num?)?.toInt() ?? 0;
            final itemId = item['id']?.toString() ?? '';
            final createdAt =
                DateTime.tryParse(item['createdAt']?.toString() ?? '');
            final isRecent = createdAt == null ||
                DateTime.now().difference(createdAt).abs().inMinutes < 15;
            if (itemId.isNotEmpty &&
                isRecent &&
                itemName == origA.detectedFood.toLowerCase().trim() &&
                (itemCal - origA.calories).abs() <= 2) {
              await _manualService.deleteMealLog(itemId);
              break;
            }
          }
        }
        if (mounted) {
          context.read<DashboardBloc>().add(const RefreshDashboard());
        }
      } catch (e) {
        debugPrint('Failed to clean up discarded scan on server: $e');
      }
    }
  }

  // â”€â”€ Manual Macro Log Bottom Sheet â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  void _showManualLogSheet({String? meal}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ManualLogSheet(
        service: _manualService,
        initialCategory: meal,
        onSaved: (entry) => _onMealsChanged(() => logs.insert(0, entry)),
      ),
    );
  }

  Future<void> _showEditSheet(MealEntry tapped) async {
    final meal = await _withServerId(tapped);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ManualLogSheet(
        initialEntry: meal,
        service: _manualService,
        onSaved: (updated) => _onMealsChanged(() {
          final idx = logs.indexWhere((m) => m.id == updated.id);
          if (idx >= 0) {
            logs[idx] = updated;
          } else {
            logs.insert(0, updated);
          }
        }),
        onDeleted: () => _onMealsChanged(() {
          _deletedMealIds.add(meal.id);
          logs.removeWhere((m) => m.id == meal.id);
        }),
      ),
    );
  }

  void _onMealsChanged(VoidCallback change) {
    setState(() {
      change();
      _recalcTotals();
    });
    _saveTodayLogsToPrefs();
    _refreshAfterLogging();
  }

  /// A meal added a moment ago can still have a temporary id made on the phone,
  /// which the server doesn't know. Syncs to get the real one.
  Future<MealEntry> _withServerId(MealEntry meal) async {
    bool isTemporary(MealEntry m) => int.tryParse(m.id) != null;
    if (!isTemporary(meal)) return meal;
    await _fetchTodayMeals();
    return logs.firstWhere(
      (m) =>
          !isTemporary(m) &&
          m.foodName == meal.foodName &&
          (m.calories - meal.calories).abs() < 2,
      orElse: () => meal,
    );
  }

  void _showErrorSnackbar(String msg, {bool showSettings = false}) {
    if (!mounted) return;
    final cleanMsg = AppErrorHandler.getUserMessage(msg);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF26211E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF443C36), width: 1),
        ),
        duration: Duration(seconds: showSettings ? 8 : 4),
        // A snackbar with an action stays up forever unless told otherwise.
        persist: false,
        action: showSettings
            ? const SnackBarAction(
                label: 'Settings',
                textColor: AppColors.primaryAccent,
                onPressed: openAppSettings)
            : null,
        content: Row(
          children: [
            const Icon(Icons.info_outline_rounded,
                color: DashboardThemeColors.accentRed, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                cleanMsg,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: DashboardThemeColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ——— BUILD —————————————————————————————————————————————————————

  void _showNutrientsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _NutrientsBottomSheet(
        caloriesConsumed: caloriesConsumed,
        caloriesTarget: caloriesTarget,
        proteinConsumed: proteinConsumed,
        proteinTarget: proteinTarget,
        carbsConsumed: carbsConsumed,
        carbsTarget: carbsTarget,
        fatsConsumed: fatsConsumed,
        fatsTarget: fatsTarget,
        onChangeDietPlan: () {
          Navigator.of(ctx).pop();
          _showDietPlanSheet();
        },
      ),
    );
  }

  void _showDietPlanSheet() {
    Map<String, dynamic>? currentProfile = _cachedUserProfile;
    try {
      final profileState = context.read<ProfileBloc>().state;
      if (profileState is ProfileLoaded) {
        currentProfile = profileState.user;
      }
    } catch (_) {}

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _DietPlanSheet(
        userProfile: currentProfile,
        currentCalories: caloriesTarget,
        currentProtein: proteinTarget,
        currentCarbs: carbsTarget,
        currentFats: fatsTarget,
        currentDietStyle: _activeDietPlanLabel,
        onApplyPlan: ({
          required String goal,
          required String dietStyleLabel,
          required int calories,
          required int protein,
          required int carbs,
          required int fats,
        }) async {
          setState(() {
            _activeDietPlanLabel = dietStyleLabel;
            caloriesTarget = calories.toDouble();
            proteinTarget = protein.toDouble();
            carbsTarget = carbs.toDouble();
            fatsTarget = fats.toDouble();
            if (_cachedUserProfile != null) {
              _cachedUserProfile =
                  Map<String, dynamic>.from(_cachedUserProfile!)
                    ..['goal'] = goal
                    ..['dailyCalorieGoal'] = calories
                    ..['proteinGoal'] = protein
                    ..['carbsGoal'] = carbs
                    ..['fatsGoal'] = fats;
            }
            if (_cachedSummaryGoals != null) {
              _cachedSummaryGoals =
                  Map<String, dynamic>.from(_cachedSummaryGoals!)
                    ..['calories'] = calories
                    ..['protein'] = protein
                    ..['carbs'] = carbs
                    ..['fats'] = fats;
            }
          });

          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('active_diet_plan_label', dietStyleLabel);
            if (_cachedUserProfile != null) {
              await prefs.setString(
                  'cached_user_profile', jsonEncode(_cachedUserProfile));
            }
          } catch (_) {}

          if (!mounted) return;
          try {
            context.read<ProfileBloc>().add(
                  UpdateProfileEvent(
                    goal: goal,
                    dailyCalorieGoal: calories,
                    dailyProteinGoal: protein,
                    dailyCarbsGoal: carbs,
                    dailyFatsGoal: fats,
                  ),
                );
          } catch (_) {}

          try {
            context.read<DashboardBloc>().add(const RefreshDashboard());
          } catch (_) {}

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: context.auraTheme.primary,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                content: Row(
                  children: [
                    Icon(Icons.check_circle_rounded,
                        color: context.auraTheme.onPrimary, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Diet plan updated: $calories kcal · ${protein}g P · ${carbs}g C · ${fats}g F',
                        style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: context.auraTheme.onPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        },
      ),
    );
  }

  void _showQuickLogChoiceSheet() {
    final t = context.auraTheme;
    // Fixed when the sheet opens: what the title says is what gets saved.
    final meal = _nextMealName();
    showLogFoodSheet(
      context,
      title: 'Log $meal',
      featured: [
        LogFoodOption(
          icon: Icons.photo_camera_rounded,
          tint: t.primary,
          title: 'Take Photo',
          subtitle: 'AI estimates calories and macros',
          onSelected: () => _pickAndAnalyze(ImageSource.camera, meal: meal),
        ),
        LogFoodOption(
          icon: Icons.search_rounded,
          tint: t.protein,
          title: 'Search Foods',
          subtitle: 'Find a food by name',
          onSelected: () => Navigator.of(context)
              .pushNamed('/foods/search', arguments: meal.toLowerCase()),
        ),
      ],
      more: [
        LogFoodOption(
          icon: Icons.star_rounded,
          tint: t.carbs,
          title: 'Favorites',
          subtitle: 'Log a saved meal again',
          onSelected: () => _openFavorites(meal),
        ),
        LogFoodOption(
          icon: Icons.content_copy_rounded,
          tint: t.protein,
          title: 'Copy Yesterday',
          subtitle: 'Log everything you had yesterday',
          onSelected: _copyYesterday,
        ),
        LogFoodOption(
          icon: Icons.qr_code_scanner_rounded,
          tint: t.carbs,
          title: 'Scan Barcode',
          subtitle: 'For packaged food',
          onSelected: () => _scanBarcode(meal: meal),
        ),
        LogFoodOption(
          icon: Icons.photo_library_rounded,
          tint: t.fats,
          title: 'Choose from Library',
          subtitle: 'Analyze a photo you already took',
          onSelected: () => _pickAndAnalyze(ImageSource.gallery, meal: meal),
        ),
        LogFoodOption(
          icon: Icons.edit_rounded,
          tint: t.textSecondary,
          title: 'Enter Manually',
          subtitle: 'Type in calories and macros',
          onSelected: () => _showManualLogSheet(meal: meal),
        ),
      ],
    );
  }

  // ── Meal shortcuts (no AI scan used) ─────────────────────────

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  void _refreshAfterLogging() {
    _fetchTodayMeals();
    try {
      context.read<DashboardBloc>().add(const RefreshDashboard());
    } catch (_) {}
  }

  Future<void> _loadFavorites() async {
    try {
      final list = await _shortcuts.favorites();
      if (!mounted) return;
      setState(() {
        _favoriteIdsByName
          ..clear()
          ..addEntries(list.map((f) => MapEntry(f.mealName, f.id)));
      });
    } catch (_) {} // stars just stay empty until the next load
  }

  Future<void> _toggleFavorite(MealEntry meal) async {
    final existing = _favoriteIdsByName[meal.foodName];
    try {
      if (existing != null) {
        await _shortcuts.removeFavorite(existing);
        if (mounted) setState(() => _favoriteIdsByName.remove(meal.foodName));
      } else {
        final fav = await _shortcuts.addFavorite(meal.id, meal: {
          'mealName': meal.foodName,
          'restaurantName': meal.restaurantName,
          'calories': meal.calories,
          'protein': meal.protein,
          'carbs': meal.carbs,
          'fats': meal.fat,
        });
        if (mounted) setState(() => _favoriteIdsByName[fav.mealName] = fav.id);
        _snack('Saved to favorites');
      }
    } catch (_) {
      _snack('Could not update favorites. Try again.');
    }
  }

  void _openFavorites(String meal) {
    showFavoritesSheet(
      context,
      service: _shortcuts,
      onLog: (f) => _logFavorite(f, meal),
      onRemoved: (f) {
        if (mounted) setState(() => _favoriteIdsByName.remove(f.mealName));
      },
    );
  }

  /// The meal chosen for a food, for the lists that only know it by name.
  Future<void> _rememberMeal(String foodName, String meal) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('meal_cat_${foodName.toLowerCase().trim()}', meal);
  }

  Future<void> _logFavorite(FavoriteMeal f, String meal) async {
    try {
      await _shortcuts.logFavorite(f.id, mealType: meal.toLowerCase());
      await _rememberMeal(f.mealName, meal);
      _snack('Logged ${f.mealName}');
      _refreshAfterLogging();
    } catch (_) {
      _snack('Could not log it. Try again.');
    }
  }

  Future<void> _copyYesterday() async {
    if (_copyingDay) return; // a second tap would log everything twice
    _copyingDay = true;
    try {
      final now = DateTime.now();
      final copied =
          await _shortcuts.copyDay(DateTime(now.year, now.month, now.day - 1));
      _snack(copied == 0
          ? 'Nothing was logged yesterday.'
          : 'Copied $copied ${copied == 1 ? 'meal' : 'meals'} from yesterday.');
      if (copied > 0) _refreshAfterLogging();
    } catch (_) {
      _snack('Could not copy yesterday. Try again.');
    } finally {
      _copyingDay = false;
    }
  }

  String _nextMealName() {
    final h = DateTime.now().hour;
    if (h < 11) return 'Breakfast';
    if (h < 16) return 'Lunch';
    if (h < 21) return 'Dinner';
    return 'Snack';
  }

  void _onWidgetLogRequested() {
    if (!HomeWidgetService.logRequested.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_hasSyncedLogs ||
          !HomeWidgetService.logRequested.value) return;
      HomeWidgetService.logRequested.value = false;
      _showQuickLogChoiceSheet();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onQuickLogRequested() {
    if (mounted) _showQuickLogChoiceSheet();
  }

  @override
  Widget build(BuildContext context) {
    final profileState = context.watch<ProfileBloc>().state;
    if (profileState is ProfileLoaded) {
      _recalcTotals();
    }
    // Every change to Today's numbers rebuilds this screen, whatever state
    // the profile bloc is in, so this is where the widget is kept in step.
    if (_hasSyncedLogs &&
        (profileState is ProfileLoaded || _cachedUserProfile != null)) {
      _onWidgetLogRequested();
      HomeWidgetService.update(homeWidgetPayload(
        now: DateTime.now(),
        calories: caloriesConsumed,
        calorieGoal: caloriesTarget,
        protein: proteinConsumed,
        proteinGoal: proteinTarget,
        carbs: carbsConsumed,
        carbsGoal: carbsTarget,
        fats: fatsConsumed,
        fatsGoal: fatsTarget,
      ));
    }

    if (_layoutState == LayoutState.resultLoaded) {
      // Scrolls itself, so its buttons can stay pinned above the tab bar.
      return Scaffold(
        backgroundColor: context.auraTheme.background,
        body: SafeArea(child: _buildAiCanvas()),
      );
    }

    if (_layoutState != LayoutState.idle) {
      return Scaffold(
        backgroundColor: context.auraTheme.background,
        body: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            // Bottom room for the shell's floating tab bar.
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            child: _buildAiCanvas(),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.auraTheme.background,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.gutter, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpace.lg),
              // 1. Header (iOS large title)
              TodayHeader(onCameraTap: _showPhotoSourceSheet),
              const SizedBox(height: AppSpace.xl),

              // 2. Signature: macro ring
              MacroRing(
                calories: caloriesConsumed.toDouble(),
                calorieTarget: caloriesTarget.toDouble(),
                protein: proteinConsumed.toDouble(),
                carbs: carbsConsumed.toDouble(),
                fats: fatsConsumed.toDouble(),
                onTap: _showNutrientsSheet,
              ),
              const SizedBox(height: AppSpace.xl),

              // 3. Macro bars
              MacroBars(
                protein: proteinConsumed.toDouble(),
                proteinTarget: proteinTarget.toDouble(),
                carbs: carbsConsumed.toDouble(),
                carbsTarget: carbsTarget.toDouble(),
                fats: fatsConsumed.toDouble(),
                fatsTarget: fatsTarget.toDouble(),
                onTap: _showNutrientsSheet,
              ),
              const SizedBox(height: AppSpace.xl),

              // 4. The one primary action
              PrimaryActionButton(
                label: 'Log ${_nextMealName()}',
                icon: Icons.add_rounded,
                onPressed: _showQuickLogChoiceSheet,
              ),
              const SizedBox(height: AppSpace.xl),

              // 5. Today's meals
              SectionTitle(
                "Today's Meals",
                trailing: logs.isEmpty
                    ? null
                    : Text(
                        '${NumberFormat.decimalPattern().format(caloriesConsumed.round())} kcal',
                        style: AppType.body
                            .copyWith(color: context.auraTheme.textSecondary)),
              ),
              const SizedBox(height: AppSpace.md),
              Material(
                color: context.auraTheme.card,
                borderRadius: AppRadius.card,
                clipBehavior: Clip.antiAlias,
                child: logs.isEmpty
                    ? SizedBox(
                        width: double.infinity,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpace.lg),
                          child: Text(
                              'Nothing logged yet. Tap Log ${_nextMealName()} to add your first meal.',
                              style: AppType.body.copyWith(
                                  color: context.auraTheme.textSecondary)),
                        ),
                      )
                    : Column(
                        children: [
                          for (final (i, meal) in logs.indexed) ...[
                            if (i > 0)
                              Divider(
                                height: 0.5,
                                thickness: 0.5,
                                indent: AppSpace.lg,
                                endIndent: AppSpace.lg,
                                color: context.auraTheme.borderMid,
                              ),
                            _MealRow(
                              key: ValueKey(meal.id),
                              meal: meal,
                              onTap: () => _showEditSheet(meal),
                              isFavorite:
                                  _favoriteIdsByName.containsKey(meal.foodName),
                              onToggleFavorite: () => _toggleFavorite(meal),
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: AppSpace.sm),
              Center(
                  child: PlanChip(
                      label: _activeDietPlanLabel, onTap: _showDietPlanSheet)),
              const HealthTodayLine(),
              const SizedBox(height: AppSpace.xl),

              // 6. Up next
              const SectionTitle('Up Next'),
              const SizedBox(height: AppSpace.md),
              UpNextCard(
                icon: Icons.fitness_center_rounded,
                tint: context.auraTheme.protein,
                title: "Today's Workout",
                subtitle: 'Open your plan and start a session',
                onTap: () => HomeShellScreen.switchTab(context, 1),
              ),
              const SizedBox(height: AppSpace.md),
              const WidgetTipCard(),
              const CalorieSuggestionCard(),
              ValueListenableBuilder(
                valueListenable: AppSwitches.instance,
                builder: (_, switches, __) => switches.coach
                    ? AiCoachBriefingCard(
                        calorieTarget: caloriesTarget,
                        caloriesConsumed: caloriesConsumed,
                        proteinTarget: proteinTarget,
                        proteinConsumed: proteinConsumed,
                      )
                    : const SizedBox.shrink(),
              ),

              const SizedBox(height: 120),
            ],
          ),
        ),
      ),
    );
  }

  // (macro rings extracted to _MacroRingsSection below)

  // ——— AI CANVAS (STATE SWITCH) ——————————————————————————————————

  Widget _buildAiCanvas() {
    switch (_layoutState) {
      case LayoutState.processing:
        return _ProcessingStateWidget(
          key: const ValueKey('processing'),
          selectedImage: _selectedImage,
        );
      case LayoutState.resultLoaded:
        return _ResultCardWidget(
          key: const ValueKey('result'),
          llamaResult: _llamaResult!,
          selectedImage: _selectedImage,
          initialCategory: _scanMeal,
          onScanOwnMeal: identical(_llamaResult, _sampleMeal)
              ? () {
                  _discardResult();
                  _showPhotoSourceSheet();
                }
              : null,
          tipFor: (calories, protein, carbs, fats) => scanTip(
            calories: calories,
            protein: protein,
            carbs: carbs,
            fats: fats,
            eatenCalories: caloriesConsumed.round(),
            eatenProtein: proteinConsumed.round(),
            eatenCarbs: carbsConsumed.round(),
            eatenFats: fatsConsumed.round(),
            calorieTarget: caloriesTarget.round(),
            proteinTarget: proteinTarget.round(),
            carbsTarget: carbsTarget.round(),
            fatsTarget: fatsTarget.round(),
          ),
          onLogWithResult: (updated, [cat]) => _logResultToFeed(updated, cat),
          onLog: _logResultToFeed,
          onDiscard: _discardResult,
        );
      case LayoutState.idle:
        return _SmartScannerSection(
          key: const ValueKey('idle'),
          quota: _quota,
          onCamera: () => _pickAndAnalyze(ImageSource.camera),
          onGallery: () => _pickAndAnalyze(ImageSource.gallery),
          onBarcode: _scanBarcode,
        );
    }
  }

  // ——— Barcode Scanner Flow ——————————————————————————————————————

  Future<void> _scanBarcode({String? meal}) async {
    if (_quota != null && _quota!.isBarcodeExceeded) {
      _showUpgradeDialog('barcode', _quota!);
      return;
    }

    // Step 1: Open camera-based barcode scanner overlay
    String? detectedBarcode;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _BarcodeScannerOverlay(
        onDetected: (code) {
          detectedBarcode = code;
          Navigator.of(ctx).pop();
        },
        onCancel: () => Navigator.of(ctx).pop(),
      ),
    );

    if (detectedBarcode == null || detectedBarcode!.isEmpty) return;
    if (!mounted) return;

    // Step 2: Show a brief loading indicator
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: context.auraTheme.textPrimary,
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Color(0xFF10B981)),
            ),
            const SizedBox(width: 12),
            Text(
              'Looking up barcode...',
              style: GoogleFonts.inter(fontSize: 12, color: Colors.white),
            ),
          ],
        ),
      ),
    );

    // Step 3: Query the backend
    BarcodeProduct? product;
    try {
      product = await _barcodeService.lookupBarcode(detectedBarcode!);
    } on BarcodeNotFoundException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      // ——— NOT FOUND —→ prompt user for product name & AI estimate ———
      product = await _promptForBarcodeEstimation(context, detectedBarcode!);
      if (product == null || !mounted) return;
    } on BarcodeNetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (e.message.toLowerCase().contains('limit') ||
          e.message.toLowerCase().contains('upgrade') ||
          e.message.toLowerCase().contains('quota')) {
        _fetchQuota();
        AnalyticsService.instance.scanLimitHit(source: 'barcode');
        PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
        return;
      }
      _showErrorSnackbar(AppErrorHandler.getUserMessage(
          e, 'Could not find product details. Please try again.'));
      return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('limit') ||
          errStr.contains('upgrade') ||
          errStr.contains('quota') ||
          errStr.contains('402')) {
        _fetchQuota();
        AnalyticsService.instance.scanLimitHit(source: 'barcode');
        PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
        return;
      }
      _showErrorSnackbar(AppErrorHandler.getUserMessage(
          e, 'Something went wrong. Please try again.'));
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    // Step 4: Show confirmation sheet
    final serving = await showModalBottomSheet<BarcodeServing>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => BarcodeConfirmationSheet(
        product: product!,
        service: _barcodeService,
        mealType: meal?.toLowerCase(),
      ),
    );

    if (serving == null || !mounted) return;

    // Step 5: Add to today's feed
    if (meal != null) await _rememberMeal(serving.product.productName, meal);
    final entry = MealEntry(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      foodName: serving.product.productName,
      restaurantName: 'Barcode Scan',
      protein: serving.protein,
      carbs: serving.carbs,
      fat: serving.fats,
      calories: serving.calories,
      warnings: const [],
      isHighlyNutritious: serving.protein >= 20 && serving.calories < 400,
      createdAt: DateTime.now(),
      source: 'barcode',
      ingredientsBreakdown: const [],
      mealCategory: meal ??
          MealCategoryHelper.detectCategory(
              serving.product.productName, DateTime.now()),
    );

    setState(() {
      logs.insert(0, entry);
      _recalcTotals();
    });
    await _saveTodayLogsToPrefs();
    try {
      if (mounted) {
        context.read<DashboardBloc>().add(const RefreshDashboard());
      }
    } catch (_) {}
    await _fetchTodayMeals();
    await _fetchQuota();
  }

  Future<BarcodeProduct?> _promptForBarcodeEstimation(
    BuildContext context,
    String barcode,
  ) async {
    return showModalBottomSheet<BarcodeProduct>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _BarcodeNamePromptSheet(
        barcode: barcode,
        service: _barcodeService,
      ),
    );
  }
}
// ↑ End of _MealsDashboardState

// ——— Dashboard Header ——————————————————————————————————————————

// ——— Processing State Widget (Isolated Ticker) —————————————————
