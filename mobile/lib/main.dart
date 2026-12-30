// lib/main.dart
// The Teneen — App Entry Point
// Supports: AR/EN localization, RTL, dark theme

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_analytics/firebase_analytics.dart';

import 'l10n/app_localizations.dart';
import 'core/services/app_switches.dart';
import 'core/services/app_updates.dart';
import 'core/services/notification_service.dart';
import 'core/network/api_client.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/constants.dart';
import 'core/theme/theme_cubit.dart';
import 'core/cubit/unit_cubit.dart';
import 'core/utils/unit_converter.dart';
import 'features/calorie_tracker/data/models/meal_log_model.dart';
import 'features/calorie_tracker/data/repositories/meal_repository_impl.dart';
import 'features/calorie_tracker/domain/repositories/meal_repository.dart';
import 'features/calorie_tracker/presentation/ai_suggestion_screen.dart';
import 'features/calorie_tracker/presentation/bloc/calorie_tracker_bloc.dart';
import 'features/calorie_tracker/presentation/history_screen.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'core/services/local_user_data.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/auth/presentation/register_screen.dart';
import 'features/auth/presentation/pre_screen.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/auth/presentation/bloc/auth_event.dart';
import 'features/auth/presentation/bloc/auth_state.dart';

import 'features/profile/domain/repositories/profile_repository.dart';
import 'features/profile/data/repositories/profile_repository_impl.dart';
import 'features/profile/presentation/bloc/profile_bloc.dart';
import 'features/profile/presentation/bloc/profile_event.dart';
import 'features/profile/presentation/bloc/profile_state.dart';
import 'features/profile/presentation/onboarding_screen.dart';

import 'features/calorie_tracker/domain/repositories/tracker_repository.dart';
import 'features/calorie_tracker/data/repositories/tracker_repository_impl.dart';
import 'features/calorie_tracker/presentation/bloc/dashboard_bloc.dart';
import 'features/calorie_tracker/presentation/bloc/food_search_bloc.dart';
import 'features/calorie_tracker/presentation/home_shell_screen.dart';
import 'features/calorie_tracker/presentation/settings_screen.dart';
import 'features/calorie_tracker/presentation/food_search_screen.dart';
import 'features/calorie_tracker/presentation/weight_progress_screen.dart';
import 'features/calorie_tracker/presentation/bloc/weight_bloc.dart';
import 'features/calorie_tracker/presentation/bloc/meal_plan_bloc.dart';
import 'features/calorie_tracker/domain/repositories/workout_repository.dart';
import 'features/calorie_tracker/data/repositories/workout_repository_impl.dart';
import 'features/calorie_tracker/presentation/bloc/workout_bloc.dart';
import 'features/calorie_tracker/presentation/workout_screen.dart';
import 'features/calorie_tracker/presentation/bloc/dashboard_event.dart';
import 'features/calorie_tracker/presentation/bloc/workout_event.dart';
import 'features/calorie_tracker/presentation/bloc/calorie_tracker_event.dart';
import 'features/calorie_tracker/presentation/bloc/food_search_event.dart';
import 'features/calorie_tracker/presentation/bloc/weight_event.dart';
import 'features/calorie_tracker/presentation/bloc/meal_plan_event.dart';
import 'features/calorie_tracker/presentation/bloc/nutrition_progress_bloc.dart';
import 'features/calorie_tracker/presentation/progress_summary_screen.dart';
import 'features/premium/data/services/purchase_service.dart';

// ── Language Cubit ────────────────────────────────────────────
// Simple cubit to hold and switch the app locale.
// Screens call context.read<LanguageCubit>().setLanguage('ar') to switch.

class LanguageCubit extends Cubit<Locale> {
  static const _prefKey = 'app_language';

  LanguageCubit(String initialLang)
      : super(Locale(initialLang.isNotEmpty ? initialLang : 'en'));

  Future<void> setLanguage(String langCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, langCode);
    emit(Locale(langCode));
  }

  static Future<String> getSavedLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefKey) ?? 'en';
  }
}
// ── Entry Point ───────────────────────────────────────────────

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Before anything that a bad fix could break.
  await AppUpdates.instance.onStart();

  // What the server has switched off.
  AppSwitches.instance.refresh();

  // Both are asked for again when the app comes back.
  AppLifecycleListener(onResume: () {
    AppUpdates.instance.check();
    AppSwitches.instance.refresh();
  });

  // ── Firebase Initialization ───────────────────────────────────
  bool firebaseInitialized = false;
  try {
    await Firebase.initializeApp();
    firebaseInitialized = Firebase.apps.isNotEmpty;
  } catch (e) {
    debugPrint('Firebase init skipped (missing config): $e');
  }

  // ── Push Notifications & Local Alerts ─────────────────────────
  try {
    await NotificationService().initialize();
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }

  if (firebaseInitialized) {
    try {
      // Route all Flutter framework errors to Crashlytics
      FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;

      // Route async errors outside Flutter framework to Crashlytics
      // ignore: deprecated_member_use
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);

      // Log app_open event to Analytics
      await FirebaseAnalytics.instance.logAppOpen();
    } catch (e) {
      debugPrint('Firebase Crashlytics/Analytics setup error: $e');
    }
  }

  // Force portrait orientation
  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  } catch (e) {
    debugPrint('Orientation setup error: $e');
  }

  // Configure edge-to-edge system UI overlay style
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  } catch (e) {
    debugPrint('Edge-to-edge setup error: $e');
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  // Safe Hive Storage Initialization
  try {
    await Hive.initFlutter();
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(IngredientBreakdownModelAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MealLogModelAdapter());
    }
    await Hive.openBox<MealLogModel>(AppConstants.mealLogsBox);
  } catch (e) {
    debugPrint('Hive storage init error: $e');
  }

  // Fallback defaults for Language, Theme, and Unit System
  String savedLang = 'en';
  ThemeMode savedThemeMode = ThemeMode.dark;
  UnitSystem savedUnitSystem = UnitSystem.metric;

  try {
    savedLang = await LanguageCubit.getSavedLanguage();
  } catch (e) {
    debugPrint('LanguageCubit load error: $e');
  }

  try {
    savedThemeMode = await ThemeCubit.getSavedThemeMode();
  } catch (e) {
    debugPrint('ThemeCubit load error: $e');
  }

  try {
    savedUnitSystem = await UnitCubit.getSavedUnitSystem();
  } catch (e) {
    debugPrint('UnitCubit load error: $e');
  }

  runApp(TeneenApp(
    initialLang: savedLang,
    initialThemeMode: savedThemeMode,
    initialUnitSystem: savedUnitSystem,
  ));

  Future.delayed(const Duration(seconds: 5), AppUpdates.instance.started);

  // Non-blocking initialization of RevenueCat SDK in background
  try {
    PurchaseService.instance.init().catchError((e) {
      debugPrint('PurchaseService background init error: $e');
    });
  } catch (e) {
    debugPrint('PurchaseService init error: $e');
  }
}

// ── Root App Widget ───────────────────────────────────────────

class TeneenApp extends StatelessWidget {
  final String initialLang;
  final ThemeMode initialThemeMode;
  final UnitSystem initialUnitSystem;
  const TeneenApp({
    super.key,
    required this.initialLang,
    required this.initialThemeMode,
    this.initialUnitSystem = UnitSystem.metric,
  });

  @override
  Widget build(BuildContext context) {
    final apiClient       = ApiClient(secureStorage: const FlutterSecureStorage());
    final MealRepository  mealRepository = MealRepositoryImpl(apiClient);
    final AuthRepository  authRepository = AuthRepositoryImpl(apiClient);
    final ProfileRepository profileRepository = ProfileRepositoryImpl(apiClient);
    final trackerRepository = TrackerRepositoryImpl(apiClient);
    final WorkoutRepository workoutRepository = WorkoutRepositoryImpl(apiClient);

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<MealRepository>.value(value: mealRepository),
        RepositoryProvider<AuthRepository>.value(value: authRepository),
        RepositoryProvider<ProfileRepository>.value(value: profileRepository),
        RepositoryProvider<TrackerRepository>.value(value: trackerRepository),
        RepositoryProvider<WorkoutRepository>.value(value: workoutRepository),
      ],
      child: MultiBlocProvider(
        providers: [
          // Theme switching
          BlocProvider<ThemeCubit>(
            create: (_) => ThemeCubit(initialThemeMode),
          ),
          // Language switching
          BlocProvider<LanguageCubit>(
            create: (_) => LanguageCubit(initialLang),
          ),
          // Measurement unit switching
          BlocProvider<UnitCubit>(
            create: (_) => UnitCubit(initialUnitSystem),
          ),
          // Auth Session
          BlocProvider<AuthBloc>(
            create: (ctx) => AuthBloc(
              authRepository: ctx.read<AuthRepository>(),
            )..add(AppStarted()),
          ),
          // Profile
          BlocProvider<ProfileBloc>(
            create: (ctx) => ProfileBloc(
              repository: ctx.read<ProfileRepository>(),
            ),
          ),
          // Dashboard
          BlocProvider<DashboardBloc>(
            create: (ctx) => DashboardBloc(
              repository: ctx.read<TrackerRepository>(),
              mealRepository: ctx.read<MealRepository>(),
            ),
          ),
          // Meal tracker
          BlocProvider<CalorieTrackerBloc>(
            create: (ctx) => CalorieTrackerBloc(
              repository:     ctx.read<MealRepository>(),
              authRepository: ctx.read<AuthRepository>(),
            ),
          ),
          // Food Search
          BlocProvider<FoodSearchBloc>(
            create: (ctx) => FoodSearchBloc(
              repository: ctx.read<TrackerRepository>(),
            ),
          ),
          // Weight tracking
          BlocProvider<WeightBloc>(
            create: (ctx) => WeightBloc(
              repository: ctx.read<TrackerRepository>(),
            ),
          ),
          // Meal plans
          BlocProvider<MealPlanBloc>(
            create: (ctx) => MealPlanBloc(
              repository: ctx.read<TrackerRepository>(),
            ),
          ),
          // Workout Tracker
          BlocProvider<WorkoutBloc>(
            create: (ctx) => WorkoutBloc(
              ctx.read<WorkoutRepository>(),
            ),
          ),
          // Nutrition Progress
          BlocProvider<NutritionProgressBloc>(
            create: (ctx) => NutritionProgressBloc(
              ctx.read<TrackerRepository>(),
            ),
          ),
        ],
        child: BlocBuilder<ThemeCubit, ThemeMode>(
          builder: (context, themeMode) {
            return MaterialApp(
              navigatorKey: rootNavigatorKey,
              title:                   'Aura',
              debugShowCheckedModeBanner: false,
              theme:                   AppTheme.lightTheme,
              darkTheme:               AppTheme.darkTheme,
              themeMode:               themeMode,

              // ── Localization ────────────────────────────
              locale:                  const Locale('en'),
              supportedLocales: const [
                Locale('en'),
              ],
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],

              // ── Global Standard Layout, Dynamic Scaling & Keyboard Dismiss ──
              navigatorObservers: [
                KeyboardDismissNavigatorObserver(),
              ],
              builder: (context, child) {
                final mediaQueryData = MediaQuery.of(context);
                final isDark = Theme.of(context).brightness == Brightness.dark;
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value: (isDark
                          ? SystemUiOverlayStyle.light
                          : SystemUiOverlayStyle.dark)
                      .copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: Colors.transparent,
                    systemNavigationBarDividerColor: Colors.transparent,
                  ),
                  child: MediaQuery(
                    data: mediaQueryData.copyWith(
                      // Follows the phone's text size. Capped until every older
                      // screen can grow past 1.5x without clipping.
                      textScaler: mediaQueryData.textScaler
                          .clamp(minScaleFactor: 0.8, maxScaleFactor: 1.5),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) {
                          final currentFocus = FocusManager.instance.primaryFocus;
                          if (currentFocus != null && currentFocus.hasFocus) {
                            currentFocus.unfocus();
                          }
                        },
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                );
              },

              // ── Routes ──────────────────────────────────
              initialRoute: '/',
              routes: {
                '/':        (_) => const AuthWrapper(),
                '/login':   (_) => const LoginScreen(),
                '/history': (_) => const HistoryScreen(),
                '/settings': (_) => const SettingsScreen(),
                '/foods/search': (_) => const FoodSearchScreen(),
                '/weight/progress': (_) => const WeightProgressScreen(),
                '/meals/ai-suggestion': (_) => const AiSuggestionScreen(),
                '/nutrition/progress': (_) => const ProgressSummaryScreen(),
                '/workout': (_) => const WorkoutScreen(),
                '/meals':   (_) => const DashboardTabWrapper(),
              },
            );
          },
        ),
      ),
    );
  }
}

/// Automatically dismisses the soft keyboard whenever any screen/route transition occurs anywhere in the app.
class KeyboardDismissNavigatorObserver extends NavigatorObserver {
  KeyboardDismissNavigatorObserver();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    FocusManager.instance.primaryFocus?.unfocus();
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    FocusManager.instance.primaryFocus?.unfocus();
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    FocusManager.instance.primaryFocus?.unfocus();
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

// ── Auth Wrapper ──────────────────────────────────────────────

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  ProfileLoaded? _lastProfileLoaded;
  bool _splashCompleted = false;
  bool _initialDataLoaded = false;

  /// Decides which screen greets someone who is signed out.
  bool _signedInBefore = false;

  Future<void> _checkSignedInBefore() async {
    final before = await LocalUserData.hasSignedInBefore();
    if (mounted) setState(() => _signedInBefore = before);
  }

  @override
  void initState() {
    super.initState();
    _checkSignedInBefore();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final authState = context.read<AuthBloc>().state;
      if (authState is Authenticated) {
        _loadAllUserData(context);
      }
    });
  }

  void _loadAllUserData(BuildContext context) {
    _initialDataLoaded = true;
    context.read<ProfileBloc>().add(LoadProfile());
    context.read<DashboardBloc>().add(const LoadDashboard());
    context.read<MealPlanBloc>().add(LoadWeeklyMealPlan());
    context.read<FoodSearchBloc>().add(LoadFoodCategories());
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listener: (context, authState) {
        if (authState is Authenticated) {
          _loadAllUserData(context);
        } else if (authState is Unauthenticated) {
          _checkSignedInBefore();
          _lastProfileLoaded = null;
          _initialDataLoaded = false;
          context.read<ProfileBloc>().add(ResetProfileEvent());
          context.read<DashboardBloc>().add(const ResetDashboardEvent());
          context.read<CalorieTrackerBloc>().add(const ResetCalorieTracker());
          context.read<FoodSearchBloc>().add(const ResetFoodSearchEvent());
          context.read<WeightBloc>().add(const ResetWeightEvent());
          context.read<MealPlanBloc>().add(const ResetMealPlanEvent());
          context.read<WorkoutBloc>().add(const ResetWorkoutEvent());
        }
      },
      child: !_splashCompleted
          ? PreSplashScreen(
              duration: const Duration(milliseconds: 2600),
              onCompleted: () {
                if (mounted) {
                  setState(() => _splashCompleted = true);
                  if (!_initialDataLoaded &&
                      context.read<AuthBloc>().state is Authenticated) {
                    _loadAllUserData(context);
                  }
                }
              },
            )
          : BlocBuilder<AuthBloc, AuthState>(
              builder: (context, authState) {
                if (authState is Authenticated) {
                  final profileState = context.watch<ProfileBloc>().state;

                  if (profileState is ProfileLoaded) {
                    _lastProfileLoaded = profileState;
                  }

                  if (_lastProfileLoaded != null) {
                    if (_lastProfileLoaded!.isOnboardingCompleted) {
                      return const HomeShellScreen();
                    } else {
                      return const OnboardingScreen();
                    }
                  }

                  // Immediately transition to HomeShellScreen upon authentication
                  return const HomeShellScreen();
                }

                if (authState is AuthInitial) {
                  return PreSplashScreen(
                    duration: const Duration(milliseconds: 2600),
                    onCompleted: () {
                      if (mounted) {
                        setState(() => _splashCompleted = true);
                      }
                    },
                  );
                }

                return _signedInBefore
                    ? const LoginScreen()
                    : const RegisterScreen();
              },
            ),
    );
  }
}
