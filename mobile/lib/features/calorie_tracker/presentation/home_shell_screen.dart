// lib/features/calorie_tracker/presentation/home_shell_screen.dart
// The Teneen — Tabbed Navigation Shell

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
import 'bloc/workout_bloc.dart';
import 'bloc/workout_state.dart';
import 'meals_dashboard_screen.dart';
import 'workout_screen.dart';
import 'settings_screen.dart';
import '../../../core/services/in_app_review_service.dart';
import '../../../core/services/notification_service.dart';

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
            backgroundColor: AppColors.background,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(state.message, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => context.read<DashboardBloc>().add(const LoadDashboard()),
                    child: const Text('Retry'),
                  ),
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

class HomeShellScreen extends StatefulWidget {
  final int initialIndex;
  const HomeShellScreen({super.key, this.initialIndex = 0});

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Gently prompt for push notification permissions & sync device token with backend
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) {
          NotificationService().requestPermissions();
        }
      });

      // Track app open and trigger Google Play in-app review when eligible
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) {
          InAppReviewService.instance.recordAppOpen();
        }
      });
    });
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
    SettingsScreen(),
  ];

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
              IndexedStack(
                index: _currentIndex,
                children: _screens,
              ),
              Positioned(
                bottom: navBottom,
                left: 24,
                right: 24,
                child: _buildCustomNavBar(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomNavBar(BuildContext context) {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFD3E4D7), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x15000000),
            blurRadius: 16,
            spreadRadius: 1,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildNavItem(Icons.home_rounded, 0, false),
          _buildNavItem(Icons.fitness_center_rounded, 1, true),
          _buildNavItem(Icons.person_rounded, 2, false),
        ],
      ),
    );
  }

  Widget _buildNavItem(IconData icon, int index, bool hasHalo) {
    final isSelected = _currentIndex == index;
    final color = isSelected ? const Color(0xFF235A42) : const Color(0xFF7A8B7B);

    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        if (_currentIndex != index) {
          setState(() {
            _currentIndex = index;
          });
        }
      },
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 54,
        height: 56,
        child: Center(
          child: Container(
            decoration: isSelected && hasHalo
                ? const BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x40235A42),
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ],
                  )
                : null,
            child: Icon(icon, color: color, size: 23),
          ),
        ),
      ),
    );
  }
}

