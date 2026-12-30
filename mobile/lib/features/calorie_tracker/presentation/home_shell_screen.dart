import '../../../core/widgets/press_scale.dart';
import 'package:flutter/services.dart';
// lib/features/calorie_tracker/presentation/home_shell_screen.dart
// Aura — Tabbed navigation shell (Today, Train, Progress, Me).
// Per HIG, the tab bar only navigates; logging lives on the Today screen.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'bloc/calorie_tracker_bloc.dart';
import 'bloc/calorie_tracker_state.dart';
import 'bloc/dashboard_bloc.dart';
import 'bloc/dashboard_state.dart';
import 'bloc/dashboard_event.dart';
import 'bloc/food_search_bloc.dart';
import 'bloc/food_search_state.dart';
import 'bloc/nutrition_progress_bloc.dart';
import 'bloc/workout_bloc.dart';
import 'bloc/workout_state.dart';
import 'meals_dashboard_screen.dart';
import 'workout_screen.dart';
import 'settings_screen.dart';
import 'progress_summary_screen.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/services/in_app_review_service.dart';
import '../../../core/services/notification_service.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DashboardTabWrapper extends StatefulWidget {
  const DashboardTabWrapper({super.key});

  @override
  State<DashboardTabWrapper> createState() => _DashboardTabWrapperState();
}

class _DashboardTabWrapperState extends State<DashboardTabWrapper> {
  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DashboardBloc, DashboardState>(
      builder: (context, state) {
        if (state is DashboardLoaded) {
          return MealsDashboard(
            foodSummary: state.foodSummary,
            mealLogs: state.todayMealLogs,
          );
        }

        if (state is DashboardInitial || state is DashboardLoading) {
          return const MealsDashboard(
            foodSummary: null,
            mealLogs: [],
          );
        }

        if (state is DashboardFailure) {
          return Scaffold(
            backgroundColor: context.auraTheme.background,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(state.message,
                        textAlign: TextAlign.center, style: TextStyle(color: context.auraTheme.error)),
                  ),
                  const SizedBox(height: 16),
                  PressScale(
                      scale: 0.97,
                      child: ElevatedButton(
                        onPressed: () => context.read<DashboardBloc>().add(const LoadDashboard()),
                        child: const Text('Retry'),
                      )),
                ],
              ),
            ),
          );
        }

        return const MealsDashboard(
          foodSummary: null,
          mealLogs: [],
        );
      },
    );
  }
}

/// The ways setup offers to make the first scan.
enum FirstScan { camera, gallery, sample }

class HomeShellScreen extends StatefulWidget {
  final int initialIndex;
  const HomeShellScreen({super.key, this.initialIndex = 0});

  /// Ask the Today screen to open its quick-log sheet (e.g. from a shortcut).
  static final ValueNotifier<int> quickLogRequests = ValueNotifier<int>(0);

  /// What was picked at the end of setup. Today starts it once and clears it.
  static FirstScan? firstScan;

  /// Set by setup: hold the notification request until a meal is saved.
  static const askNotificationsAfterMealKey = 'ask_notifications_after_meal';

  /// Switch tabs from anywhere below the shell (0 Today, 1 Train, 2 Progress, 3 Me).
  static void switchTab(BuildContext context, int index) {
    context.findAncestorStateOfType<_HomeShellScreenState>()?._select(index);
  }

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    NotificationService().tappedRoute.addListener(_openTappedNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openTappedNotification();
      // Gently prompt for push notification permissions & sync device token with backend
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) _askForNotifications();
      });

      // Track app open and trigger Google Play in-app review when eligible
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) {
          InAppReviewService.instance.recordAppOpen();
        }
      });
    });
  }

  /// New users are asked after their first saved meal instead (see Today).
  Future<void> _askForNotifications() async {
    final bloc = context.read<ProfileBloc>();
    final profile = bloc.state is ProfileLoaded
        ? bloc.state
        : await bloc.stream
            .firstWhere((s) => s is ProfileLoaded, orElse: () => bloc.state);
    if (profile is! ProfileLoaded || !profile.isOnboardingCompleted) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted ||
        prefs.getBool(HomeShellScreen.askNotificationsAfterMealKey) == true) {
      return;
    }
    await NotificationService().requestPermissions();
  }

  void _openTappedNotification() {
    final tapped = NotificationService().tappedRoute;
    final route = tapped.value;
    if (route == null || !mounted) return;
    tapped.value = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
    _select(route == '/workout' ? 1 : 0);
  }

  @override
  void dispose() {
    NotificationService().tappedRoute.removeListener(_openTappedNotification);
    super.dispose();
  }

  void _triggerReviewAfterDelay() {
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) {
        InAppReviewService.instance.recordPositiveAction();
      }
    });
  }

  final List<Widget> _screens = const [
    DashboardTabWrapper(),
    WorkoutScreen(),
    ProgressSummaryScreen(),
    SettingsScreen(),
  ];

  void _select(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentIndex != index) {
      HapticFeedback.selectionClick();
      setState(() => _currentIndex = index);
      // Every tab stays alive, so Progress would keep its first numbers.
      if (index == 2) context.read<NutritionProgressBloc>().refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final navBottom = bottomInset > 0 ? bottomInset + 8 : 16.0;

    return MultiBlocListener(
      listeners: [
        BlocListener<CalorieTrackerBloc, CalorieTrackerState>(
          listener: (context, state) {
            if (state is CalorieTrackerAnalysisSuccess) {
              _triggerReviewAfterDelay();
            }
          },
        ),
        BlocListener<FoodSearchBloc, FoodSearchState>(
          listener: (context, state) {
            if (state is FoodLogSuccess) {
              _triggerReviewAfterDelay();
            }
          },
        ),
        BlocListener<WorkoutBloc, WorkoutState>(
          listener: (context, state) {
            if (state is WorkoutSessionFinished) {
              _triggerReviewAfterDelay();
            }
          },
        ),
      ],
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.opaque,
        child: Scaffold(
          backgroundColor: theme.background,
          body: Stack(
            children: [
              // Keeps every tab alive (like IndexedStack) but cross-fades between them.
              for (var i = 0; i < _screens.length; i++)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: i != _currentIndex,
                    child: ExcludeSemantics(
                      excluding: i != _currentIndex,
                      child: AnimatedOpacity(
                        opacity: i == _currentIndex ? 1 : 0,
                        duration:
                            MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: TickerMode(enabled: i == _currentIndex, child: _screens[i]),
                      ),
                    ),
                  ),
                ),
              // The body shrinks for the keyboard, so the bar would sit on top of text fields.
              if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                // Content fades out behind the bar instead of being cut by it.
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: navBottom + 84,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [theme.background.withOpacity(0), theme.background],
                          // Solid by the bar's top edge, and clear of buttons pinned above it.
                          stops: const [0, 0.18],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: navBottom,
                  left: 16,
                  right: 16,
                  child: _buildCustomNavBar(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomNavBar(BuildContext context) {
    final t = context.auraTheme;
    final reduceTransparency = MediaQuery.highContrastOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs, vertical: 6),
          decoration: BoxDecoration(
            color: t.card.withOpacity(reduceTransparency ? 1 : 0.82),
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: t.border.withOpacity(0.7)),
          ),
          child: Row(
            children: [
              _buildNavItem(Icons.today_rounded, 'Today', 0),
              _buildNavItem(Icons.fitness_center_rounded, 'Train', 1),
              _buildNavItem(Icons.insights_rounded, 'Progress', 2),
              _buildNavItem(Icons.person_rounded, 'Me', 3),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    final t = context.auraTheme;
    final isSelected = _currentIndex == index;
    final color = isSelected ? t.primary : t.textSecondary;

    return Expanded(
      child: Semantics(
          button: true,
          selected: isSelected,
          label: '$label tab',
          excludeSemantics: true,
          child: PressScale(
            scale: 0.92,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              onTap: () => _select(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: color, size: 24),
                    const SizedBox(height: 2),
                    Text(label,
                        maxLines: 1,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                        style: AppType.label.copyWith(
                          color: color,
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        )),
                  ],
                ),
              ),
            ),
          )),
    );
  }
}
