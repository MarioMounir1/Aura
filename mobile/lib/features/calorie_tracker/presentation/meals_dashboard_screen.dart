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
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/entities/meal_log_entity.dart';
import '../data/models/llama_meal_response.dart';
import '../../../core/services/analytics_service.dart';
import 'widgets/scan_share_card.dart';
import '../data/models/ai_usage_quota.dart';
import '../data/models/barcode_product.dart';
import '../../premium/data/services/purchase_service.dart';
import '../data/services/local_llama_service.dart';
import '../data/services/barcode_service.dart';
import 'barcode_confirmation_sheet.dart';
import 'widgets/ai_coach_briefing_card.dart';
import '../../../../core/error/error_handler.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/widgets/app_metric_ring.dart';
import '../../../../core/widgets/app_action_tile.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../core/widgets/ad_banner.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import 'bloc/dashboard_bloc.dart';
import 'bloc/dashboard_event.dart';
import 'bloc/dashboard_state.dart';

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
  Map<String, dynamic> toJson() => {'warningText': warningText, 'isSevere': isSevere};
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
    if (isCoffee(lower) || (category != null && category.toLowerCase().contains('coffee'))) {
      return '☕';
    }
    if (isBeverageOrCoffee(lower) || (category != null && category.toLowerCase().contains('beverage'))) {
      return '🥤';
    }
    if (lower.contains('burger') || lower.contains('sandwich')) return '🍔';
    if (lower.contains('pizza')) return '🍕';
    if (lower.contains('salad')) return '🥗';
    if (lower.contains('egg') || lower.contains('toast') || lower.contains('pancake')) return '🍳';
    if (lower.contains('chicken') || lower.contains('meat') || lower.contains('steak')) return '🥩';
    if (lower.contains('cake') || lower.contains('dessert') || lower.contains('cookie') || lower.contains('chocolate'))
      return '🍪';
    if (lower.contains('fruit') || lower.contains('apple') || lower.contains('banana')) return '🍎';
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

  const MealEntry({
    required this.id,
    required this.foodName,
    required this.restaurantName,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.calories,
    required this.warnings,
    required this.isHighlyNutritious,
    required this.createdAt,
    required this.source,
    this.imagePath,
    required this.ingredientsBreakdown,
    this.mealCategory,
  });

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
        'createdAt': createdAt.toIso8601String(),
        'source': source,
        'imagePath': imagePath,
        'mealCategory': mealCategory,
      };

  factory MealEntry.fromJson(Map<String, dynamic> json) {
    final rawWarnings = json['warnings'] as List<dynamic>? ?? const [];
    return MealEntry(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      foodName: json['foodName'] as String? ?? 'Meal Log',
      restaurantName: json['restaurantName'] as String? ?? 'Meal Log',
      protein: (json['protein'] as num?)?.toDouble() ?? 0.0,
      carbs: (json['carbs'] as num?)?.toDouble() ?? 0.0,
      fat: (json['fat'] as num?)?.toDouble() ?? 0.0,
      calories: (json['calories'] as num?)?.toDouble() ?? 0.0,
      warnings: rawWarnings.whereType<Map<String, dynamic>>().map(MealWarning.fromJson).toList(),
      isHighlyNutritious: json['isHighlyNutritious'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      source: json['source'] as String? ?? 'manual',
      imagePath: json['imagePath'] as String?,
      ingredientsBreakdown: const [],
      mealCategory: json['mealCategory'] as String?,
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
      warnings.add(const MealWarning(warningText: 'High carb / low protein ratio', isSevere: false));
    }
    if (a.calories > 800) {
      warnings.add(const MealWarning(warningText: 'High calorie meal detected', isSevere: true));
    }
    if (a.fats > 30) {
      warnings.add(const MealWarning(warningText: 'Elevated fat content', isSevere: false));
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
      mealCategory: mealCategory ?? MealCategoryHelper.detectCategory(a.detectedFood, DateTime.now()),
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
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    HomeShellScreen.quickLogRequests.addListener(_onQuickLogRequested);
    _initData();
    _loadLocalCache();
    _fetchQuota();
    _fetchTodayMeals();
    _loadFavorites();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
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

  Future<void> _saveTodayLogsToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final todayKey = _todayDateKey();
      final todayLogs = logs.where((m) => _isSameLocalDay(m.createdAt, DateTime.now())).toList();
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
        dio
            .get<dynamic>('/meals/history?date=$dateStr')
            .catchError((_) => Response<dynamic>(requestOptions: RequestOptions(path: ''))),
        dio
            .get<dynamic>('/food-logs/today?date=$dateStr')
            .catchError((_) => Response<dynamic>(requestOptions: RequestOptions(path: ''))),
      ]);

      final historyResp = results[0];
      final foodResp = results[1];
      final prefs = await SharedPreferences.getInstance();
      final List<MealEntry> fetchedEntries = [];
      bool anyResponseSucceeded = false;

      // 1. Parse /meals/history entries (AI scan, barcode, manual)
      final historyData = historyResp?.data;
      if (historyData is Map && historyData['success'] == true && historyData['data'] != null) {
        anyResponseSucceeded = true;
        final rawLogs = historyData['data']['logs'] as List<dynamic>?;
        if (rawLogs != null) {
          for (final item in rawLogs) {
            if (item is! Map) continue;
            final createdAt = DateTime.tryParse(item['createdAt']?.toString() ?? '') ?? DateTime.now();
            if (!_isSameLocalDay(createdAt, DateTime.now())) continue;

            final double cal = (item['calories'] as num?)?.toDouble() ?? 0.0;
            final double p = (item['protein'] as num?)?.toDouble() ?? 0.0;
            final double c = (item['carbs'] as num?)?.toDouble() ?? 0.0;
            final double f = (item['fats'] as num?)?.toDouble() ?? 0.0;
            final isNutritious = p > 25 && cal < 400;
            final List<MealWarning> warnings = [];
            if (c > 80) warnings.add(const MealWarning(warningText: 'High carb load detected', isSevere: false));
            if (f > 20) warnings.add(const MealWarning(warningText: 'High saturated fat warning', isSevere: false));
            if (cal > 700)
              warnings.add(const MealWarning(warningText: 'Sodium & saturated fat spike detected', isSevere: true));

            final foodName = item['mealName'] as String? ?? 'Meal Log';
            final id = item['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString();
            final serverImg = item['imageUrl'] as String?;

            // Restore locally persisted photo and category if server doesn't have it
            final cleanNameKey = foodName.toLowerCase().trim();
            final cachedImg = (serverImg != null && serverImg.isNotEmpty)
                ? serverImg
                : (prefs.getString('meal_photo_$id') ?? prefs.getString('meal_photo_$cleanNameKey'));
            final cachedCat = prefs.getString('meal_cat_$id') ?? prefs.getString('meal_cat_$cleanNameKey');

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
              imagePath: (cachedImg != null && cachedImg.isNotEmpty) ? cachedImg : null,
              ingredientsBreakdown: const [],
              mealCategory: cachedCat,
            ));
          }
        }
      }

      // 2. Parse /food-logs/today entries (Food DB search & meal plan items + summary totals/goals)
      final foodData = foodResp?.data;
      if (foodData is Map && foodData['success'] == true && foodData['data'] is Map) {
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
            final createdAt = DateTime.tryParse(item['loggedAt']?.toString() ?? '') ?? DateTime.now();
            if (!_isSameLocalDay(createdAt, DateTime.now())) continue;

            final food = item['food'] as Map<String, dynamic>? ?? {};
            final double servings = (item['servings'] as num?)?.toDouble() ?? 1.0;
            final double cal = ((food['calories'] as num?)?.toDouble() ?? 0.0) * servings;
            final double p = ((food['protein'] as num?)?.toDouble() ?? 0.0) * servings;
            final double c = ((food['carbs'] as num?)?.toDouble() ?? 0.0) * servings;
            final double f = ((food['fats'] as num?)?.toDouble() ?? 0.0) * servings;
            final isNutritious = p > 25 && cal < 400;
            final List<MealWarning> warnings = [];
            if (c > 80) warnings.add(const MealWarning(warningText: 'High carb load detected', isSevere: false));
            if (f > 20) warnings.add(const MealWarning(warningText: 'High saturated fat warning', isSevere: false));
            if (cal > 700)
              warnings.add(const MealWarning(warningText: 'Sodium & saturated fat spike detected', isSevere: true));

            final foodName = food['name'] as String? ?? 'Logged Food';
            final id = item['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString();
            final cleanNameKey = foodName.toLowerCase().trim();
            final cachedCat = prefs.getString('meal_cat_$id') ??
                prefs.getString('meal_cat_$cleanNameKey') ??
                (item['mealType'] as String?);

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
            ));
          }
        }
      }

      if (anyResponseSucceeded && mounted) {
        _hasSyncedLogs = true;
        setState(() {
          if (logs.isEmpty) {
            logs = fetchedEntries..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          } else {
            _mergeIntoLogs(fetchedEntries);
          }
          _recalcTotals();
        });
        await _saveTodayLogsToPrefs();
      }
    } catch (e) {
      debugPrint('Failed to sync today meals: $e');
    }
  }

  void _mergeIntoLogs(List<MealEntry> incoming) {
    if (incoming.isEmpty) return;
    final Map<String, MealEntry> map = {};

    // 1. Map incoming server-confirmed entries
    for (final inc in incoming) {
      final key = inc.id.isNotEmpty ? inc.id : '${inc.foodName}_${inc.createdAt.millisecondsSinceEpoch}';
      map[key] = inc;
    }

    // 2. Reconcile with local entries and preserve local photos & categories
    for (final loc in logs) {
      if (!_isSameLocalDay(loc.createdAt, DateTime.now())) continue;
      final key = loc.id.isNotEmpty ? loc.id : '${loc.foodName}_${loc.createdAt.millisecondsSinceEpoch}';
      final matchingKey = map.containsKey(key)
          ? key
          : map.keys.firstWhere(
              (k) {
                final inc = map[k]!;
                return inc.foodName.toLowerCase().trim() == loc.foodName.toLowerCase().trim() &&
                    (inc.calories - loc.calories).abs() < 2.0 &&
                    inc.createdAt.difference(loc.createdAt).abs().inMinutes < 10;
              },
              orElse: () => '',
            );

      if (matchingKey.isNotEmpty) {
        final inc = map[matchingKey]!;
        final resolvedImg = (inc.imagePath != null && inc.imagePath!.isNotEmpty) ? inc.imagePath : loc.imagePath;
        final resolvedCat = inc.mealCategory ?? loc.mealCategory;
        map[matchingKey] = inc.copyWith(
          imagePath: resolvedImg,
          mealCategory: resolvedCat,
        );
      } else {
        map[key] = loc;
      }
    }

    final mergedList = map.values.where((m) => _isSameLocalDay(m.createdAt, DateTime.now())).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    logs = mergedList;
  }

  String? _lastCompletedScanType;

  Future<void> _fetchQuota({String? checkLimitForType}) async {
    try {
      final quota = await _llamaService.fetchAiUsage();
      if (mounted) {
        setState(() {
          _quota = quota;
        });
        if (checkLimitForType != null && !quota.isPremium) {
          final isNowExceeded = checkLimitForType == 'camera'
              ? quota.isCameraExceeded
              : checkLimitForType == 'gallery'
                  ? quota.isGalleryExceeded
                  : checkLimitForType == 'barcode'
                      ? quota.isBarcodeExceeded
                      : false;
          if (isNowExceeded) {
            AnalyticsService.instance.scanLimitHit(source: checkLimitForType);
            PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
          }
        }
      }
    } catch (e) {
      debugPrint('Quota fetch error: $e');
    }
  }

  @override
  void didUpdateWidget(MealsDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mealLogs != oldWidget.mealLogs || widget.foodSummary != oldWidget.foodSummary) {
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
      final incoming = sortedEntities.map((entity) {
        final isNutritious = entity.protein > 25 && entity.calories < 400;
        final List<MealWarning> warnings = [];
        if (entity.carbs > 80) warnings.add(const MealWarning(warningText: 'High carb load detected', isSevere: false));
        if (entity.fats > 20)
          warnings.add(const MealWarning(warningText: 'High saturated fat warning', isSevere: false));
        if (entity.calories > 700)
          warnings.add(const MealWarning(warningText: 'Sodium & saturated fat spike detected', isSevere: true));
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
        );
      }).toList();

      if (logs.isEmpty) {
        logs = incoming;
      } else {
        _mergeIntoLogs(incoming);
      }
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
      final goals = widget.foodSummary?['goals'] as Map<String, dynamic>? ?? _cachedSummaryGoals ?? {};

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
        final directCal = user['dailyCalorieGoal'] ?? user['targetCalories'] ?? user['calories'];
        if (directCal != null) {
          final parsed = (directCal is num) ? directCal.toDouble() : double.tryParse(directCal.toString());
          if (parsed != null && parsed > 0) userCalGoal = parsed;
        }

        if (userCalGoal == null) {
          final goalsMap = user['goals'];
          if (goalsMap is Map) {
            final gCal = goalsMap['dailyCalories'] ?? goalsMap['calories'] ?? goalsMap['dailyCalorieGoal'];
            if (gCal != null) {
              final parsed = (gCal is num) ? gCal.toDouble() : double.tryParse(gCal.toString());
              if (parsed != null && parsed > 0) userCalGoal = parsed;
            }
          }
        }

        final rawP = user['dailyProteinGoal'] ?? user['proteinGoal'] ?? user['protein'];
        if (rawP != null) {
          final parsed = (rawP is num) ? rawP.toDouble() : double.tryParse(rawP.toString());
          if (parsed != null && parsed > 0) userProteinGoal = parsed;
        }

        final rawC = user['dailyCarbsGoal'] ?? user['carbsGoal'] ?? user['carbs'];
        if (rawC != null) {
          final parsed = (rawC is num) ? rawC.toDouble() : double.tryParse(rawC.toString());
          if (parsed != null && parsed > 0) userCarbsGoal = parsed;
        }

        final rawF = user['dailyFatsGoal'] ?? user['fatsGoal'] ?? user['fats'];
        if (rawF != null) {
          final parsed = (rawF is num) ? rawF.toDouble() : double.tryParse(rawF.toString());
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
            final double bmr = (10 * w) + (6.25 * h) - (5 * a) + (g == 'male' ? 5 : -161);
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

            final computedTdee = (bmr * mult + adj).roundToDouble().clamp(1200.0, 5000.0);
            userCalGoal = computedTdee;
            userProteinGoal ??= (w * 2.0).roundToDouble().clamp(80.0, 250.0);
            userFatsGoal ??= ((computedTdee * 0.25) / 9.0).roundToDouble();
            userCarbsGoal ??= ((computedTdee - (userProteinGoal! * 4.0 + userFatsGoal! * 9.0)) / 4.0)
                .roundToDouble()
                .clamp(50.0, 600.0);
          }
        }
      }

      final summaryCal = (goals['calories'] as num?)?.toDouble();
      caloriesTarget = userCalGoal ?? ((summaryCal != null && summaryCal > 0) ? summaryCal : 2000.0);

      final summaryProtein = (goals['protein'] as num?)?.toDouble();
      proteinTarget = userProteinGoal ?? ((summaryProtein != null && summaryProtein > 0) ? summaryProtein : 150.0);

      // If proteinTarget is default 150.0 but calories are high or user has biometrics, calculate accurate target
      if (proteinTarget <= 150.0 && caloriesTarget > 2400) {
        final w = userMap != null ? double.tryParse((userMap['weightKg'] ?? '').toString()) : null;
        if (w != null && w > 0) {
          final pWeight = (w * 2.0).roundToDouble();
          final pCal = ((caloriesTarget * 0.25) / 4.0).roundToDouble();
          proteinTarget = (pWeight > pCal ? pWeight : pCal).clamp(80.0, 250.0);
        } else {
          proteinTarget = (((caloriesTarget * 0.25) / 4.0).roundToDouble()).clamp(80.0, 250.0);
        }
      }

      final summaryCarbs = (goals['carbs'] as num?)?.toDouble();
      carbsTarget = userCarbsGoal ?? ((summaryCarbs != null && summaryCarbs > 0) ? summaryCarbs : 200.0);
      if (carbsTarget <= 200.0 && caloriesTarget > 2400) {
        final f = ((caloriesTarget * 0.25) / 9.0).roundToDouble();
        carbsTarget = (((caloriesTarget - (proteinTarget * 4.0 + f * 9.0)) / 4.0).roundToDouble()).clamp(50.0, 700.0);
      }

      final summaryFats = (goals['fats'] as num?)?.toDouble();
      fatsTarget = userFatsGoal ?? ((summaryFats != null && summaryFats > 0) ? summaryFats : 65.0);
      if (fatsTarget <= 65.0 && caloriesTarget > 2400) {
        fatsTarget = ((caloriesTarget * 0.25) / 9.0).roundToDouble();
      }

      final todayLogs = logs.where((m) => _isSameLocalDay(m.createdAt, DateTime.now())).toList();
      if (todayLogs.isNotEmpty) {
        caloriesConsumed = todayLogs.fold(0.0, (s, m) => s + m.calories);
        proteinConsumed = todayLogs.fold(0.0, (s, m) => s + m.protein);
        carbsConsumed = todayLogs.fold(0.0, (s, m) => s + m.carbs);
        fatsConsumed = todayLogs.fold(0.0, (s, m) => s + m.fat);
      } else if (!_hasSyncedLogs) {
        final totals = widget.foodSummary?['totals'] as Map<String, dynamic>? ?? _cachedSummaryTotals;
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

  Future<void> _pickAndAnalyze(ImageSource source) async {
    final scanType = source == ImageSource.camera ? 'camera' : 'gallery';

    if (_quota != null) {
      final isExceeded = scanType == 'camera' ? _quota!.isCameraExceeded : _quota!.isGalleryExceeded;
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
        _selectedImage = File(picked.path);
        _layoutState = LayoutState.processing;
        _llamaResult = null;
        _errorMessage = null;
      });

      final result = await _llamaService.scanMealImage(_selectedImage!, scanType);

      if (!mounted) return;
      _lastCompletedScanType = scanType;
      setState(() {
        _llamaResult = result;
        _layoutState = LayoutState.resultLoaded;
      });
      AnalyticsService.instance.scanCompleted(
        source: scanType,
        calories: result.mealAnalysis.calories,
      );
      _fetchQuota();
      PurchaseService.instance.maybeShowFirstScanPaywall(
        context,
        isPremium: _quota?.isPremium ?? false,
      );
    } on LlamaApiException catch (e) {
      if (!mounted) return;
      if (e.message.toLowerCase().contains('limit') || e.message.toLowerCase().contains('upgrade')) {
        final clean = AppErrorHandler.getUserMessage(e.message, 'Scan limit reached.');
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
      if (e.message.toLowerCase().contains('limit') || e.message.toLowerCase().contains('upgrade')) {
        final clean = AppErrorHandler.getUserMessage(e.message, 'Scan limit reached.');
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
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Scan failed. Please try again.';
        _layoutState = LayoutState.idle;
      });
      _showErrorSnackbar('Scan failed. Please try again.');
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
          style: GoogleFonts.sora(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'You have reached your daily limit for $typeLabel. Your quota will reset tomorrow at midnight UTC.',
          style: GoogleFonts.inter(color: Colors.white70, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Got it', style: GoogleFonts.inter(color: Colors.white60)),
          ),
        ],
      ),
    );
  }

  Future<void> _logResultToFeed([LlamaMealResponse? updatedResult, String? category]) async {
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
        final fileName = 'meal_scan_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final savedFile = await _selectedImage!.copy('${scansDir.path}/$fileName');
        permanentImagePath = savedFile.path;
      } catch (e) {
        permanentImagePath = _selectedImage!.path;
      }
    }

    final resolvedCategory =
        category ?? MealCategoryHelper.detectCategory(resultToUse.mealAnalysis.detectedFood, DateTime.now());

    final entry = MealEntry.fromLlamaResponse(
      resultToUse,
      imagePath: permanentImagePath ?? _selectedImage?.path,
      mealCategory: resolvedCategory,
    );

    // Save image & category mapping locally so it persists across syncs & launches
    try {
      final prefs = await SharedPreferences.getInstance();
      if (permanentImagePath != null) {
        await prefs.setString('meal_photo_${entry.id}', permanentImagePath);
        await prefs.setString('meal_photo_${entry.foodName.toLowerCase().trim()}', permanentImagePath);
      }
      await prefs.setString('meal_cat_${entry.id}', resolvedCategory);
      await prefs.setString('meal_cat_${entry.foodName.toLowerCase().trim()}', resolvedCategory);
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
    if (originalScan != null && updatedResult != null) {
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
          final resp = await ApiClient().dio.get<dynamic>('/meals/history?date=$dateStr');
          final rawLogs = resp.data?['data']?['logs'] as List<dynamic>?;
          if (rawLogs != null) {
            for (final item in rawLogs) {
              if (item is! Map) continue;
              final itemName = (item['mealName'] as String? ?? '').toLowerCase().trim();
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
                  await prefs.setString('meal_photo_$itemId', permanentImagePath);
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
    await _fetchQuota(checkLimitForType: _lastCompletedScanType);
  }

  Future<void> _discardResult() async {
    final discardedScan = _llamaResult;
    setState(() {
      _layoutState = LayoutState.idle;
      _llamaResult = null;
      _selectedImage = null;
    });

    // Remove the auto-saved scan entry from backend so Weekly Insights & Dashboard stay in sync
    if (discardedScan != null) {
      try {
        final origA = discardedScan.mealAnalysis;
        final dateStr = _todayDateKey();
        final resp = await ApiClient().dio.get<dynamic>('/meals/history?date=$dateStr');
        final rawLogs = resp.data?['data']?['logs'] as List<dynamic>?;
        if (rawLogs != null) {
          for (final item in rawLogs) {
            if (item is! Map) continue;
            final itemName = (item['mealName'] as String? ?? '').toLowerCase().trim();
            final itemCal = (item['calories'] as num?)?.toInt() ?? 0;
            final itemId = item['id']?.toString() ?? '';
            final createdAt = DateTime.tryParse(item['createdAt']?.toString() ?? '');
            final isRecent = createdAt == null || DateTime.now().difference(createdAt).abs().inMinutes < 15;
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

  void _showManualLogSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ManualLogSheet(
        onSaved: (entry) {
          setState(() {
            logs.insert(0, entry);
            _recalcTotals();
          });
          _saveTodayLogsToPrefs();
          try {
            context.read<DashboardBloc>().add(const RefreshDashboard());
          } catch (_) {}
          _fetchTodayMeals();
        },
        service: _manualService,
        onError: _showErrorSnackbar,
      ),
    );
  }

  void _showEditSheet(MealEntry meal) {
    final idx = logs.indexOf(meal);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ManualLogSheet(
        initialEntry: meal,
        onSaved: (updated) {
          setState(() {
            if (idx >= 0 && idx < logs.length) {
              logs[idx] = updated;
            } else {
              logs.insert(0, updated);
            }
            _recalcTotals();
          });
          _saveTodayLogsToPrefs();
          try {
            context.read<DashboardBloc>().add(const RefreshDashboard());
          } catch (_) {}
          _fetchTodayMeals();
        },
        service: _manualService,
        onError: _showErrorSnackbar,
      ),
    );
  }

  Future<void> _handleDeleteEntry(MealEntry meal, int idx) async {
    // 1. Optimistic remove
    setState(() {
      _hasSyncedLogs = true;
      logs.removeAt(idx);
      _recalcTotals();
    });
    _saveTodayLogsToPrefs();

    bool undone = false;

    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1F1F1F),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            duration: const Duration(seconds: 3),
            content: Row(
              children: [
                const Icon(Icons.delete_outline, color: DashboardThemeColors.accentRed, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Removed "${meal.foodName}"',
                    style: GoogleFonts.inter(fontSize: 12, color: DashboardThemeColors.textPrimary),
                  ),
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Undo',
              textColor: DashboardThemeColors.accentEmerald,
              onPressed: () {
                undone = true;
                setState(() {
                  final insertAt = idx.clamp(0, logs.length);
                  logs.insert(insertAt, meal);
                  _recalcTotals();
                });
                _saveTodayLogsToPrefs();
              },
            ),
          ),
        )
        .closed
        .then((_) async {
      if (undone) return;
      // Fire actual DELETE only after undo window closes without undo
      try {
        if (meal.source == 'food_db') {
          await _manualService.deleteFoodLog(meal.id);
        } else {
          await _manualService.deleteMealLog(meal.id);
        }
        if (mounted) {
          try {
            context.read<DashboardBloc>().add(const RefreshDashboard());
          } catch (_) {}
        }
      } catch (e) {
        // Re-insert on failure
        if (mounted) {
          setState(() {
            final insertAt = idx.clamp(0, logs.length);
            logs.insert(insertAt, meal);
            _recalcTotals();
          });
          _saveTodayLogsToPrefs();
          _showErrorSnackbar(AppErrorHandler.getUserMessage(e, 'Unable to delete meal log.'));
        }
      }
    });
  }

  void _showErrorSnackbar(String msg) {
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
        content: Row(
          children: [
            const Icon(Icons.info_outline_rounded, color: DashboardThemeColors.accentRed, size: 18),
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
              _cachedUserProfile = Map<String, dynamic>.from(_cachedUserProfile!)
                ..['goal'] = goal
                ..['dailyCalorieGoal'] = calories
                ..['proteinGoal'] = protein
                ..['carbsGoal'] = carbs
                ..['fatsGoal'] = fats;
            }
            if (_cachedSummaryGoals != null) {
              _cachedSummaryGoals = Map<String, dynamic>.from(_cachedSummaryGoals!)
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
              await prefs.setString('cached_user_profile', jsonEncode(_cachedUserProfile));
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
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                content: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Diet plan updated: $calories kcal · ${protein}g P · ${carbs}g C · ${fats}g F',
                        style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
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
    showLogFoodSheet(
      context,
      title: 'Log ${_nextMealName()}',
      featured: [
        LogFoodOption(
          icon: Icons.photo_camera_rounded,
          tint: t.primary,
          title: 'Take Photo',
          subtitle: 'AI estimates calories and macros',
          onSelected: () => _pickAndAnalyze(ImageSource.camera),
        ),
        LogFoodOption(
          icon: Icons.search_rounded,
          tint: t.protein,
          title: 'Search Foods',
          subtitle: 'Find a food by name',
          onSelected: () => Navigator.of(context).pushNamed('/foods/search'),
        ),
      ],
      more: [
        LogFoodOption(
          icon: Icons.star_rounded,
          tint: t.carbs,
          title: 'Favorites',
          subtitle: 'Log a saved meal again',
          onSelected: _openFavorites,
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
          onSelected: _scanBarcode,
        ),
        LogFoodOption(
          icon: Icons.photo_library_rounded,
          tint: t.fats,
          title: 'Choose from Library',
          subtitle: 'Analyze a photo you already took',
          onSelected: () => _pickAndAnalyze(ImageSource.gallery),
        ),
        LogFoodOption(
          icon: Icons.edit_rounded,
          tint: t.textSecondary,
          title: 'Enter Manually',
          subtitle: 'Type in calories and macros',
          onSelected: _showManualLogSheet,
        ),
      ],
    );
  }

  // ── Meal shortcuts (no AI scan used) ─────────────────────────

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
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
        final fav = await _shortcuts.addFavorite(meal.id);
        if (mounted) setState(() => _favoriteIdsByName[fav.mealName] = fav.id);
        _snack('Saved to favorites');
      }
    } catch (_) {
      _snack('Could not update favorites. Try again.');
    }
  }

  void _openFavorites() {
    showFavoritesSheet(
      context,
      service: _shortcuts,
      onLog: _logFavorite,
      onRemoved: (f) {
        if (mounted) setState(() => _favoriteIdsByName.remove(f.mealName));
      },
    );
  }

  Future<void> _logFavorite(FavoriteMeal f) async {
    try {
      await _shortcuts.logFavorite(f.id, mealType: _nextMealName().toLowerCase());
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
      final copied = await _shortcuts.copyDay(DateTime(now.year, now.month, now.day - 1));
      _snack(copied == 0 ? 'Nothing was logged yesterday.' : 'Copied $copied ${copied == 1 ? 'meal' : 'meals'} from yesterday.');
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

  void _onQuickLogRequested() {
    if (mounted) _showQuickLogChoiceSheet();
  }

  @override
  Widget build(BuildContext context) {
    bool isPremium = false;
    final profileState = context.watch<ProfileBloc>().state;
    if (profileState is ProfileLoaded) {
      isPremium = profileState.isPremium;
      _recalcTotals();
    }

    if (_layoutState != LayoutState.idle) {
      return Scaffold(
        backgroundColor: context.auraTheme.background,
        body: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.gutter, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpace.lg),
              // 1. Header (iOS large title)
              TodayHeader(onCameraTap: () => _pickAndAnalyze(ImageSource.camera)),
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
              Center(child: PlanChip(label: _activeDietPlanLabel, onTap: _showDietPlanSheet)),
              const SizedBox(height: AppSpace.xl),

              // 5. Up next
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
              AiCoachBriefingCard(
                calorieTarget: caloriesTarget,
                caloriesConsumed: caloriesConsumed,
                proteinTarget: proteinTarget,
                proteinConsumed: proteinConsumed,
              ),
              const SizedBox(height: AppSpace.xxl),

              // 6. Today's meals
              SectionTitle(
                "Today's Meals",
                trailing: TextButton.icon(
                  onPressed: _showManualLogSheet,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Manual Log'),
                  style: TextButton.styleFrom(foregroundColor: context.auraTheme.primary),
                ),
              ),
              const SizedBox(height: 14),

              // 4. Meal Timeline Items
              if (logs.isNotEmpty)
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: logs.length,
                  itemBuilder: (ctx, index) {
                    final meal = logs[index];
                    return _MealTimelineTile(
                      key: ValueKey(meal.id),
                      meal: meal,
                      isLast: index == logs.length - 1,
                      onTap: () => _showEditSheet(meal),
                      // Food-database entries aren't meal logs, so they can't be starred
                      isFavorite: _favoriteIdsByName.containsKey(meal.foodName),
                      onToggleFavorite: meal.source == 'food_db' ? null : () => _toggleFavorite(meal),
                    );
                  },
                ),

              const SizedBox(height: 4),

              if (logs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                  child: Text('Nothing logged yet today.',
                      style: AppType.caption.copyWith(color: context.auraTheme.textSecondary)),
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

  Future<void> _scanBarcode() async {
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
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)),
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
      _showErrorSnackbar(AppErrorHandler.getUserMessage(e, 'Could not find product details. Please try again.'));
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
      _showErrorSnackbar(AppErrorHandler.getUserMessage(e, 'Something went wrong. Please try again.'));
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
      ),
    );

    if (serving == null || !mounted) return;

    // Step 5: Add to today's feed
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
      mealCategory: MealCategoryHelper.detectCategory(serving.product.productName, DateTime.now()),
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
    await _fetchQuota(checkLimitForType: 'barcode');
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

  int _calculateStreak(List<MealEntry> mealLogs) {
    if (mealLogs.isEmpty) return 1;
    final dates = mealLogs.map((l) => DateTime(l.createdAt.year, l.createdAt.month, l.createdAt.day)).toSet();
    final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final yesterday = today.subtract(const Duration(days: 1));

    DateTime checkDate = dates.contains(today) ? today : (dates.contains(yesterday) ? yesterday : today);
    int streak = 0;
    while (dates.contains(checkDate)) {
      streak++;
      checkDate = checkDate.subtract(const Duration(days: 1));
    }
    return streak > 0 ? streak : 1;
  }
}
// ↑ End of _MealsDashboardState

// ——— Dashboard Header ——————————————————————————————————————————

class _DashboardHeader extends StatelessWidget {
  final int streakCount;

  const _DashboardHeader({required this.streakCount});

  @override
  Widget build(BuildContext context) {
    final todayStr = DateFormat('EEEE, d MMMM').format(DateTime.now());
    String userName = '';
    try {
      final profileState = BlocProvider.of<ProfileBloc>(context).state;
      if (profileState is ProfileLoaded) {
        userName = profileState.user['name'] ?? '';
      }
    } catch (_) {}

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.primary,
                              width: 1.5,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10.5),
                            child: Image.asset(
                              'assets/images/aura_logo.png',
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Icon(Icons.fitness_center_rounded, color: AppColors.primary, size: 36),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Aura',
                          style: GoogleFonts.sora(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                todayStr,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: context.auraTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ——— Processing State Widget (Isolated Ticker) —————————————————

class _ProcessingStateWidget extends StatefulWidget {
  final File? selectedImage;

  const _ProcessingStateWidget({super.key, this.selectedImage});

  @override
  State<_ProcessingStateWidget> createState() => _ProcessingStateWidgetState();
}

class _ProcessingStateWidgetState extends State<_ProcessingStateWidget> with TickerProviderStateMixin {
  late final AnimationController _laserController;
  late final AnimationController _shimmerController;
  late final AnimationController _pulseController;
  late final AnimationController _stepController;

  late final Animation<double> _shimmerAnim;
  late final Animation<double> _pulseAnim;

  static const List<Map<String, dynamic>> _aiSteps = [
    {
      'title': 'Detecting meal components...',
      'subtitle': 'Local neural vision scan',
      'icon': Icons.filter_center_focus_rounded,
    },
    {
      'title': 'Estimating portion sizes & weights...',
      'subtitle': 'Analyzing food volume & density',
      'icon': Icons.scale_rounded,
    },
    {
      'title': 'Calculating calories & macros...',
      'subtitle': 'Formulating nutrition profile',
      'icon': Icons.bolt_rounded,
    },
  ];

  @override
  void initState() {
    super.initState();
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    _stepController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..repeat();

    _shimmerAnim = Tween<double>(begin: -1.5, end: 1.5).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOut),
    );
    _pulseAnim = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _laserController.dispose();
    _shimmerController.dispose();
    _pulseController.dispose();
    _stepController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;

    return Column(
      key: const ValueKey('processing'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ——— 1. PHOTO SCANNER WITH LASER & VIEWFINDER RETICLES ———
        if (widget.selectedImage != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              height: 220,
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: theme.borderMid, width: 1),
              ),
              child: Stack(
                children: [
                  // Meal Image
                  Positioned.fill(
                    child: Image.file(
                      widget.selectedImage!,
                      fit: BoxFit.cover,
                    ),
                  ),

                  // Subtle dark gradient vignette
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.25),
                            Colors.black.withValues(alpha: 0.6),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Viewfinder Corner Brackets
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ScannerReticlePainter(
                        color: Colors.white.withValues(alpha: 0.8),
                        cornerLength: 18,
                        strokeWidth: 2.5,
                      ),
                    ),
                  ),

                  // Animated Laser Scanline
                  AnimatedBuilder(
                    animation: _laserController,
                    builder: (context, _) {
                      final scanY = 16.0 + (188.0 * _laserController.value);
                      return Positioned(
                        top: scanY - 16,
                        left: 14,
                        right: 14,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Soft glow aura trailing the laser
                            Container(
                              height: 32,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    AppColors.protein.withValues(alpha: 0.22),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                            // Crisp glowing laser beam
                            Container(
                              height: 2.5,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    Color(0xFF10B981),
                                    Colors.white,
                                    Color(0xFF10B981),
                                    Colors.transparent,
                                  ],
                                  stops: [0.0, 0.25, 0.5, 0.75, 1.0],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.85),
                                    blurRadius: 8,
                                    spreadRadius: 2,
                                  ),
                                  BoxShadow(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    blurRadius: 4,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  // Floating Scanner Chip (Top-Left)
                  Positioned(
                    top: 14,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _pulseAnim,
                            builder: (_, __) => Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF10B981).withValues(alpha: _pulseAnim.value),
                                    blurRadius: 6,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'AI SCANNER',
                            style: GoogleFonts.sora(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Center Pulsing Target Reticle
                  Center(
                    child: AnimatedBuilder(
                      animation: _pulseAnim,
                      builder: (_, __) => Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.auraTheme.card.withValues(alpha: 0.25 * _pulseAnim.value + 0.1),
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.auraTheme.card.withValues(alpha: 0.5 * _pulseAnim.value),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),

        // ——— 2. COMPACT, LIGHT-THEMED ANALYSIS CARD ———
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: theme.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: theme.borderMid.withValues(alpha: 0.6)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Dynamic Step-by-Step AI Status Banner
              AnimatedBuilder(
                animation: _stepController,
                builder: (context, _) {
                  final stepIndex = (_stepController.value * _aiSteps.length).floor().clamp(0, _aiSteps.length - 1);
                  final currentStep = _aiSteps[stepIndex];

                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.22),
                      ),
                    ),
                    child: Row(
                      children: [
                        // Pulsing Icon / Radar Dot
                        AnimatedBuilder(
                          animation: _pulseAnim,
                          builder: (_, __) => Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              currentStep['icon'] as IconData,
                              size: 17,
                              color: theme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Step Title & Subtitle with smooth transition
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                currentStep['title'] as String,
                                style: GoogleFonts.sora(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: theme.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                currentStep['subtitle'] as String,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Mini spinning loader
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(theme.primary),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),

              // Category Badge & Serving Shimmer Placeholders
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildShimmerBox(
                    width: 64,
                    height: 22,
                    borderRadius: 11,
                    theme: theme,
                  ),
                  _buildShimmerBox(
                    width: 52,
                    height: 24,
                    borderRadius: 12,
                    theme: theme,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Food Title Shimmer Placeholders
              _buildShimmerBox(
                width: double.infinity,
                widthFactor: 0.65,
                height: 18,
                borderRadius: 6,
                theme: theme,
              ),
              const SizedBox(height: 6),
              _buildShimmerBox(
                width: double.infinity,
                widthFactor: 0.4,
                height: 12,
                borderRadius: 4,
                theme: theme,
              ),
              const SizedBox(height: 16),

              // Macro Shimmer Grid (Compact 2x2, matching real card)
              Row(
                children: [
                  Expanded(
                    child: _macroShimmerCard(
                      theme: theme,
                      icon: Icons.local_fire_department_rounded,
                      accentColor: Colors.amber,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _macroShimmerCard(
                      theme: theme,
                      icon: Icons.grain_rounded,
                      accentColor: theme.carbs,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _macroShimmerCard(
                      theme: theme,
                      icon: Icons.fitness_center_rounded,
                      accentColor: theme.protein,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _macroShimmerCard(
                      theme: theme,
                      icon: Icons.opacity_rounded,
                      accentColor: theme.fats,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Health Score Shimmer Row
              Row(
                children: [
                  _buildShimmerBox(
                    width: 18,
                    height: 18,
                    borderRadius: 9,
                    theme: theme,
                  ),
                  const SizedBox(width: 8),
                  _buildShimmerBox(
                    width: 80,
                    height: 12,
                    borderRadius: 4,
                    theme: theme,
                  ),
                  const Spacer(),
                  _buildShimmerBox(
                    width: 44,
                    height: 12,
                    borderRadius: 4,
                    theme: theme,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildShimmerBox(
                width: double.infinity,
                height: 6,
                borderRadius: 3,
                theme: theme,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _macroShimmerCard({
    required AuraThemeExtension theme,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border.withValues(alpha: 0.8)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: accentColor.withValues(alpha: 0.6)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildShimmerBox(
                  width: double.infinity,
                  widthFactor: 0.7,
                  height: 11,
                  borderRadius: 4,
                  theme: theme,
                ),
                const SizedBox(height: 4),
                _buildShimmerBox(
                  width: double.infinity,
                  widthFactor: 0.45,
                  height: 9,
                  borderRadius: 3,
                  theme: theme,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShimmerBox({
    required double width,
    required double height,
    required double borderRadius,
    required AuraThemeExtension theme,
    double? widthFactor,
  }) {
    Widget box = AnimatedBuilder(
      animation: _shimmerAnim,
      builder: (_, __) {
        return Container(
          width: widthFactor == null ? width : null,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment(_shimmerAnim.value - 1, 0),
              end: Alignment(_shimmerAnim.value + 1, 0),
              colors: [
                theme.border.withValues(alpha: 0.5),
                theme.surfaceVariant.withValues(alpha: 0.9),
                theme.border.withValues(alpha: 0.5),
              ],
            ),
          ),
        );
      },
    );

    if (widthFactor != null) {
      return FractionallySizedBox(
        widthFactor: widthFactor,
        child: box,
      );
    }
    return box;
  }
}

// ——— Custom Painter for Viewfinder Corners —————————————————————

class _ScannerReticlePainter extends CustomPainter {
  final Color color;
  final double cornerLength;
  final double strokeWidth;

  const _ScannerReticlePainter({
    required this.color,
    this.cornerLength = 18.0,
    this.strokeWidth = 2.5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    const pad = 12.0;

    // Top-Left
    canvas.drawLine(const Offset(pad, pad + 18), const Offset(pad, pad), paint);
    canvas.drawLine(const Offset(pad, pad), const Offset(pad + 18, pad), paint);

    // Top-Right
    canvas.drawLine(Offset(w - pad - 18, pad), Offset(w - pad, pad), paint);
    canvas.drawLine(Offset(w - pad, pad), Offset(w - pad, pad + 18), paint);

    // Bottom-Left
    canvas.drawLine(Offset(pad, h - pad - 18), Offset(pad, h - pad), paint);
    canvas.drawLine(Offset(pad, h - pad), Offset(pad + 18, h - pad), paint);

    // Bottom-Right
    canvas.drawLine(Offset(w - pad - 18, h - pad), Offset(w - pad, h - pad), paint);
    canvas.drawLine(Offset(w - pad, h - pad), Offset(w - pad, h - pad - 18), paint);
  }

  @override
  bool shouldRepaint(covariant _ScannerReticlePainter oldDelegate) => oldDelegate.color != color;
}

// ——— Result Card Widget (Fully Interactive & Editable) —————————

class _ResultCardWidget extends StatefulWidget {
  final LlamaMealResponse llamaResult;
  final File? selectedImage;
  final Function(LlamaMealResponse updatedResult, [String? category])? onLogWithResult;
  final VoidCallback onLog;
  final VoidCallback onDiscard;

  const _ResultCardWidget({
    super.key,
    required this.llamaResult,
    this.selectedImage,
    this.onLogWithResult,
    required this.onLog,
    required this.onDiscard,
  });

  @override
  State<_ResultCardWidget> createState() => _ResultCardWidgetState();
}

class _ResultCardWidgetState extends State<_ResultCardWidget> {
  double _servingMultiplier = 1.0;
  String? _editedFoodName;
  int? _editedCalories;
  int? _editedProtein;
  int? _editedCarbs;
  int? _editedFats;
  String? _selectedCategory;
  bool _isSharing = false;

  Future<void> _shareResult(BuildContext btnCtx, int calories, int protein, int carbs, int fats) async {
    AnalyticsService.instance.shareClicked(content: 'scan_result');
    final box = btnCtx.findRenderObject() as RenderBox?;
    final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;
    setState(() => _isSharing = true);
    try {
      await ScanShareCard.share(
        ScanShareData(
          foodName: _foodName,
          calories: calories,
          protein: protein,
          carbs: carbs,
          fats: fats,
          photo: widget.selectedImage,
        ),
        origin: origin,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't create the share image. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  String get _foodName => _editedFoodName ?? widget.llamaResult.mealAnalysis.detectedFood;
  int get _calories => _editedCalories ?? widget.llamaResult.mealAnalysis.calories;
  int get _protein => _editedProtein ?? widget.llamaResult.mealAnalysis.protein;
  int get _carbs => _editedCarbs ?? widget.llamaResult.mealAnalysis.carbs;
  int get _fats => _editedFats ?? widget.llamaResult.mealAnalysis.fats;

  String _getCategoryBadgeText() {
    if (_selectedCategory != null) {
      return _selectedCategory!.toUpperCase();
    }
    return MealCategoryHelper.detectBadgeText(_foodName, DateTime.now());
  }

  void _showCategoryPicker(BuildContext context) {
    final theme = context.auraTheme;
    final currentCat = _selectedCategory ?? MealCategoryHelper.detectCategory(_foodName, DateTime.now());

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        decoration: BoxDecoration(
          color: theme.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: theme.borderMid,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Text(
                    'Select Meal Category',
                    style: GoogleFonts.sora(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: theme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: MealCategoryHelper.categoryOptions.map((item) {
                  final label = item['label']!;
                  final icon = item['icon']!;
                  final isSelected = currentCat.toLowerCase() == label.toLowerCase();
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedCategory = label;
                      });
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: isSelected ? theme.primary.withValues(alpha: 0.12) : theme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected ? theme.primary : theme.border,
                          width: isSelected ? 1.8 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(icon, style: const TextStyle(fontSize: 18)),
                          const SizedBox(width: 8),
                          Text(
                            label,
                            style: GoogleFonts.sora(
                              fontSize: 14,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                              color: isSelected ? theme.primary : theme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  int _calculateHealthScore(int cal, int prot, int carb, int fat) {
    if (cal <= 0) return 75;
    final pCal = (prot * 4) / cal;
    final cCal = (carb * 4) / cal;
    final fCal = (fat * 9) / cal;

    double score = 50.0;
    score += (pCal * 100).clamp(0, 30);
    if (cCal >= 0.3 && cCal <= 0.6) score += 15;
    if (fCal >= 0.15 && fCal <= 0.35) score += 15;
    if (cal < 650) score += 10;

    return score.round().clamp(20, 98);
  }

  void _editFoodName(BuildContext context) {
    final controller = TextEditingController(text: _foodName);
    final theme = context.auraTheme;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Edit Meal Name',
          style: GoogleFonts.sora(
            fontWeight: FontWeight.bold,
            color: theme.textPrimary,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          style: GoogleFonts.inter(color: theme.textPrimary),
          decoration: InputDecoration(
            hintText: 'e.g. Large Chicken Pizza',
            hintStyle: GoogleFonts.inter(color: theme.textMuted),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.inter(color: theme.textSecondary)),
          ),
          PressScale(
              scale: 0.97,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final text = controller.text.trim();
                  if (text.isNotEmpty) {
                    setState(() => _editedFoodName = text);
                  }
                  Navigator.pop(ctx);
                },
                child: Text('Save', style: GoogleFonts.sora(fontWeight: FontWeight.bold, color: Colors.white)),
              )),
        ],
      ),
    );
  }

  void _editMacro(BuildContext context, String macroName, int currentValue, Function(int) onSaved) {
    final controller = TextEditingController(text: currentValue.toString());
    final theme = context.auraTheme;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Edit $macroName',
          style: GoogleFonts.sora(
            fontWeight: FontWeight.bold,
            color: theme.textPrimary,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          style: GoogleFonts.inter(color: theme.textPrimary),
          decoration: InputDecoration(
            suffixText: macroName == 'Calories' ? 'kcal' : 'g',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.inter(color: theme.textSecondary)),
          ),
          PressScale(
              scale: 0.97,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final val = int.tryParse(controller.text.trim());
                  if (val != null && val >= 0) {
                    setState(() => onSaved(val));
                  }
                  Navigator.pop(ctx);
                },
                child: Text('Save', style: GoogleFonts.sora(fontWeight: FontWeight.bold, color: Colors.white)),
              )),
        ],
      ),
    );
  }

  void _showFullEditSheet(BuildContext context) {
    final nameCtrl = TextEditingController(text: _foodName);
    final calCtrl = TextEditingController(text: _calories.toString());
    final protCtrl = TextEditingController(text: _protein.toString());
    final carbCtrl = TextEditingController(text: _carbs.toString());
    final fatCtrl = TextEditingController(text: _fats.toString());
    final theme = context.auraTheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          decoration: BoxDecoration(
            color: theme.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.borderMid,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Customize Meal & Macros',
                    style: GoogleFonts.sora(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: theme.textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                style: GoogleFonts.inter(color: theme.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Meal Name',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: calCtrl,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.inter(color: theme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Calories',
                        suffixText: 'kcal',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: carbCtrl,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.inter(color: theme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Carbs',
                        suffixText: 'g',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: protCtrl,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.inter(color: theme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Protein',
                        suffixText: 'g',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: fatCtrl,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.inter(color: theme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Fats',
                        suffixText: 'g',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onDiscard();
                    },
                    icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.error),
                    label: Text('Discard Scan', style: GoogleFonts.inter(color: AppColors.error, fontSize: 13)),
                  ),
                  const Spacer(),
                  PressScale(
                      scale: 0.97,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.primary,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          final n = nameCtrl.text.trim();
                          final c = int.tryParse(calCtrl.text.trim());
                          final p = int.tryParse(protCtrl.text.trim());
                          final cb = int.tryParse(carbCtrl.text.trim());
                          final f = int.tryParse(fatCtrl.text.trim());

                          setState(() {
                            if (n.isNotEmpty) _editedFoodName = n;
                            if (c != null && c >= 0) _editedCalories = c;
                            if (p != null && p >= 0) _editedProtein = p;
                            if (cb != null && cb >= 0) _editedCarbs = cb;
                            if (f != null && f >= 0) _editedFats = f;
                          });
                          Navigator.pop(ctx);
                        },
                        child: Text(
                          'Save Changes',
                          style: GoogleFonts.sora(fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      )),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final rec = widget.llamaResult.llamaRecommendation;

    final scaledCalories = (_calories * _servingMultiplier).round();
    final scaledProtein = (_protein * _servingMultiplier).round();
    final scaledCarbs = (_carbs * _servingMultiplier).round();
    final scaledFats = (_fats * _servingMultiplier).round();

    final healthScore = _calculateHealthScore(scaledCalories, scaledProtein, scaledCarbs, scaledFats);
    final categoryText = _getCategoryBadgeText();

    // Generate ingredient pill items for photo overlay
    final rawNameParts = _foodName.split(RegExp(r'[,&+]| and '));
    final List<String> tagItems = [];
    if (rawNameParts.length > 1) {
      for (var p in rawNameParts) {
        final trimmed = p.trim();
        if (trimmed.isNotEmpty) tagItems.add(trimmed);
      }
    }
    if (tagItems.isEmpty) {
      tagItems.addAll([
        _foodName.split(' ').take(2).join(' '),
        'Protein · ${scaledProtein}g',
        'Carbs · ${scaledCarbs}g',
      ]);
    }

    return Column(
      key: const ValueKey('result'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ——— 1. PHOTO HEADER WITH FLOATING ANNOTATION TAGS ———————————————————
        if (widget.selectedImage != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              height: 220,
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: theme.borderMid, width: 1),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.file(
                      widget.selectedImage!,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.15),
                            Colors.black.withValues(alpha: 0.55),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Verified Badge top-right
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: theme.card.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.cyan.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.verified_outlined, size: 13, color: AppColors.cyan),
                          const SizedBox(width: 4),
                          Text(
                            'Locally Verified',
                            style: GoogleFonts.sora(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: theme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Floating Ingredient Tags Overlaid on Image
                  if (tagItems.isNotEmpty)
                    Positioned(
                      top: 24,
                      left: 16,
                      child: _buildFloatingTag(tagItems[0], theme),
                    ),
                  if (tagItems.length > 1)
                    Positioned(
                      bottom: 24,
                      left: 16,
                      child: _buildFloatingTag(tagItems[1], theme),
                    ),
                  if (tagItems.length > 2)
                    Positioned(
                      bottom: 24,
                      right: 16,
                      child: _buildFloatingTag(tagItems[2], theme),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),

        // ——— MAIN STRUCTURED RESULT CARD —————————————————————————————————————
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: theme.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: theme.borderMid.withValues(alpha: 0.6)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ——— 2. CATEGORY BADGE, MEAL NAME & SERVING STEPPER —————————————————
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Category Badge (Interactive — tap to change)
                        InkWell(
                          onTap: () => _showCategoryPicker(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme.primary.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  categoryText,
                                  style: GoogleFonts.sora(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                    color: theme.primary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 14,
                                  color: theme.primary,
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Quantity / Serving Stepper
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap:
                                    _servingMultiplier > 0.5 ? () => setState(() => _servingMultiplier -= 0.5) : null,
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.remove, size: 16, color: theme.textPrimary),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Text(
                                  '${_servingMultiplier % 1 == 0 ? _servingMultiplier.toInt() : _servingMultiplier}x',
                                  style: GoogleFonts.sora(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: theme.textPrimary,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => setState(() => _servingMultiplier += 0.5),
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.add, size: 16, color: theme.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Tappable Meal Name
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _editFoodName(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _foodName,
                                  style: GoogleFonts.sora(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: theme.textPrimary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: theme.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: theme.border),
                                ),
                                child: Icon(Icons.edit_outlined, size: 16, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.border),

              // ——— 3. 2x2 ICON + MACRO GRID (TAPPABLE TO EDIT) ————————————————————
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Calories',
                            value: '$scaledCalories kcal',
                            icon: Icons.local_fire_department_rounded,
                            iconColor: AppColors.success,
                            theme: theme,
                            onTap: () => _editMacro(context, 'Calories', _calories, (v) => _editedCalories = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Carbs',
                            value: '${scaledCarbs}g',
                            icon: Icons.grain_rounded,
                            iconColor: AppColors.carbs,
                            theme: theme,
                            onTap: () => _editMacro(context, 'Carbs', _carbs, (v) => _editedCarbs = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Protein',
                            value: '${scaledProtein}g',
                            icon: Icons.fitness_center_rounded,
                            iconColor: AppColors.protein,
                            theme: theme,
                            onTap: () => _editMacro(context, 'Protein', _protein, (v) => _editedProtein = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Fats',
                            value: '${scaledFats}g',
                            icon: Icons.opacity_rounded,
                            iconColor: AppColors.fats,
                            theme: theme,
                            onTap: () => _editMacro(context, 'Fats', _fats, (v) => _editedFats = v),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ——— 4. HEALTH SCORE ROW —————————————————————————————————————————————
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.favorite_rounded, size: 16, color: AppColors.success),
                              const SizedBox(width: 6),
                              Text(
                                'Health Score',
                                style: GoogleFonts.sora(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: theme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '$healthScore / 100',
                            style: GoogleFonts.sora(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: healthScore >= 70
                                  ? AppColors.success
                                  : (healthScore >= 50 ? AppColors.warning : AppColors.error),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: (healthScore / 100).clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: theme.border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            healthScore >= 70
                                ? AppColors.success
                                : (healthScore >= 50 ? AppColors.warning : AppColors.error),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ——— AI COACH NOTE —————————————————————————————————————————————————
              if (rec.message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: rec.triggerWarning
                          ? AppColors.warning.withValues(alpha: 0.12)
                          : theme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: rec.triggerWarning
                            ? AppColors.warning.withValues(alpha: 0.4)
                            : theme.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              rec.triggerWarning ? Icons.warning_amber_rounded : Icons.auto_awesome,
                              color: rec.triggerWarning ? AppColors.warning : theme.primary,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Your AI Coach',
                              style: GoogleFonts.sora(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: rec.triggerWarning ? AppColors.warning : theme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          () {
                            var msg = rec.message.trim();
                            // Strip any internal model prefixes or legacy notices
                            final prefixes = [
                              'Llama Notice: ',
                              'Llama Notice:',
                              'Llama notice: ',
                              'Llama notice:',
                              'Llama says: ',
                              'Llama says:',
                              'Aura Coach: ',
                              'Aura Coach:',
                              'Aura notice: ',
                              'Aura notice:',
                              'Notice: ',
                              'Notice:',
                            ];
                            for (final prefix in prefixes) {
                              if (msg.toLowerCase().startsWith(prefix.toLowerCase())) {
                                msg = msg.substring(prefix.length).trimLeft();
                                break;
                              }
                            }
                            return msg;
                          }(),
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            height: 1.4,
                            color: theme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              const SizedBox(height: 12),

              // ——— Share card ————————————————————————————————
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Builder(
                  builder: (btnCtx) => TextButton.icon(
                    onPressed: _isSharing
                        ? null
                        : () => _shareResult(btnCtx, scaledCalories, scaledProtein, scaledCarbs, scaledFats),
                    icon: _isSharing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(Icons.ios_share_rounded, size: 18, color: theme.primary),
                    label: Text(
                      'Share',
                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: theme.primary),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 8),

              // ——— 5. ACTION BUTTONS AT BOTTOM ————————————————————————————————
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Row(
                  children: [
                    // Fix Results (Opens complete edit modal)
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Fix results',
                        icon: Icons.tune_rounded,
                        iconColor: AppColors.warning,
                        onPressed: () => _showFullEditSheet(context),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Done (Logs verified / edited meal)
                    Expanded(
                      child: AppButton.primary(
                        label: 'Done',
                        icon: Icons.check_circle_rounded,
                        onPressed: () {
                          final updatedResponse = LlamaMealResponse(
                            success: widget.llamaResult.success,
                            source: widget.llamaResult.source,
                            mealAnalysis: LlamaMealAnalysis(
                              detectedFood: _foodName,
                              calories: scaledCalories,
                              protein: scaledProtein,
                              carbs: scaledCarbs,
                              fats: scaledFats,
                            ),
                            llamaRecommendation: widget.llamaResult.llamaRecommendation,
                          );
                          final cat = _selectedCategory ?? MealCategoryHelper.detectCategory(_foodName, DateTime.now());
                          if (widget.onLogWithResult != null) {
                            widget.onLogWithResult!(updatedResponse, cat);
                          } else {
                            widget.onLog();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFloatingTag(String text, AuraThemeExtension theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.primary.withValues(alpha: 0.6), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: theme.textPrimary,
        ),
      ),
    );
  }

  Widget _buildMacroCard({
    required String title,
    required String value,
    required IconData icon,
    required Color iconColor,
    required AuraThemeExtension theme,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: theme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: GoogleFonts.sora(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: theme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.edit_outlined, size: 14, color: theme.textMuted.withValues(alpha: 0.45)),
            ],
          ),
        ),
      ),
    );
  }
}

// ——— Barcode Scanner Overlay (½-screen modal) ———————————————————

/// Full-screen-ish camera overlay that reads barcodes via mobile_scanner.
/// Pops immediately on first detection, returning the scanned barcode string.
class _BarcodeScannerOverlay extends StatefulWidget {
  final void Function(String barcode) onDetected;
  final VoidCallback onCancel;

  const _BarcodeScannerOverlay({
    required this.onDetected,
    required this.onCancel,
  });

  @override
  State<_BarcodeScannerOverlay> createState() => _BarcodeScannerOverlayState();
}

class _BarcodeScannerOverlayState extends State<_BarcodeScannerOverlay>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final MobileScannerController _controller;
  late final AnimationController _laserController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnim;
  bool _detected = false;
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      returnImage: false,
    );
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _checkInitialPermission();
  }

  Future<void> _checkInitialPermission() async {
    final status = await Permission.camera.status;
    if (status.isPermanentlyDenied) {
      if (mounted) {
        setState(() => _permissionDenied = true);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Permission.camera.status.then((status) {
        if (status.isGranted && mounted) {
          setState(() => _permissionDenied = false);
          _controller.start();
        }
      });
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _laserController.dispose();
    _pulseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;

    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Handle bar
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.borderMid,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.qr_code_scanner_rounded,
                    color: theme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan Barcode',
                        style: GoogleFonts.sora(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                      Text(
                        'Point camera at product barcode',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Flashlight',
                  icon: Icon(Icons.flash_on_rounded, color: theme.primary, size: 20),
                  onPressed: () => _controller.toggleTorch(),
                ),
                IconButton(
                  tooltip: 'Switch Camera',
                  icon: Icon(Icons.cameraswitch_outlined, color: theme.textSecondary, size: 20),
                  onPressed: () => _controller.switchCamera(),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                  onPressed: widget.onCancel,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Camera view
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: theme.borderMid, width: 1),
                  ),
                  child: _permissionDenied
                      ? Container(
                          color: theme.surface,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.camera_alt_outlined, color: theme.primary, size: 48),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Camera Access Needed',
                                    style: GoogleFonts.sora(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: theme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Please enable camera permission in app settings to scan barcodes.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(fontSize: 12, color: theme.textSecondary),
                                  ),
                                  const SizedBox(height: 16),
                                  PressScale(
                                      scale: 0.97,
                                      child: ElevatedButton.icon(
                                        onPressed: openAppSettings,
                                        icon: const Icon(Icons.settings, size: 18),
                                        label: const Text('Open App Settings'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: theme.primary,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                      )),
                                ],
                              ),
                            ),
                          ),
                        )
                      : Stack(
                          children: [
                            MobileScanner(
                              controller: _controller,
                              errorBuilder: (context, error) {
                                final isPerm = error.errorCode == MobileScannerErrorCode.permissionDenied;
                                return Container(
                                  color: theme.surface,
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isPerm ? Icons.camera_alt_outlined : Icons.videocam_outlined,
                                            color: theme.primary,
                                            size: 48,
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            isPerm ? 'Camera Access Needed' : 'Camera Ready',
                                            style: GoogleFonts.sora(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: theme.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            isPerm
                                                ? 'Please enable camera permission in settings to scan barcodes.'
                                                : 'Tap restart to initialize the camera preview.',
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.inter(fontSize: 12, color: theme.textSecondary),
                                          ),
                                          const SizedBox(height: 16),
                                          PressScale(
                                              scale: 0.97,
                                              child: ElevatedButton.icon(
                                                onPressed: () async {
                                                  if (isPerm) {
                                                    await openAppSettings();
                                                  } else {
                                                    await _controller.start();
                                                  }
                                                },
                                                icon: Icon(isPerm ? Icons.settings : Icons.refresh_rounded, size: 18),
                                                label: Text(isPerm ? 'Open App Settings' : 'Restart Camera'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: theme.primary,
                                                  foregroundColor: Colors.white,
                                                  shape:
                                                      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                                ),
                                              )),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                              onDetect: (capture) {
                                if (_detected) return;
                                for (final barcode in capture.barcodes) {
                                  final rawValue = barcode.rawValue ?? barcode.displayValue;
                                  if (rawValue != null && rawValue.trim().isNotEmpty) {
                                    _detected = true;
                                    widget.onDetected(rawValue.trim());
                                    break;
                                  }
                                }
                              },
                            ),

                            // Viewfinder Corner Brackets (matching Camera Scanner)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ScannerReticlePainter(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  cornerLength: 20,
                                  strokeWidth: 2.5,
                                ),
                              ),
                            ),

                            // Floating Scanner Chip (Top-Left, matching AI Camera Scanner)
                            Positioned(
                              top: 16,
                              left: 16,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedBuilder(
                                      animation: _pulseAnim,
                                      builder: (_, __) => Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981),
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF10B981).withValues(alpha: _pulseAnim.value),
                                              blurRadius: 6,
                                              spreadRadius: 2,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'BARCODE SCANNER',
                                      style: GoogleFonts.sora(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.8,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Aiming reticle overlay with animated green laser scanline
                            Center(
                              child: SizedBox(
                                width: 250,
                                height: 140,
                                child: Stack(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: const Color(0xFF10B981).withValues(alpha: 0.85),
                                          width: 2,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                        color: Colors.black.withValues(alpha: 0.12),
                                      ),
                                    ),
                                    AnimatedBuilder(
                                      animation: _laserController,
                                      builder: (context, _) {
                                        final scanY = 12.0 + (116.0 * _laserController.value);
                                        return Positioned(
                                          top: scanY,
                                          left: 10,
                                          right: 10,
                                          child: Container(
                                            height: 2.5,
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [
                                                  Colors.transparent,
                                                  Color(0xFF10B981),
                                                  Colors.white,
                                                  Color(0xFF10B981),
                                                  Colors.transparent,
                                                ],
                                                stops: [0.0, 0.25, 0.5, 0.75, 1.0],
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: const Color(0xFF10B981).withValues(alpha: 0.85),
                                                  blurRadius: 8,
                                                  spreadRadius: 2,
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Bottom hint
                            Positioned(
                              bottom: 20,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.18),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.center_focus_strong_rounded,
                                        size: 14,
                                        color: Color(0xFF10B981),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Align barcode inside the frame',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ——— Extracted: Daily Performance Rings —————————————————————————

class _MacroRingsSection extends StatelessWidget {
  final double caloriesConsumed;
  final double caloriesTarget;
  final double proteinConsumed;
  final double proteinTarget;
  final double carbsConsumed;
  final double carbsTarget;
  final double fatsConsumed;
  final double fatsTarget;
  final VoidCallback onTap;

  const _MacroRingsSection({
    required this.caloriesConsumed,
    required this.caloriesTarget,
    required this.proteinConsumed,
    required this.proteinTarget,
    required this.carbsConsumed,
    required this.carbsTarget,
    required this.fatsConsumed,
    required this.fatsTarget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final calProgress = caloriesTarget > 0 ? (caloriesConsumed / caloriesTarget).clamp(0.0, 1.0) : 0.0;
    final calRemaining = (caloriesTarget - caloriesConsumed).round();
    final remainingText = calRemaining >= 0 ? '$calRemaining kcal left' : '${-calRemaining} kcal over';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: theme.primary.withValues(alpha: 0.06),
        highlightColor: theme.primary.withValues(alpha: 0.03),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.borderMid.withValues(alpha: 0.6)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Column(
            children: [
              // Header Row with Title and Signature Cyan Streak Badge
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(
                        'Daily Performance',
                        style: GoogleFonts.sora(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Tooltip(
                        message: 'Tap to log manually',
                        child: Icon(
                          Icons.edit_note_rounded,
                          size: 17,
                          color: AppColors.cyan,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.cyan.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.local_fire_department_rounded, size: 14, color: AppColors.cyan),
                        const SizedBox(width: 4),
                        Text(
                          '${caloriesTarget > 0 ? ((caloriesConsumed / caloriesTarget) * 100).round() : 0}% Target',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.cyan,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // â”€â”€ 1. DOMINANT PRIMARY CALORIE LINEAR BAR â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
              Text(
                '${caloriesConsumed.round()}',
                style: GoogleFonts.sora(
                  fontSize: 40,
                  fontWeight: FontWeight.bold,
                  color: theme.textPrimary,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                remainingText,
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: calProgress),
                duration: const Duration(milliseconds: 1400),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: v,
                    minHeight: 10,
                    backgroundColor: AppColors.primaryAccent.withValues(alpha: 0.2),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryAccent),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Goal: ${caloriesTarget.round()} kcal',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _MacroChip(
                      label: 'Protein',
                      consumed: proteinConsumed,
                      target: proteinTarget,
                      color: AppColors.protein,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MacroChip(
                      label: 'Carbs',
                      consumed: carbsConsumed,
                      target: carbsTarget,
                      color: AppColors.carbs,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MacroChip(
                      label: 'Fats',
                      consumed: fatsConsumed,
                      target: fatsTarget,
                      color: AppColors.fats,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderMid.withValues(alpha: 0.5)),
                ),
                child: Material(
                  color: theme.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    onTap: () => Navigator.of(context).pushNamed('/nutrition/progress'),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.bar_chart_rounded, size: 16, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'View progress',
                                  style: GoogleFonts.sora(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: theme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '7-day trend, averages & goal history',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroChip extends StatelessWidget {
  final String label;
  final double consumed;
  final double target;
  final Color color;

  const _MacroChip({
    required this.label,
    required this.consumed,
    required this.target,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final pct = target > 0 ? (consumed / target).clamp(0.0, 1.0) : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: GoogleFonts.sora(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              Text(
                '${(pct * 100).round()}%',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: theme.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 4,
              backgroundColor: color.withValues(alpha: 0.2),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${consumed.round()} / ${target.round()}g',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: theme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// â”€â”€ Senior Flutter: Cal AI Smart Scanner Hero â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _SmartScannerSection extends StatelessWidget {
  final AiUsageQuota? quota;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onBarcode;

  const _SmartScannerSection({
    super.key,
    this.quota,
    required this.onCamera,
    required this.onGallery,
    required this.onBarcode,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final bool isPremium = quota?.isPremium ?? false;
    final int cameraUsage = quota?.cameraUsage ?? 0;
    final int cameraLimit = quota?.cameraLimit ?? 2;
    final int galleryUsage = quota?.galleryUsage ?? 0;
    final int galleryLimit = quota?.galleryLimit ?? 2;
    final int barcodeUsage = quota?.barcodeUsage ?? 0;
    final int barcodeLimit = quota?.barcodeLimit ?? 2;

    final cameraSubtitle = isPremium ? 'Camera · Unlimited' : 'Camera · $cameraUsage/$cameraLimit today';
    final gallerySubtitle = isPremium ? 'Gallery · Unlimited' : 'Gallery · $galleryUsage/$galleryLimit today';
    final barcodeSubtitle = isPremium ? 'Instant nutrition · Unlimited' : 'Barcode · $barcodeUsage/$barcodeLimit today';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Two square/equal-sized gradient tiles side by side
        Row(
          children: [
            // Snap Meal Tile
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onCamera,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: theme.snapMealGradient,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.cyan.withValues(alpha: 0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: context.auraTheme.card.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 18),
                        ),
                        const Spacer(),
                        Text(
                          'Snap meal',
                          style: GoogleFonts.sora(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cameraSubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Upload Screenshot Tile
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onGallery,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: theme.uploadScreenshotGradient,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: context.auraTheme.card.withValues(alpha: 0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: context.auraTheme.card.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.photo_library_outlined, color: Colors.white, size: 18),
                        ),
                        const Spacer(),
                        Text(
                          'Upload screenshot',
                          style: GoogleFonts.sora(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          gallerySubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 2. Scan Barcode Gradient Row
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onBarcode,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: theme.scanBarcodeGradient,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: context.auraTheme.card.withValues(alpha: 0.15)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: context.auraTheme.card.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 19),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Scan barcode',
                          style: GoogleFonts.sora(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          barcodeSubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// â”€â”€ Senior Flutter: MyFitnessPal Categorized Food Diary â”€â”€â”€â”€â”€â”€

class _FeedSection extends StatelessWidget {
  final List<MealEntry> logs;
  final VoidCallback onSnap;
  final void Function(MealEntry) onEdit;
  final void Function(MealEntry, int) onDelete;

  const _FeedSection({
    required this.logs,
    required this.onSnap,
    required this.onEdit,
    required this.onDelete,
  });

  Map<String, List<MealEntry>> _categorizeLogs() {
    final Map<String, List<MealEntry>> categorized = {
      'Breakfast': [],
      'Lunch': [],
      'Dinner': [],
      'Snacks': [],
    };

    for (var log in logs) {
      final hour = log.createdAt.hour;
      if (hour >= 5 && hour < 11) {
        categorized['Breakfast']!.add(log);
      } else if (hour >= 11 && hour < 16) {
        categorized['Lunch']!.add(log);
      } else if (hour >= 16 && hour < 22) {
        categorized['Dinner']!.add(log);
      } else {
        categorized['Snacks']!.add(log);
      }
    }
    return categorized;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final categorized = _categorizeLogs();
    final categories = ['Breakfast', 'Lunch', 'Dinner', 'Snacks'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      "Daily Food Diary",
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.sora(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      '${logs.length} logged',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cyan,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (logs.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            decoration: BoxDecoration(
              color: theme.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.restaurant_rounded,
                    color: theme.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'No meals logged yet today',
                  style: GoogleFonts.sora(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Snap a photo or scan barcode to log your breakfast, lunch, or dinner.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: theme.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: [
              for (var cat in categories)
                if (categorized[cat]!.isNotEmpty) ...[
                  _MealCategorySlotCard(
                    categoryTitle: cat,
                    categoryLogs: categorized[cat]!,
                    onSnap: onSnap,
                    onEdit: onEdit,
                    onDelete: (meal) {
                      final idx = logs.indexOf(meal);
                      if (idx >= 0) onDelete(meal, idx);
                    },
                  ),
                  const SizedBox(height: 14),
                ],
            ],
          ),
      ],
    );
  }
}

class _MealCategorySlotCard extends StatelessWidget {
  final String categoryTitle;
  final List<MealEntry> categoryLogs;
  final VoidCallback onSnap;
  final void Function(MealEntry) onEdit;
  final void Function(MealEntry) onDelete;

  const _MealCategorySlotCard({
    required this.categoryTitle,
    required this.categoryLogs,
    required this.onSnap,
    required this.onEdit,
    required this.onDelete,
  });

  IconData _getCategoryIcon() {
    switch (categoryTitle) {
      case 'Breakfast':
        return Icons.free_breakfast_outlined;
      case 'Lunch':
        return Icons.lunch_dining_outlined;
      case 'Dinner':
        return Icons.dinner_dining_outlined;
      default:
        return Icons.cookie_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final totalCalories = categoryLogs.fold<double>(0, (sum, item) => sum + item.calories).round();

    return Container(
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Slot Header Row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(_getCategoryIcon(), color: theme.primary, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      categoryTitle,
                      style: GoogleFonts.sora(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: theme.textPrimary,
                      ),
                    ),
                  ],
                ),
                Text(
                  '$totalCalories kcal',
                  style: GoogleFonts.sora(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: totalCalories > 0 ? theme.primary : theme.textMuted,
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.border),

          // Logged Food Item Rows
          if (categoryLogs.isNotEmpty) ...[
            for (var meal in categoryLogs) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meal.foodName,
                            style: GoogleFonts.sora(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                '${meal.calories.round()} kcal',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: theme.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'P: ${meal.protein.round()}g Â· C: ${meal.carbs.round()}g Â· F: ${meal.fat.round()}g',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: theme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      color: theme.textSecondary,
                      onPressed: () => onEdit(meal),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 16),
                      color: AppColors.danger,
                      onPressed: () => onDelete(meal),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
            ],
          ],

          // Quick + Add Food Button
          InkWell(
            onTap: onSnap,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_rounded, size: 16, color: AppColors.cyan),
                  const SizedBox(width: 4),
                  Text(
                    'ADD FOOD',
                    style: GoogleFonts.sora(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: AppColors.cyan,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// â”€â”€ Extracted: Single Meal Log Card â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _MealLogCard extends StatelessWidget {
  final MealEntry meal;
  final int index;
  final void Function(MealEntry) onEdit;
  final void Function(MealEntry, int) onDelete;

  const _MealLogCard({
    super.key,
    required this.meal,
    required this.index,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final mealTime = DateFormat('h:mm a').format(meal.createdAt.toLocal());
    final hasSevere = meal.warnings.any((w) => w.isSevere);
    final hasWarn = meal.warnings.isNotEmpty;
    Color borderColor = DashboardThemeColors.trackBg;
    if (hasSevere) {
      borderColor = DashboardThemeColors.accentRed;
    } else if (hasWarn) {
      borderColor = DashboardThemeColors.accentAmber;
    } else if (meal.isHighlyNutritious) {
      borderColor = DashboardThemeColors.accentEmerald;
    }

    return Dismissible(
      key: ValueKey('dismiss_${meal.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onDelete(meal, index);
        return false;
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: DashboardThemeColors.accentRed.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: DashboardThemeColors.accentRed.withValues(alpha: 0.3)),
        ),
        child: const Icon(
          Icons.delete_sweep_outlined,
          color: DashboardThemeColors.accentRed,
          size: 26,
        ),
      ),
      child: GestureDetector(
        onTap: () => onEdit(meal),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: DashboardThemeColors.cardBackground,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: borderColor,
              width: hasWarn || meal.isHighlyNutritious ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasWarn)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: (hasSevere ? DashboardThemeColors.accentRed : DashboardThemeColors.accentAmber)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (hasSevere ? DashboardThemeColors.accentRed : DashboardThemeColors.accentAmber)
                          .withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(children: [
                    Icon(
                      hasSevere ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
                      color: hasSevere ? DashboardThemeColors.accentRed : DashboardThemeColors.accentAmber,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        meal.warnings.map((w) => w.warningText).join(', '),
                        style: GoogleFonts.inter(
                          color: hasSevere ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ]),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DashboardThemeColors.background,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      meal.source == 'image' ? Icons.camera_alt_outlined : Icons.restaurant_outlined,
                      color: meal.isHighlyNutritious
                          ? DashboardThemeColors.accentEmerald
                          : (hasSevere ? DashboardThemeColors.accentRed : DashboardThemeColors.accentLime),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Text(
                            meal.restaurantName.toUpperCase(),
                            style: GoogleFonts.sora(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: DashboardThemeColors.accentEmerald,
                              letterSpacing: 1.0,
                            ),
                          ),
                          if (meal.isHighlyNutritious) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: DashboardThemeColors.accentEmerald.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'ðŸŒ¿ NUTRITIOUS',
                                style: GoogleFonts.inter(
                                  fontSize: 8,
                                  fontWeight: FontWeight.bold,
                                  color: DashboardThemeColors.accentEmerald,
                                ),
                              ),
                            ),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          meal.foodName,
                          style: GoogleFonts.sora(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: DashboardThemeColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          mealTime,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: DashboardThemeColors.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: DashboardThemeColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: DashboardThemeColors.trackBg),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                            '${meal.calories.round()}',
                            style: GoogleFonts.sora(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: DashboardThemeColors.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Text(
                            'kcal',
                            style: GoogleFonts.inter(
                              fontSize: 9,
                              color: DashboardThemeColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.edit_outlined, size: 11, color: DashboardThemeColors.textMuted),
                          const SizedBox(width: 3),
                          Text(
                            'Edit',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              color: DashboardThemeColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _macroLabel('Protein', '${meal.protein.round()}g', DashboardThemeColors.accentEmerald),
                  _macroLabel('Carbs', '${meal.carbs.round()}g', DashboardThemeColors.accentBlue),
                  _macroLabel('Fats', '${meal.fat.round()}g', DashboardThemeColors.accentRed),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _macroLabel(String label, String value, Color color) {
    return Row(children: [
      Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(
        '$label: ',
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: DashboardThemeColors.textSecondary,
        ),
      ),
      Text(
        value,
        style: GoogleFonts.sora(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: DashboardThemeColors.textPrimary,
        ),
      ),
    ]);
  }
}

// â”€â”€ Manual Meal Service (Dio POST/PUT/DELETE to /meals & /food-logs) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class ManualMealService {
  static const Duration _timeout = Duration(seconds: 20);
  late final Dio _dio;

  ManualMealService() {
    const secureStorage = FlutterSecureStorage();
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.apiV1,
        connectTimeout: _timeout,
        receiveTimeout: _timeout,
        headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
      ),
    );
    // Inject JWT on every request â€” same pattern as LocalLlamaService
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await secureStorage.read(key: AppConstants.tokenKey);
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
      ),
    );
  }

  // â”€â”€ Create â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> postManualLog({
    required String mealName,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
  }) async {
    await _dio.post<dynamic>(
      '/meals/manual',
      data: {
        'mealName': mealName.isEmpty ? 'Manual Entry' : mealName,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fats': fats,
        'loggedAt': DateTime.now().toIso8601String(),
      },
    );
  }

  // â”€â”€ Update MealLog (manual / ai scan) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> updateMealLog(
    String id, {
    required String mealName,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
  }) async {
    await _dio.put<dynamic>(
      '/meals/$id',
      data: {
        'mealName': mealName.isEmpty ? 'Manual Entry' : mealName,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fats': fats,
      },
    );
  }

  // â”€â”€ Update FoodLog (db-search entries â€” servings only) â”€â”€â”€â”€

  Future<void> updateFoodLog(String id, {required double servings}) async {
    await _dio.put<dynamic>('/food-logs/$id', data: {'servings': servings});
  }

  // â”€â”€ Delete â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> deleteMealLog(String id) async {
    await _dio.delete<dynamic>('/meals/$id');
  }

  Future<void> deleteFoodLog(String id) async {
    await _dio.delete<dynamic>('/food-logs/$id');
  }

  // AI estimate from a typed meal description (does NOT save).
  // Returns a map with mealName, calories, protein, carbs, fats.
  Future<Map<String, dynamic>> estimateFromText(String description) async {
    final resp = await _dio.post<dynamic>(
      '/meals/estimate-text',
      data: {'description': description},
      options: Options(receiveTimeout: const Duration(seconds: 60)),
    );
    final body = resp.data;
    if (body is Map && body['success'] == true && body['data'] is Map) {
      return Map<String, dynamic>.from(body['data'] as Map);
    }
    throw Exception('Could not calculate this meal.');
  }
}

// â”€â”€ Manual Log Bottom Sheet Widget â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _ManualLogSheet extends StatefulWidget {
  final void Function(MealEntry entry) onSaved;
  final ManualMealService service;
  final void Function(String) onError;
  final MealEntry? initialEntry; // non-null â†’ edit mode

  const _ManualLogSheet({
    required this.onSaved,
    required this.service,
    required this.onError,
    this.initialEntry,
  });

  @override
  State<_ManualLogSheet> createState() => _ManualLogSheetState();
}

class _ManualLogSheetState extends State<_ManualLogSheet> {
  final _formKey = GlobalKey<FormState>();
  final _mealNameCtrl = TextEditingController();
  final _caloriesCtrl = TextEditingController();
  final _proteinCtrl = TextEditingController();
  final _carbsCtrl = TextEditingController();
  final _fatsCtrl = TextEditingController();
  String _selectedCategory = 'Breakfast';
  bool _isSaving = false;
  bool _isCalculating = false;
  bool get _isEdit => widget.initialEntry != null;

  @override
  void initState() {
    super.initState();
    final e = widget.initialEntry;
    if (e != null) {
      _mealNameCtrl.text = e.foodName;
      _caloriesCtrl.text = e.calories.round().toString();
      _proteinCtrl.text = e.protein.round().toString();
      _carbsCtrl.text = e.carbs.round().toString();
      _fatsCtrl.text = e.fat.round().toString();
      _selectedCategory = e.mealCategory ?? MealCategoryHelper.detectCategory(e.foodName, e.createdAt);
    } else {
      _selectedCategory = MealCategoryHelper.detectCategory('', DateTime.now());
    }
  }

  @override
  void dispose() {
    _mealNameCtrl.dispose();
    _caloriesCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatsCtrl.dispose();
    super.dispose();
  }

  Future<void> _calculateWithAi() async {
    final description = _mealNameCtrl.text.trim();
    if (description.length < 2) {
      widget.onError('Type what you ate first, e.g. "2 eggs, toast and a latte".');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _isCalculating = true);
    try {
      final data = await widget.service.estimateFromText(description);
      AnalyticsService.instance.scanCompleted(
        source: 'text',
        calories: ((data['calories'] as num?) ?? 0).round(),
      );
      if (!mounted) return;
      String fmt(dynamic v) => ((v as num?) ?? 0).round().toString();
      setState(() {
        _caloriesCtrl.text = fmt(data['calories']);
        _proteinCtrl.text = fmt(data['protein']);
        _carbsCtrl.text = fmt(data['carbs']);
        _fatsCtrl.text = fmt(data['fats']);
        _isCalculating = false;
      });
      _formKey.currentState?.validate();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCalculating = false);
      if (e is DioException && e.response?.statusCode == 402) {
        AnalyticsService.instance.scanLimitHit(source: 'text');
        PurchaseService.instance.presentPaywall(context, trigger: 'scan_limit');
        return;
      }
      widget.onError(AppErrorHandler.getUserMessage(
        e,
        'Could not calculate this meal. Please try again or enter macros manually.',
      ));
    }
  }

  Future<void> _handleSave() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);

    final calories = double.parse(_caloriesCtrl.text.trim());
    final protein = double.parse(_proteinCtrl.text.trim());
    final carbs = double.parse(_carbsCtrl.text.trim());
    final fats = double.parse(_fatsCtrl.text.trim());
    final name = _mealNameCtrl.text.trim();

    if (_isEdit) {
      final orig = widget.initialEntry!;
      try {
        if (orig.source == 'food_db') {
          await widget.service.updateFoodLog(orig.id, servings: 1.0);
        } else {
          await widget.service.updateMealLog(
            orig.id,
            mealName: name.isEmpty ? orig.foodName : name,
            calories: calories,
            protein: protein,
            carbs: carbs,
            fats: fats,
          );
        }

        final updatedEntry = MealEntry(
          id: orig.id,
          foodName: name.isEmpty ? orig.foodName : name,
          restaurantName: orig.restaurantName,
          protein: protein,
          carbs: carbs,
          fat: fats,
          calories: calories,
          warnings: orig.warnings,
          isHighlyNutritious: protein > 25 && calories < 400,
          createdAt: orig.createdAt,
          source: orig.source,
          imagePath: orig.imagePath,
          ingredientsBreakdown: orig.ingredientsBreakdown,
          mealCategory: _selectedCategory,
        );

        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('meal_cat_${orig.id}', _selectedCategory);
          if (updatedEntry.foodName.isNotEmpty) {
            await prefs.setString('meal_cat_${updatedEntry.foodName.toLowerCase().trim()}', _selectedCategory);
          }
        } catch (_) {}

        if (!mounted) return;
        Navigator.of(context).pop();
        widget.onSaved(updatedEntry);
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        widget.onError(AppErrorHandler.getUserMessage(e, 'Could not save meal changes. Please try again.'));
      }
    } else {
      try {
        await widget.service.postManualLog(
          mealName: name,
          calories: calories,
          protein: protein,
          carbs: carbs,
          fats: fats,
        );

        final entry = MealEntry(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          foodName: name.isEmpty ? 'Manual Entry' : name,
          restaurantName: 'Manual Log',
          protein: protein,
          carbs: carbs,
          fat: fats,
          calories: calories,
          warnings: const [],
          isHighlyNutritious: protein > 25 && calories < 400,
          createdAt: DateTime.now(),
          source: 'manual',
          mealCategory: _selectedCategory,
          ingredientsBreakdown: const [],
        );

        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('meal_cat_${entry.id}', _selectedCategory);
          if (entry.foodName.isNotEmpty) {
            await prefs.setString('meal_cat_${entry.foodName.toLowerCase().trim()}', _selectedCategory);
          }
        } catch (_) {}

        if (!mounted) return;
        Navigator.of(context).pop();
        widget.onSaved(entry);
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        widget.onError(AppErrorHandler.getUserMessage(e, 'Could not log meal. Please try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final bottomPadding = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomPadding),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Sheet handle ──────────────────────────────────────
            Center(
              child: Container(
                width: 44,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: theme.borderMid,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),

            // ── Title & Close Button ──────────────────────────────
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _isEdit ? Icons.edit_rounded : Icons.edit_note_rounded,
                    color: theme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEdit ? 'Edit Meal' : 'Manual Macro Log',
                        style: GoogleFonts.sora(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isEdit
                            ? 'Update macros for this entry'
                            : 'Describe your meal & let AI calculate, or enter macros',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Close',
                ),
              ],
            ),

            const SizedBox(height: 22),

            // ── Meal name ─────────────────────────────────────────
            _MacroField(
              controller: _mealNameCtrl,
              label: 'Meal Name',
              hint: 'e.g. 2 eggs, toast with butter & a latte',
              unit: '',
              icon: Icons.restaurant_menu_rounded,
              iconColor: theme.primary,
              isOptional: true,
              validator: null,
              theme: theme,
            ),

            const SizedBox(height: 10),

            // ── AI Calculate button (fills macros from the meal text) ──
            SizedBox(
              width: double.infinity,
              child: PressScale(
                  scale: 0.97,
                  child: OutlinedButton.icon(
                    onPressed: (_isCalculating || _isSaving) ? null : _calculateWithAi,
                    icon: _isCalculating
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: theme.primary),
                          )
                        : Icon(Icons.auto_awesome_rounded, size: 18, color: theme.primary),
                    label: Text(
                      _isCalculating ? 'Calculating...' : 'Calculate with AI',
                      style: GoogleFonts.sora(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: theme.primary,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: BorderSide(color: theme.primary.withValues(alpha: 0.5)),
                      backgroundColor: theme.primary.withValues(alpha: 0.06),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  )),
            ),
            const SizedBox(height: 4),
            Text(
              'Just type the meal and tap Calculate. You can still edit the numbers below.',
              style: GoogleFonts.inter(fontSize: 11, color: theme.textSecondary),
            ),

            const SizedBox(height: 12),
            const SizedBox(height: 14),

            // ── Meal Category Selector ────────────────────────────
            Text(
              'MEAL TYPE',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  {'label': 'Breakfast', 'icon': '🥐'},
                  {'label': 'Lunch', 'icon': '🥗'},
                  {'label': 'Dinner', 'icon': '🍲'},
                  {'label': 'Snack', 'icon': '🍎'},
                ].map((cat) {
                  final catLabel = cat['label']!;
                  final isSel = _selectedCategory.toLowerCase() == catLabel.toLowerCase();
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: isSel,
                      showCheckmark: false,
                      avatar: Text(cat['icon']!, style: const TextStyle(fontSize: 14)),
                      label: Text(
                        catLabel,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                          color: isSel ? Colors.white : theme.textPrimary,
                        ),
                      ),
                      selectedColor: theme.primary,
                      backgroundColor: theme.card,
                      side: BorderSide(
                        color: isSel ? theme.primary : theme.borderMid,
                      ),
                      onSelected: (val) {
                        if (val) setState(() => _selectedCategory = catLabel);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 14),

            // ── Macro fields in 2×2 grid ──────────────────────────
            Row(
              children: [
                Expanded(
                  child: _MacroField(
                    controller: _caloriesCtrl,
                    label: 'Calories',
                    hint: '0',
                    unit: 'kcal',
                    icon: Icons.local_fire_department_rounded,
                    iconColor: AppColors.success,
                    validator: _numValidator,
                    theme: theme,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MacroField(
                    controller: _proteinCtrl,
                    label: 'Protein',
                    hint: '0',
                    unit: 'g',
                    icon: Icons.fitness_center_rounded,
                    iconColor: AppColors.protein,
                    validator: _numValidator,
                    theme: theme,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: _MacroField(
                    controller: _carbsCtrl,
                    label: 'Carbs',
                    hint: '0',
                    unit: 'g',
                    icon: Icons.grain_rounded,
                    iconColor: AppColors.carbs,
                    validator: _numValidator,
                    theme: theme,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MacroField(
                    controller: _fatsCtrl,
                    label: 'Fats',
                    hint: '0',
                    unit: 'g',
                    icon: Icons.opacity_rounded,
                    iconColor: AppColors.fats,
                    validator: _numValidator,
                    theme: theme,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // ── Save button ───────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _handleSave,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(_isEdit ? Icons.check_circle_rounded : Icons.add_rounded, size: 20),
                    label: Text(
                      _isSaving ? 'Saving...' : (_isEdit ? 'Save Changes' : 'Save Log'),
                      style: GoogleFonts.sora(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: theme.primary.withValues(alpha: 0.5),
                      disabledForegroundColor: Colors.white70,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  )),
            ),
          ],
        ),
      ),
    );
  }

  String? _numValidator(String? value) {
    if (value == null || value.trim().isEmpty) return 'Required';
    final n = double.tryParse(value.trim());
    if (n == null) return 'Enter a number';
    if (n < 0) return 'Must be ≥ 0';
    return null;
  }
}

// ── Reusable Macro Input Field ──────────────────────────────────────────

class _MacroField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final String unit;
  final IconData icon;
  final Color? iconColor;
  final bool isOptional;
  final String? Function(String?)? validator;
  final AuraThemeExtension theme;

  const _MacroField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.unit,
    required this.icon,
    this.iconColor,
    this.isOptional = false,
    this.validator,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: isOptional ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
      validator: isOptional ? null : validator,
      style: GoogleFonts.sora(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: theme.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label + (isOptional ? ' (optional)' : ''),
        hintText: hint,
        suffixText: unit.isEmpty ? null : unit,
        prefixIcon: Icon(
          icon,
          size: 18,
          color: iconColor ?? theme.textSecondary,
        ),
        labelStyle: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: theme.textSecondary,
        ),
        hintStyle: GoogleFonts.sora(
          fontSize: 13,
          color: theme.textMuted.withValues(alpha: 0.6),
        ),
        suffixStyle: GoogleFonts.inter(
          fontSize: 12,
          color: theme.textSecondary,
          fontWeight: FontWeight.w600,
        ),
        filled: true,
        fillColor: theme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: theme.primary,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: AppColors.error,
            width: 1.5,
          ),
        ),
        errorStyle: GoogleFonts.inter(
          fontSize: 10,
          color: AppColors.error,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }
}

// â”€â”€ Custom Circular Progress Painter (preserved) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class CustomCircularProgressPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  CustomCircularProgressPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (size.width - strokeWidth) / 2;
    final center = Offset(size.width / 2, size.height / 2);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -3.1415926535 / 2,
      2 * 3.1415926535 * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomCircularProgressPainter old) =>
      old.progress != progress || old.color != color || old.trackColor != trackColor || old.strokeWidth != strokeWidth;
}

class _BarcodeNamePromptSheet extends StatefulWidget {
  final String barcode;
  final BarcodeService service;

  const _BarcodeNamePromptSheet({
    required this.barcode,
    required this.service,
  });

  @override
  State<_BarcodeNamePromptSheet> createState() => _BarcodeNamePromptSheetState();
}

class _BarcodeNamePromptSheetState extends State<_BarcodeNamePromptSheet> {
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isEstimating = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isEstimating) return;
    setState(() => _isEstimating = true);

    try {
      final product = await widget.service.estimateBarcode(
        barcode: widget.barcode,
        productName: _nameController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(product);
    } catch (e) {
      if (mounted) {
        setState(() => _isEstimating = false);
        final cleanMsg = AppErrorHandler.getUserMessage(e, 'Could not estimate nutrition. Please try again.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1F1F1F),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            content: Text(
              cleanMsg,
              style: GoogleFonts.inter(fontSize: 12, color: Colors.white),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;

    return Container(
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.borderMid,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.auto_awesome, color: theme.primary, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Product Not Found',
                        style: GoogleFonts.sora(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                      Text(
                        'Enter product name for AI nutrition estimation',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _nameController,
              autofocus: true,
              style: GoogleFonts.inter(color: theme.textPrimary),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Please enter a product name';
                return null;
              },
              decoration: InputDecoration(
                hintText: 'e.g. Greek Yogurt 200g',
                hintStyle: GoogleFonts.inter(color: theme.textMuted),
                filled: true,
                fillColor: theme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.primary, width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton(
                    onPressed: _isEstimating ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                    child: _isEstimating
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text(
                            'Estimate Nutrition with AI',
                            style: GoogleFonts.sora(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                  )),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// REDESIGNED TIMELINE DASHBOARD WIDGETS
// ══════════════════════════════════════════════════════════════

class _TimelineDashboardHeader extends StatelessWidget {
  final VoidCallback onCameraTap;
  const _TimelineDashboardHeader({required this.onCameraTap});

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('EEEE, d MMM').format(DateTime.now()).toUpperCase();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dateStr,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.auraTheme.textSecondary,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Your meals',
              style: GoogleFonts.sora(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        GestureDetector(
          onTap: onCameraTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.auraTheme.textPrimary,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x20312B27),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: const Center(
              child: Icon(
                Icons.camera_alt_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DailySummaryBanner extends StatelessWidget {
  final double caloriesConsumed;
  final double caloriesTarget;
  final double proteinConsumed;
  final double proteinTarget;
  final double carbsConsumed;
  final double carbsTarget;
  final double fatsConsumed;
  final double fatsTarget;
  final String dietPlanLabel;
  final VoidCallback? onNutrientsTap;
  final VoidCallback? onDietPlanTap;

  const _DailySummaryBanner({
    required this.caloriesConsumed,
    required this.caloriesTarget,
    this.proteinConsumed = 0.0,
    this.proteinTarget = 150.0,
    this.carbsConsumed = 0.0,
    this.carbsTarget = 200.0,
    this.fatsConsumed = 0.0,
    this.fatsTarget = 65.0,
    this.dietPlanLabel = 'Balanced',
    this.onNutrientsTap,
    this.onDietPlanTap,
  });

  Widget _buildMacroPill({
    required String label,
    required double consumed,
    required double target,
    required Color color,
  }) {
    final double safeTarget = target > 0 ? target : 1.0;
    final double progress = (consumed / safeTarget).clamp(0.0, 1.0);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${consumed.round()}/${target.round()}g',
            style: GoogleFonts.sora(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: AppColors.border,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double target = caloriesTarget > 0 ? caloriesTarget : 2000.0;
    final int percent = ((caloriesConsumed / target) * 100).clamp(0, 100).round();
    final formatter = NumberFormat('#,###');
    final String consumedStr = formatter.format(caloriesConsumed.round());
    final String targetStr = formatter.format(target.round());

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.auraTheme.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -20,
            top: -20,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.auraTheme.card.withOpacity(0.35),
                  width: 18,
                ),
              ),
            ),
          ),
          Positioned(
            right: 40,
            bottom: -30,
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.auraTheme.card.withOpacity(0.25),
                  width: 14,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'DAILY SUMMARY',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: context.auraTheme.textSecondary,
                                  letterSpacing: 1.0,
                                ),
                              ),
                              if (onDietPlanTap != null) ...[
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: onDietPlanTap,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                    decoration: BoxDecoration(
                                      color: context.auraTheme.primary,
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x18312B27),
                                          blurRadius: 6,
                                          offset: Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.tune_rounded,
                                          size: 11,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$dietPlanLabel Plan',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 13,
                                          color: Colors.white,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            caloriesConsumed > 0 ? 'Fueling your\nmomentum.' : 'A good day\nstarts here.',
                            style: GoogleFonts.sora(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: context.auraTheme.textPrimary,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: onDietPlanTap,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$consumedStr of $targetStr kcal logged',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                if (onDietPlanTap != null) ...[
                                  const SizedBox(width: 5),
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 13,
                                    color: context.auraTheme.primary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: context.auraTheme.card,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x10312B27),
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          '$percent%',
                          style: GoogleFonts.sora(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // ── 3-Macro Progress Row ──
                GestureDetector(
                  onTap: onNutrientsTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: context.auraTheme.card.withOpacity(0.85),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: context.auraTheme.card.withOpacity(0.9), width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: context.auraTheme.textPrimary.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        _buildMacroPill(
                          label: 'Protein',
                          consumed: proteinConsumed,
                          target: proteinTarget,
                          color: const Color(0xFF2563EB),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          width: 1,
                          height: 28,
                          color: context.auraTheme.border,
                        ),
                        _buildMacroPill(
                          label: 'Carbs',
                          consumed: carbsConsumed,
                          target: carbsTarget,
                          color: const Color(0xFFD97706),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          width: 1,
                          height: 28,
                          color: context.auraTheme.border,
                        ),
                        _buildMacroPill(
                          label: 'Fats',
                          consumed: fatsConsumed,
                          target: fatsTarget,
                          color: const Color(0xFFCF6132),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MealTimelineTile extends StatelessWidget {
  final MealEntry meal;
  final bool isLast;
  final VoidCallback onTap;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;

  const _MealTimelineTile({
    super.key,
    required this.meal,
    required this.isLast,
    required this.onTap,
    this.isFavorite = false,
    this.onToggleFavorite,
  });

  String _getMealCategory(DateTime time) {
    if (meal.mealCategory != null && meal.mealCategory!.isNotEmpty) {
      return meal.mealCategory!;
    }
    return MealCategoryHelper.detectCategory(meal.foodName, time);
  }

  @override
  Widget build(BuildContext context) {
    final category = _getMealCategory(meal.createdAt);
    final timeStr = DateFormat('HH:mm').format(meal.createdAt);
    final calStr = '${meal.calories.round()} kcal';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!isLast)
                  Positioned(
                    top: 24,
                    bottom: 0,
                    left: 15,
                    child: Container(
                      width: 2,
                      color: context.auraTheme.border,
                    ),
                  ),
                Positioned(
                  top: 24,
                  left: 9,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: context.auraTheme.textPrimary,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.auraTheme.card,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        _buildMealThumbnail(meal.imagePath),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    category,
                                    style: GoogleFonts.sora(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: context.auraTheme.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.access_time_rounded,
                                        size: 12,
                                        color: context.auraTheme.textSecondary,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        timeStr,
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: context.auraTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                meal.foodName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: context.auraTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Text(
                                    '🔥 $calStr',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFE07A5F),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (onToggleFavorite != null)
                          IconButton(
                            tooltip: isFavorite ? 'Remove from favorites' : 'Save to favorites',
                            visualDensity: VisualDensity.compact,
                            onPressed: onToggleFavorite,
                            icon: Icon(
                              isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                              color: isFavorite ? context.auraTheme.carbs : context.auraTheme.textSecondary,
                              size: 22,
                            ),
                          )
                        else
                          Icon(
                            Icons.chevron_right_rounded,
                            color: context.auraTheme.border,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMealThumbnail(String? imagePath) {
    if (imagePath != null && imagePath.trim().isNotEmpty) {
      if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.network(
            imagePath,
            width: 60,
            height: 60,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _buildPlaceholderEmoji(),
          ),
        );
      } else {
        final file = File(imagePath);
        if (file.existsSync()) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.file(
              file,
              width: 60,
              height: 60,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => _buildPlaceholderEmoji(),
            ),
          );
        }
      }
    }
    return _buildPlaceholderEmoji();
  }

  Widget _buildPlaceholderEmoji() {
    final emoji = MealCategoryHelper.getPlaceholderEmoji(meal.foodName, meal.mealCategory);
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(
        child: Text(emoji, style: const TextStyle(fontSize: 28)),
      ),
    );
  }
}

class _QuickLogCard extends StatelessWidget {
  final VoidCallback onTap;
  const _QuickLogCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: context.auraTheme.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.auraTheme.border, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x07000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              // Brand green camera icon — visible & on-theme
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.auraTheme.primary,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.camera_alt_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Log your next meal',
                      style: GoogleFonts.sora(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.auraTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Snap a photo or scan barcode',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: context.auraTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: context.auraTheme.primary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NutrientsBottomSheet extends StatelessWidget {
  final double caloriesConsumed;
  final double caloriesTarget;
  final double proteinConsumed;
  final double proteinTarget;
  final double carbsConsumed;
  final double carbsTarget;
  final double fatsConsumed;
  final double fatsTarget;
  final VoidCallback? onChangeDietPlan;

  const _NutrientsBottomSheet({
    required this.caloriesConsumed,
    required this.caloriesTarget,
    required this.proteinConsumed,
    required this.proteinTarget,
    required this.carbsConsumed,
    required this.carbsTarget,
    required this.fatsConsumed,
    required this.fatsTarget,
    this.onChangeDietPlan,
  });

  Widget _buildNutrientRow(String label, double consumed, double target, Color accentColor, String unit) {
    final double pct = target > 0 ? (consumed / target).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            Text(
              '${consumed.round()} / ${target.round()} $unit',
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            backgroundColor: AppColors.border,
            valueColor: AlwaysStoppedAnimation<Color>(accentColor),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.auraTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Daily Nutrients',
                style:
                    GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w800, color: context.auraTheme.textPrimary),
              ),
              if (onChangeDietPlan != null)
                TextButton.icon(
                  onPressed: onChangeDietPlan,
                  icon: Icon(Icons.tune_rounded, size: 16, color: context.auraTheme.primary),
                  label: Text(
                    'Change Diet Plan',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.primary,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: context.auraTheme.surface,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _buildNutrientRow('Calories', caloriesConsumed, caloriesTarget, const Color(0xFFE07A5F), 'kcal'),
          _buildNutrientRow('Protein', proteinConsumed, proteinTarget, const Color(0xFF2563EB), 'g'),
          _buildNutrientRow('Carbs', carbsConsumed, carbsTarget, const Color(0xFFF59E0B), 'g'),
          _buildNutrientRow('Fats', fatsConsumed, fatsTarget, const Color(0xFF10B981), 'g'),
        ],
      ),
    );
  }
}

class _DietGoalPreset {
  final String key;
  final String backendGoal;
  final String title;
  final String subtitle;
  final String emoji;
  final int calorieDelta;

  const _DietGoalPreset({
    required this.key,
    required this.backendGoal,
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.calorieDelta,
  });
}

class _DietMacroPreset {
  final String label;
  final String subtitle;
  final String emoji;
  final double proteinRatio;
  final double carbsRatio;
  final double fatsRatio;
  final bool isCustom;

  const _DietMacroPreset({
    required this.label,
    required this.subtitle,
    required this.emoji,
    required this.proteinRatio,
    required this.carbsRatio,
    required this.fatsRatio,
    this.isCustom = false,
  });
}

class _DietPlanSheet extends StatefulWidget {
  final Map<String, dynamic>? userProfile;
  final double currentCalories;
  final double currentProtein;
  final double currentCarbs;
  final double currentFats;
  final String currentDietStyle;
  final Future<void> Function({
    required String goal,
    required String dietStyleLabel,
    required int calories,
    required int protein,
    required int carbs,
    required int fats,
  }) onApplyPlan;

  const _DietPlanSheet({
    required this.userProfile,
    required this.currentCalories,
    required this.currentProtein,
    required this.currentCarbs,
    required this.currentFats,
    required this.currentDietStyle,
    required this.onApplyPlan,
  });

  @override
  State<_DietPlanSheet> createState() => _DietPlanSheetState();
}

class _DietPlanSheetState extends State<_DietPlanSheet> {
  static const List<_DietGoalPreset> _goalPresets = [
    _DietGoalPreset(
      key: 'lose_fast',
      backendGoal: 'lose',
      title: 'Aggressive Cut',
      subtitle: '-750 kcal deficit · rapid fat loss',
      emoji: '🔥',
      calorieDelta: -750,
    ),
    _DietGoalPreset(
      key: 'lose_slow',
      backendGoal: 'lose',
      title: 'Sustainable Cut',
      subtitle: '-300 kcal deficit · steady fat loss',
      emoji: '🌿',
      calorieDelta: -300,
    ),
    _DietGoalPreset(
      key: 'maintain',
      backendGoal: 'maintain',
      title: 'Maintain Weight',
      subtitle: 'Stay at your current weight & fuel performance',
      emoji: '⚖️',
      calorieDelta: 0,
    ),
    _DietGoalPreset(
      key: 'gain_slow',
      backendGoal: 'gain',
      title: 'Lean Bulk',
      subtitle: '+200 kcal surplus · clean muscle gain',
      emoji: '💪',
      calorieDelta: 200,
    ),
    _DietGoalPreset(
      key: 'gain_fast',
      backendGoal: 'gain',
      title: 'Power Bulk',
      subtitle: '+500 kcal surplus · maximum mass & strength',
      emoji: '🦁',
      calorieDelta: 500,
    ),
  ];

  static const List<_DietMacroPreset> _macroPresets = [
    _DietMacroPreset(
      label: 'Balanced',
      subtitle: '30% P · 45% C · 25% F',
      emoji: '🥗',
      proteinRatio: 0.30,
      carbsRatio: 0.45,
      fatsRatio: 0.25,
    ),
    _DietMacroPreset(
      label: 'High Protein',
      subtitle: '35% P · 40% C · 25% F',
      emoji: '🥩',
      proteinRatio: 0.35,
      carbsRatio: 0.40,
      fatsRatio: 0.25,
    ),
    _DietMacroPreset(
      label: 'Low Carb',
      subtitle: '35% P · 25% C · 40% F',
      emoji: '🥑',
      proteinRatio: 0.35,
      carbsRatio: 0.25,
      fatsRatio: 0.40,
    ),
    _DietMacroPreset(
      label: 'Keto',
      subtitle: '25% P · 5% C · 70% F',
      emoji: '⚡',
      proteinRatio: 0.25,
      carbsRatio: 0.05,
      fatsRatio: 0.70,
    ),
    _DietMacroPreset(
      label: 'Custom',
      subtitle: 'Set your own numbers',
      emoji: '✏️',
      proteinRatio: 0.30,
      carbsRatio: 0.45,
      fatsRatio: 0.25,
      isCustom: true,
    ),
  ];

  late int _selectedGoalIdx;
  late int _selectedMacroIdx;
  late int _baseTdee;

  late final TextEditingController _calCtrl;
  late final TextEditingController _protCtrl;
  late final TextEditingController _carbCtrl;
  late final TextEditingController _fatCtrl;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _baseTdee = _computeTdeeFromProfile(widget.userProfile, widget.currentCalories);

    final currentGoal = (widget.userProfile?['goal'] ?? 'maintain').toString();
    final diff = widget.currentCalories.round() - _baseTdee;
    if (currentGoal == 'lose') {
      _selectedGoalIdx = diff <= -550 ? 0 : 1;
    } else if (currentGoal == 'gain') {
      _selectedGoalIdx = diff >= 350 ? 4 : 3;
    } else {
      _selectedGoalIdx = 2;
    }

    final foundMacroIdx = _macroPresets.indexWhere(
      (m) => m.label.toLowerCase() == widget.currentDietStyle.toLowerCase(),
    );
    _selectedMacroIdx = foundMacroIdx >= 0 ? foundMacroIdx : 0;

    _calCtrl = TextEditingController(text: widget.currentCalories.round().toString());
    _protCtrl = TextEditingController(text: widget.currentProtein.round().toString());
    _carbCtrl = TextEditingController(text: widget.currentCarbs.round().toString());
    _fatCtrl = TextEditingController(text: widget.currentFats.round().toString());
  }

  @override
  void dispose() {
    _calCtrl.dispose();
    _protCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  int _computeTdeeFromProfile(Map<String, dynamic>? user, double fallbackCalories) {
    if (user != null) {
      final w = double.tryParse((user['weightKg'] ?? '').toString());
      final h = double.tryParse((user['heightCm'] ?? '').toString());
      final a = int.tryParse((user['age'] ?? '').toString());
      final g = (user['gender'] ?? 'male').toString().toLowerCase();
      final act = (user['activityLevel'] ?? 'moderate').toString();

      if (w != null && w > 0 && h != null && h > 0 && a != null && a > 0) {
        final double bmr = (10 * w) + (6.25 * h) - (5 * a) + (g == 'male' ? 5 : -161);
        final double mult = act == 'sedentary'
            ? 1.2
            : act == 'lightly_active'
                ? 1.375
                : act == 'very_active'
                    ? 1.725
                    : 1.55;
        return (bmr * mult).round().clamp(1400, 4500);
      }
    }
    return fallbackCalories.round().clamp(1400, 4500);
  }

  void _recalculateFromSelections() {
    final goalPreset = _goalPresets[_selectedGoalIdx];
    final macroPreset = _macroPresets[_selectedMacroIdx];
    if (macroPreset.isCustom) return;

    final int targetCalories = (_baseTdee + goalPreset.calorieDelta).clamp(1200, 5000);
    final int proteinGrams = ((targetCalories * macroPreset.proteinRatio) / 4.0).round().clamp(40, 350);
    final int carbsGrams = ((targetCalories * macroPreset.carbsRatio) / 4.0).round().clamp(15, 700);
    final int fatsGrams = ((targetCalories * macroPreset.fatsRatio) / 9.0).round().clamp(20, 250);

    _calCtrl.text = targetCalories.toString();
    _protCtrl.text = proteinGrams.toString();
    _carbCtrl.text = carbsGrams.toString();
    _fatCtrl.text = fatsGrams.toString();
  }

  int get _previewCalories => (int.tryParse(_calCtrl.text.trim()) ?? 2000).clamp(1000, 8000);
  int get _previewProtein => (int.tryParse(_protCtrl.text.trim()) ?? 150).clamp(20, 500);
  int get _previewCarbs => (int.tryParse(_carbCtrl.text.trim()) ?? 200).clamp(5, 900);
  int get _previewFats => (int.tryParse(_fatCtrl.text.trim()) ?? 65).clamp(10, 400);

  Future<void> _handleSave() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    final goalPreset = _goalPresets[_selectedGoalIdx];
    final macroPreset = _macroPresets[_selectedMacroIdx];

    await widget.onApplyPlan(
      goal: goalPreset.backendGoal,
      dietStyleLabel: macroPreset.label,
      calories: _previewCalories,
      protein: _previewProtein,
      carbs: _previewCarbs,
      fats: _previewFats,
    );

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isCustom = _macroPresets[_selectedMacroIdx].isCustom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                color: context.auraTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: context.auraTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.restaurant_menu_rounded,
                    color: context.auraTheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Change Diet Plan',
                        style: GoogleFonts.sora(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: context.auraTheme.textPrimary,
                        ),
                      ),
                      Text(
                        'Customize your calorie pace & macro split',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: context.auraTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: context.auraTheme.textSecondary),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: context.auraTheme.border),
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Live Preview Banner ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: context.auraTheme.primary),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'NEW DAILY TARGETS',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: context.auraTheme.card.withOpacity(0.8),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${_goalPresets[_selectedGoalIdx].emoji} ${_goalPresets[_selectedGoalIdx].title} · ${_macroPresets[_selectedMacroIdx].label}',
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.auraTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _buildPreviewStat('Calories', '$_previewCalories', 'kcal', context.auraTheme.textPrimary),
                            _buildPreviewStat('Protein', '${_previewProtein}g', 'target', AppColors.protein),
                            _buildPreviewStat('Carbs', '${_previewCarbs}g', 'target', AppColors.carbs),
                            _buildPreviewStat('Fats', '${_previewFats}g', 'target', AppColors.fats),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── Step 1: Goal & Pace ──
                  Text(
                    '1. SELECT YOUR GOAL & PACE',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: context.auraTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...List.generate(_goalPresets.length, (idx) {
                    final preset = _goalPresets[idx];
                    final isSelected = idx == _selectedGoalIdx;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _selectedGoalIdx = idx;
                            _recalculateFromSelections();
                          });
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Color.alphaBlend(AppColors.primary.withValues(alpha: 0.12), AppColors.surface)
                                : AppColors.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                              width: isSelected ? 1.6 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(preset.emoji, style: const TextStyle(fontSize: 20)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      preset.title,
                                      style: GoogleFonts.sora(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: context.auraTheme.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      preset.subtitle,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: context.auraTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                color: isSelected ? context.auraTheme.primary : const Color(0xFFC4BBB5),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 14),

                  // ── Step 2: Diet Style / Macro Split ──
                  Text(
                    '2. CHOOSE DIET STYLE (MACRO SPLIT)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: context.auraTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(_macroPresets.length, (idx) {
                      final macro = _macroPresets[idx];
                      final isSelected = idx == _selectedMacroIdx;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedMacroIdx = idx;
                            _recalculateFromSelections();
                          });
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected ? context.auraTheme.primary : context.auraTheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(macro.emoji, style: const TextStyle(fontSize: 14)),
                                  const SizedBox(width: 6),
                                  Text(
                                    macro.label,
                                    style: GoogleFonts.sora(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? Colors.white : context.auraTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                macro.subtitle,
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: isSelected ? Colors.white.withOpacity(0.85) : context.auraTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),

                  if (isCustom) ...[
                    const SizedBox(height: 18),
                    Text(
                      'CUSTOM DAILY TARGETS',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: context.auraTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildCustomNumberField('Calories (kcal)', _calCtrl),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildCustomNumberField('Protein (g)', _protCtrl),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildCustomNumberField('Carbs (g)', _carbCtrl),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildCustomNumberField('Fats (g)', _fatCtrl),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            decoration: BoxDecoration(
              color: context.auraTheme.card,
              border: Border(top: BorderSide(color: context.auraTheme.border)),
            ),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _handleSave,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_circle_outline_rounded, size: 20),
                    label: Text(
                      _isSaving ? 'Updating Plan...' : 'Apply Diet Plan',
                      style: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.auraTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewStat(String label, String value, String sub, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: context.auraTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.sora(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            sub,
            style: GoogleFonts.inter(
              fontSize: 10,
              color: context.auraTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomNumberField(String label, TextEditingController ctrl) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: GoogleFonts.sora(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: context.auraTheme.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary),
        filled: true,
        fillColor: context.auraTheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.auraTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.auraTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.auraTheme.primary, width: 1.5),
        ),
      ),
    );
  }
}
