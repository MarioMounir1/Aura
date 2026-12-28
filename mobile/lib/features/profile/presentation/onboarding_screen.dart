// lib/features/profile/presentation/onboarding_screen.dart
// The Teneen — Cal AI-Style 6-Step Onboarding Wizard
//
// Steps:
//   0  Welcome + Language
//   1  Goal Selection (5 options)
//   2  Basic Info (Age + Gender)
//   3  Body Stats (Height + Weight + Target Weight)
//   4  Activity Level (5 frequency tiers)
//   5  Plan Preview (TDEE + Macro + Workout suggestion)

import '../../../core/widgets/press_scale.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/number_input.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../core/cubit/unit_cubit.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import '../../calorie_tracker/data/models/workout_models.dart';
import '../../../core/network/api_client.dart';
import '../../../main.dart';

// ── Goal Model ────────────────────────────────────────────────
class _GoalOption {
  final String id; // backend value: lose | maintain | gain
  final String label;
  final String subtitle;
  final String emoji;
  final Color? _accent; // null uses the theme's primary
  final int calorieAdjust;
  const _GoalOption({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.emoji,
    Color? accent,
    required this.calorieAdjust,
  }) : _accent = accent;

  Color accent(BuildContext context) => _accent ?? context.auraTheme.primary;
}

const _goals = [
  _GoalOption(
    id: 'lose',
    label: 'Lose Weight Fast',
    subtitle: '750 kcal deficit · rapid fat loss',
    emoji: '🔥',
    accent: Color(0xFFEF5350),
    calorieAdjust: -750,
  ),
  _GoalOption(
    id: 'lose',
    label: 'Lose Weight Slowly',
    subtitle: '300 kcal deficit · sustainable pace',
    emoji: '🌿',
    accent: Color(0xFFE19D80),
    calorieAdjust: -300,
  ),
  _GoalOption(
    id: 'maintain',
    label: 'Maintain Weight',
    subtitle: 'Stay at your current weight',
    emoji: '⚖️',
    calorieAdjust: 0,
  ),
  _GoalOption(
    id: 'gain',
    label: 'Gain Muscle Slowly',
    subtitle: '200 kcal surplus · lean gains',
    emoji: '💪',
    accent: Color(0xFF2196F3),
    calorieAdjust: 200,
  ),
  _GoalOption(
    id: 'gain',
    label: 'Gain Weight Fast',
    subtitle: '500 kcal surplus · aggressive bulk',
    emoji: '🦁',
    accent: Color(0xFF7C4DFF),
    calorieAdjust: 500,
  ),
];

// ── Activity Model ─────────────────────────────────────────────
class _ActivityOption {
  final String id; // backend: sedentary | lightly_active | moderate | very_active
  final String label;
  final String frequency;
  final String emoji;
  final double multiplier;
  const _ActivityOption({
    required this.id,
    required this.label,
    required this.frequency,
    required this.emoji,
    required this.multiplier,
  });
}

const _activities = [
  _ActivityOption(
    id: 'sedentary',
    label: 'Sedentary',
    frequency: 'Office job · little or no exercise',
    emoji: '🪑',
    multiplier: 1.2,
  ),
  _ActivityOption(
    id: 'lightly_active',
    label: 'Lightly Active',
    frequency: 'I train 1–2 times a week',
    emoji: '🚶',
    multiplier: 1.375,
  ),
  _ActivityOption(
    id: 'moderate',
    label: 'Moderately Active',
    frequency: 'I train 3–4 times a week',
    emoji: '🏃',
    multiplier: 1.55,
  ),
  _ActivityOption(
    id: 'very_active',
    label: 'Very Active',
    frequency: 'I train 5–6 times a week',
    emoji: '⚡',
    multiplier: 1.725,
  ),
  _ActivityOption(
    id: 'very_active',
    label: 'Athlete',
    frequency: 'Daily training or physical job',
    emoji: '🏆',
    multiplier: 1.9,
  ),
];

// ── Workout Suggestions by Activity ───────────────────────────
String _suggestWorkoutSplit(String activityId, int daysPerWeek) {
  if (activityId == 'sedentary') return 'Full Body · 2–3×/week';
  if (activityId == 'lightly_active') return 'Upper / Lower Split · 3×/week';
  if (activityId == 'moderate') return 'Push / Pull / Legs · 4×/week';
  if (activityId == 'very_active' && daysPerWeek >= 5) return 'PPL + Arms / Shoulders · 5–6×/week';
  return 'Push / Pull / Legs · 4×/week';
}

// ── TDEE Calculation (Mifflin-St Jeor) ───────────────────────
Map<String, int> _calcTdee({
  required double weight,
  required double height,
  required int age,
  required String gender,
  required double multiplier,
  required int calorieAdjust,
}) {
  final genderFactor = gender == 'male' ? 5.0 : -161.0;
  final bmr = (10 * weight + 6.25 * height - 5 * age + genderFactor);
  final tdee = (bmr * multiplier).round();
  final recommended = math.max(1200, tdee + calorieAdjust);

  final proteinFromWeight = (weight * 2.0).round();
  final proteinFromCal = ((recommended * 0.25) / 4).round();
  final protein = math.max(80, math.min(250, math.max(proteinFromWeight, proteinFromCal)));
  final fats = ((recommended * 0.25) / 9).round();
  final carbs = ((recommended - (protein * 4 + fats * 9)) / 4).round();
  return {
    'bmr': bmr.round(),
    'tdee': tdee,
    'calories': recommended,
    'protein': protein,
    'carbs': carbs,
    'fats': fats,
  };
}

// ══════════════════════════════════════════════════════════════
// OnboardingScreen
// ══════════════════════════════════════════════════════════════

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with TickerProviderStateMixin {
  final _pageController = PageController();
  int _currentStep = 0;
  bool _isSubmitting = false;

  // ── Step 1: Goal ──────────────────────────────────────────
  int _selectedGoalIndex = 2; // default: maintain

  // ── Step 2: Basic Info ────────────────────────────────────
  final _ageController = TextEditingController(text: '');
  String _gender = 'male';

  // ── Step 3: Body Stats & Units ───────────────────────────
  UnitSystem _unitSystem = UnitSystem.metric;
  final _heightController = TextEditingController(text: '');
  final _heightFtController = TextEditingController(text: '');
  final _heightInController = TextEditingController(text: '');
  final _weightController = TextEditingController(text: '');
  final _targetWeightController = TextEditingController(text: '');

  // ── Step 4: Activity ──────────────────────────────────────
  int _selectedActivityIndex = 2; // default: moderate

  // ── Workout Routine State ─────────────────────────────────
  bool _includeWorkoutPlan = true;
  int _workoutDays = 4;
  RoutineSuggestion? _selectedRoutine;

  // ── Animation ─────────────────────────────────────────────
  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    final initialRoutines = RoutineCatalogue.forDays(4);
    if (initialRoutines.isNotEmpty) {
      _selectedRoutine = initialRoutines.first;
    }

    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..forward();
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final currentUnit = context.read<UnitCubit>().state;
        setState(() => _unitSystem = currentUnit);
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _ageController.dispose();
    _heightController.dispose();
    _heightFtController.dispose();
    _heightInController.dispose();
    _weightController.dispose();
    _targetWeightController.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  // ── Unit Switching & Values ───────────────────────────────
  void _onUnitSystemChanged(UnitSystem newSystem) {
    if (_unitSystem == newSystem) return;
    HapticFeedback.selectionClick();

    setState(() {
      if (newSystem == UnitSystem.imperial) {
        // Metric -> Imperial
        final hCm = parseDecimal(_heightController.text);
        if (hCm != null && hCm > 0) {
          final ftIn = UnitConverter.cmToFeetInches(hCm);
          _heightFtController.text = ftIn.feet.toString();
          _heightInController.text = ftIn.inches.toString();
        }
        final wKg = parseDecimal(_weightController.text);
        if (wKg != null && wKg > 0) {
          _weightController.text = UnitConverter.kgToLbs(wKg).toStringAsFixed(1);
        }
        final twKg = parseDecimal(_targetWeightController.text);
        if (twKg != null && twKg > 0) {
          _targetWeightController.text = UnitConverter.kgToLbs(twKg).toStringAsFixed(1);
        }
      } else {
        // Imperial -> Metric
        final ft = int.tryParse(_heightFtController.text.trim()) ?? 0;
        final inch = int.tryParse(_heightInController.text.trim()) ?? 0;
        if (ft > 0 || inch > 0) {
          final cm = UnitConverter.feetInchesToCm(ft, inch);
          _heightController.text = cm.toStringAsFixed(0);
        }
        final wLbs = parseDecimal(_weightController.text);
        if (wLbs != null && wLbs > 0) {
          _weightController.text = UnitConverter.lbsToKg(wLbs).toStringAsFixed(1);
        }
        final twLbs = parseDecimal(_targetWeightController.text);
        if (twLbs != null && twLbs > 0) {
          _targetWeightController.text = UnitConverter.lbsToKg(twLbs).toStringAsFixed(1);
        }
      }
      _unitSystem = newSystem;
    });

    context.read<UnitCubit>().setUnitSystem(newSystem);
  }

  double _getWeightInKg() {
    final val = parseDecimal(_weightController.text);
    if (val == null) return 70.0;
    return _unitSystem == UnitSystem.imperial ? UnitConverter.lbsToKg(val) : val;
  }

  double _getHeightInCm() {
    if (_unitSystem == UnitSystem.imperial) {
      final ft = int.tryParse(_heightFtController.text.trim()) ?? 0;
      final inch = int.tryParse(_heightInController.text.trim()) ?? 0;
      final cm = UnitConverter.feetInchesToCm(ft, inch);
      return cm > 0 ? cm : 170.0;
    }
    return parseDecimal(_heightController.text) ?? 170.0;
  }

  double? _getTargetWeightInKg() {
    final val = parseDecimal(_targetWeightController.text);
    if (val == null) return null;
    return _unitSystem == UnitSystem.imperial ? UnitConverter.lbsToKg(val) : val;
  }

  // ── Navigation ────────────────────────────────────────────
  void _nextStep() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_validateCurrent()) return;
    HapticFeedback.lightImpact();
    if (_currentStep < 4) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finish();
    }
  }

  void _prevStep() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentStep > 0) {
      HapticFeedback.lightImpact();
      _pageController.previousPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  bool _validateCurrent() {
    switch (_currentStep) {
      case 1:
        if (_ageController.text.trim().isEmpty) {
          _showError('Please enter your age');
          return false;
        }
        final age = int.tryParse(_ageController.text.trim());
        if (age == null || age < 10 || age > 100) {
          _showError('Please enter a valid age (10–100)');
          return false;
        }
        return true;
      case 2:
        if (_unitSystem == UnitSystem.imperial) {
          final ft = int.tryParse(_heightFtController.text.trim());
          final inch = int.tryParse(_heightInController.text.trim()) ?? 0;
          if (ft == null || ft < 3 || ft > 8 || inch < 0 || inch > 11) {
            _showError('Please enter a valid height (e.g. 5 ft 10 in)');
            return false;
          }
          final w = parseDecimal(_weightController.text);
          if (w == null || w < 65 || w > 880) {
            _showError('Please enter a valid weight (65–880 lbs)');
            return false;
          }
        } else {
          final h = parseDecimal(_heightController.text);
          final w = parseDecimal(_weightController.text);
          if (h == null || h < 100 || h > 250) {
            _showError('Please enter a valid height (100–250 cm)');
            return false;
          }
          if (w == null || w < 30 || w > 400) {
            _showError('Please enter a valid weight (30–400 kg)');
            return false;
          }
        }
        return true;
      default:
        return true;
    }
  }

  void _showError(String msg) {
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
      backgroundColor: context.auraTheme.error,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
    ));
  }

  void _finish() {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final goal = _goals[_selectedGoalIndex];
    final activity = _activities[_selectedActivityIndex];
    final age = int.tryParse(_ageController.text.trim()) ?? 25;
    final height = _getHeightInCm();
    final weight = _getWeightInKg();
    final targetWeight = _getTargetWeightInKg() ?? weight;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    String effectiveGoalId = goal.id;
    int effectiveCalorieAdjust = goal.calorieAdjust;
    if (targetWeight > weight + 1 && goal.id == 'maintain') {
      effectiveGoalId = 'gain';
      effectiveCalorieAdjust = _goals[3].calorieAdjust;
    } else if (targetWeight < weight - 1 && goal.id == 'maintain') {
      effectiveGoalId = 'lose';
      effectiveCalorieAdjust = _goals[1].calorieAdjust;
    }

    final tdee = _calcTdee(
      weight: weight,
      height: height,
      age: age,
      gender: _gender,
      multiplier: activity.multiplier,
      calorieAdjust: effectiveCalorieAdjust,
    );

    final calculatedCalories = tdee['calories'] ?? 2000;
    final calculatedProtein = tdee['protein'] ?? 150;
    final calculatedCarbs = tdee['carbs'] ?? 200;
    final calculatedFats = tdee['fats'] ?? 65;

    // Setup workout routine on backend if user kept the workout plan
    if (_includeWorkoutPlan && _selectedRoutine != null) {
      ApiClient().dio.post('/workouts/setup', data: {
        'daysPerWeek': _workoutDays,
        'splitType': _selectedRoutine!.splitType,
        'splitName': _selectedRoutine!.name,
      }).catchError((e) {
        debugPrint('⚠️ [Onboarding] Failed to setup workout routine: $e');
      });
    }

    // Update profile on the backend first, then trigger onboarding complete on success
    context.read<ProfileBloc>().add(UpdateProfileEvent(
          age: age,
          weightKg: weight,
          heightCm: height,
          targetWeightKg: targetWeight,
          gender: _gender,
          activityLevel: activity.id,
          goal: effectiveGoalId,
          dailyCalorieGoal: calculatedCalories,
          dailyProteinGoal: calculatedProtein,
          dailyCarbsGoal: calculatedCarbs,
          dailyFatsGoal: calculatedFats,
          language: isArabic ? 'ar' : 'en',
        ));
  }

  // ── Workout Plan Preview & Customization Sheet ─────────────
  void _showWorkoutPlanSheet(BuildContext context) {
    int sheetDays = _workoutDays;
    var availableRoutines = RoutineCatalogue.forDays(sheetDays);
    RoutineSuggestion sheetRoutine = _selectedRoutine ??
        (availableRoutines.isNotEmpty ? availableRoutines.first : RoutineCatalogue.forDays(4).first);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final routines = RoutineCatalogue.forDays(sheetDays);
            if (!routines.any((r) => r.splitType == sheetRoutine.splitType)) {
              sheetRoutine = routines.first;
            }

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: context.auraTheme.card,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.auraTheme.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Personalized Workout Routine',
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: context.auraTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Customize your frequency & training split',
                              style: GoogleFonts.inter(fontSize: 12.5, color: context.auraTheme.textSecondary),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: context.auraTheme.textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: context.auraTheme.border),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TRAINING FREQUENCY',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: context.auraTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [3, 4, 5, 6].map((days) {
                              final isSelected = sheetDays == days;
                              return Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: InkWell(
                                    onTap: () {
                                      setSheetState(() {
                                        sheetDays = days;
                                        final newRoutines = RoutineCatalogue.forDays(days);
                                        sheetRoutine = newRoutines.first;
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      decoration: BoxDecoration(
                                        color: isSelected ? context.auraTheme.primary : context.auraTheme.card,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                                          width: 1.5,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '$days Days',
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                          color: isSelected ? context.auraTheme.onPrimary : context.auraTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'SELECT TRAINING SPLIT',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: context.auraTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...routines.map((routine) {
                            final isSel = routine.splitType == sheetRoutine.splitType;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                onTap: () => setSheetState(() => sheetRoutine = routine),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: isSel ? context.auraTheme.primary.withOpacity(0.06) : context.auraTheme.card,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSel ? context.auraTheme.primary : context.auraTheme.border,
                                      width: isSel ? 1.8 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              routine.name,
                                              style: GoogleFonts.inter(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                color: isSel ? context.auraTheme.primary : context.auraTheme.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              routine.tagline,
                                              style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        isSel ? Icons.check_circle_rounded : Icons.radio_button_off_rounded,
                                        color: isSel ? context.auraTheme.primary : context.auraTheme.border,
                                        size: 20,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                          const SizedBox(height: 16),
                          Text(
                            'WEEKLY SCHEDULE BREAKDOWN',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: context.auraTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.auraTheme.card,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: context.auraTheme.border),
                            ),
                            child: Column(
                              children: List.generate(sheetRoutine.breakdown.length, (idx) {
                                final label = sheetRoutine.breakdown[idx];
                                final isRest = label.toLowerCase().contains('rest');
                                return Padding(
                                  padding: EdgeInsets.only(bottom: idx < sheetRoutine.breakdown.length - 1 ? 8 : 0),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isRest ? context.auraTheme.surface : context.auraTheme.primary.withOpacity(0.1),
                                        ),
                                        child: Center(
                                          child: Text(
                                            '${idx + 1}',
                                            style: GoogleFonts.inter(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isRest ? context.auraTheme.textMuted : context.auraTheme.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'Day ${idx + 1}',
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: context.auraTheme.textSecondary,
                                        ),
                                      ),
                                      const Spacer(),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isRest ? context.auraTheme.surface : context.auraTheme.surface,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: isRest ? context.auraTheme.border : context.auraTheme.primary,
                                          ),
                                        ),
                                        child: Text(
                                          label,
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: isRest ? context.auraTheme.textMuted : const Color(0xFFC25A2D),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).padding.bottom + 12),
                    decoration: BoxDecoration(
                      color: context.auraTheme.card,
                      border: Border(top: BorderSide(color: context.auraTheme.border, width: 1)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 48),
                          child: PressScale(
                              scale: 0.97,
                              child: ElevatedButton(
                                onPressed: () {
                                  setState(() {
                                    _workoutDays = sheetDays;
                                    _selectedRoutine = sheetRoutine;
                                    _includeWorkoutPlan = true;
                                  });
                                  Navigator.pop(ctx);
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: context.auraTheme.primary,
                                  foregroundColor: context.auraTheme.onPrimary,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  elevation: 0,
                                ),
                                child: Text(
                                  'Keep This Routine (${sheetRoutine.name})',
                                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                                ),
                              )),
                        ),
                        const SizedBox(height: 6),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _includeWorkoutPlan = false;
                            });
                            Navigator.pop(ctx);
                          },
                          icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Color(0xFFD32F2F)),
                          label: Text(
                            "I Don't Want a Workout Plan (Nutrition Only)",
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFD32F2F),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ── Build ─────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: context.auraTheme.background,
        body: BlocListener<ProfileBloc, ProfileState>(
          listener: (ctx, state) {
            if (state is ProfileFailure) {
              setState(() => _isSubmitting = false);
              _showError(state.message);
            }
          },
          child: SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Column(
                children: [
                  _buildHeader(),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (p) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _currentStep = p);
                      },
                      children: [
                        _buildStep1_Goal(),
                        _buildStep2_BasicInfo(),
                        _buildStep3_BodyStats(),
                        _buildStep4_Activity(),
                        _buildStep5_PlanPreview(),
                      ],
                    ),
                  ),
                  _buildBottomBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Header: Progress + Step label ─────────────────────────
  Widget _buildHeader() {
    const stepLabels = [
      'Your Goal',
      'About You',
      'Body Stats',
      'Activity',
      'Your Plan',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Progress bar
          Row(
            children: List.generate(5, (i) {
              final done = i < _currentStep;
              final active = i == _currentStep;
              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: EdgeInsets.only(right: i < 4 ? 4 : 0),
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: (done || active) ? context.auraTheme.primary : context.auraTheme.border,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Step ${_currentStep + 1} of 5',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: context.auraTheme.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    stepLabels[_currentStep],
                    key: ValueKey(_currentStep),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: context.auraTheme.primary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Bottom navigation bar ──────────────────────────────────
  Widget _buildBottomBar() {
    final isFirst = _currentStep == 0;
    final isLast = _currentStep == 4;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      decoration: BoxDecoration(
        color: context.auraTheme.background,
        border: Border(top: BorderSide(color: context.auraTheme.border, width: 1)),
      ),
      child: Row(
        children: [
          if (!isFirst)
            Expanded(
              flex: 2,
              child: PressScale(
                  scale: 0.97,
                  child: OutlinedButton(
                    onPressed: _prevStep,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: context.auraTheme.border, width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(
                      'Back',
                      style: GoogleFonts.inter(
                        color: context.auraTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  )),
            )
          else
            const Spacer(flex: 2),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: _PrimaryButton(
              label: isLast ? 'Start My Journey 🚀' : 'Continue',
              isLoading: _isSubmitting && isLast,
              onTap: _nextStep,
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 1 — Goal Selection
  // ══════════════════════════════════════════════════════════

  Widget _buildStep1_Goal() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _StepTitle(
            emoji: '🎯',
            title: 'What\'s your main goal?',
            subtitle: 'We\'ll build your personal plan around this.',
          ),
          const SizedBox(height: 24),
          ...List.generate(_goals.length, (i) {
            final g = _goals[i];
            final isSelected = _selectedGoalIndex == i;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _GoalCard(
                goal: g,
                isSelected: isSelected,
                onTap: () => setState(() => _selectedGoalIndex = i),
              ),
            );
          }),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 2 — Basic Info (Age + Gender)
  // ══════════════════════════════════════════════════════════

  Widget _buildStep2_BasicInfo() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _StepTitle(
            emoji: '👤',
            title: 'Tell us about yourself',
            subtitle: 'Your age and gender help calculate your calorie needs accurately.',
          ),
          const SizedBox(height: 32),

          // Age
          _FieldLabel('How old are you?'),
          const SizedBox(height: 10),
          _NumberField(
            controller: _ageController,
            hint: 'e.g. 25',
            suffix: 'years',
          ),
          const SizedBox(height: 28),

          // Gender
          _FieldLabel('Biological sex'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _GenderCard(
                  label: 'Male',
                  emoji: '♂️',
                  isSelected: _gender == 'male',
                  onTap: () => setState(() => _gender = 'male'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _GenderCard(
                  label: 'Female',
                  emoji: '♀️',
                  isSelected: _gender == 'female',
                  onTap: () => setState(() => _gender = 'female'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Used for calorie calculations only. Not shared.',
            style: GoogleFonts.inter(fontSize: 11, color: context.auraTheme.textMuted),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 3 — Body Stats & Unit Selector
  // ══════════════════════════════════════════════════════════

  Widget _buildStep3_BodyStats() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _StepTitle(
            emoji: '📏',
            title: 'Your body stats',
            subtitle: 'Used to calculate your personalized daily calorie target.',
          ),
          const SizedBox(height: 20),

          // Unit Switcher Toggle
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.auraTheme.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _UnitToggleTab(
                    label: 'Metric (kg / cm)',
                    isSelected: _unitSystem == UnitSystem.metric,
                    onTap: () => _onUnitSystemChanged(UnitSystem.metric),
                  ),
                ),
                Expanded(
                  child: _UnitToggleTab(
                    label: 'Imperial (lbs / ft)',
                    isSelected: _unitSystem == UnitSystem.imperial,
                    onTap: () => _onUnitSystemChanged(UnitSystem.imperial),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          if (_unitSystem == UnitSystem.metric) ...[
            // Height + Weight (Metric)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('Height'),
                      const SizedBox(height: 10),
                      _NumberField(
                        controller: _heightController,
                        hint: '175',
                        suffix: 'cm',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('Current Weight'),
                      const SizedBox(height: 10),
                      _NumberField(
                        controller: _weightController,
                        hint: '75',
                        suffix: 'kg',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Target Weight (optional)
            _FieldLabel('Target Weight (optional)'),
            const SizedBox(height: 10),
            _NumberField(
              controller: _targetWeightController,
              hint: 'e.g. 70',
              suffix: 'kg',
            ),
          ] else ...[
            // Height (Feet + Inches)
            _FieldLabel('Height'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _NumberField(
                    controller: _heightFtController,
                    hint: '5',
                    suffix: 'ft',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _NumberField(
                    controller: _heightInController,
                    hint: '10',
                    suffix: 'in',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Weight & Target Weight (Imperial)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('Current Weight'),
                      const SizedBox(height: 10),
                      _NumberField(
                        controller: _weightController,
                        hint: '165',
                        suffix: 'lbs',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('Target Weight'),
                      const SizedBox(height: 10),
                      _NumberField(
                        controller: _targetWeightController,
                        hint: 'e.g. 155',
                        suffix: 'lbs',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Text(
            'Helps us estimate how long your journey will take.',
            style: GoogleFonts.inter(fontSize: 11, color: context.auraTheme.textMuted),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 4 — Activity Level
  // ══════════════════════════════════════════════════════════

  Widget _buildStep4_Activity() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _StepTitle(
            emoji: '🏋️',
            title: 'How active are you?',
            subtitle: 'Include all workouts and physical activity on a typical week.',
          ),
          const SizedBox(height: 24),
          ...List.generate(_activities.length, (i) {
            final a = _activities[i];
            final isSelected = _selectedActivityIndex == i;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ActivityCard(
                activity: a,
                isSelected: isSelected,
                onTap: () {
                  setState(() {
                    _selectedActivityIndex = i;
                    final suggestedDays = i >= 3 ? 5 : (i >= 2 ? 4 : 3);
                    _workoutDays = suggestedDays;
                    final suggestions = RoutineCatalogue.forDays(suggestedDays);
                    if (suggestions.isNotEmpty) {
                      _selectedRoutine = suggestions.first;
                    }
                  });
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 5 — Plan Preview
  // ══════════════════════════════════════════════════════════

  Widget _buildStep5_PlanPreview() {
    final weight = _getWeightInKg();
    final height = _getHeightInCm();
    final age = int.tryParse(_ageController.text.trim()) ?? 25;
    var goal = _goals[_selectedGoalIndex];
    final activity = _activities[_selectedActivityIndex];
    final targetW = _getTargetWeightInKg();

    bool isAutoAdjusted = false;
    String autoAdjustMessage = '';

    final currentWeightFormatted = UnitConverter.formatWeight(weight, _unitSystem);
    final targetWeightFormatted = targetW != null ? UnitConverter.formatWeight(targetW, _unitSystem) : '';

    if (targetW != null) {
      if (targetW > weight + 1 && goal.id == 'maintain') {
        goal = _goals[3]; // Gain Muscle Slowly (+200 kcal)
        isAutoAdjusted = true;
        autoAdjustMessage =
            'Since your target weight ($targetWeightFormatted) is higher than current weight ($currentWeightFormatted), we automatically set your plan to Gain Muscle (+200 kcal surplus).';
      } else if (targetW < weight - 1 && goal.id == 'maintain') {
        goal = _goals[1]; // Lose Weight Slowly (-300 kcal)
        isAutoAdjusted = true;
        autoAdjustMessage =
            'Since your target weight ($targetWeightFormatted) is lower than current weight ($currentWeightFormatted), we automatically set your plan to Lose Weight (-300 kcal deficit).';
      }
    }

    final tdee = _calcTdee(
      weight: weight,
      height: height,
      age: age,
      gender: _gender,
      multiplier: activity.multiplier,
      calorieAdjust: goal.calorieAdjust,
    );

    final workoutSplit = _suggestWorkoutSplit(
      activity.id,
      _selectedActivityIndex >= 3 ? 5 : (_selectedActivityIndex >= 2 ? 4 : _selectedActivityIndex + 1),
    );

    String? timelineText;
    if (targetW != null && targetW != weight && goal.calorieAdjust != 0) {
      final diff = (weight - targetW).abs();
      final weeklyLossKg = goal.calorieAdjust.abs() / 7700.0 * 7;
      final weeks = (diff / weeklyLossKg).round();
      timelineText = 'Estimated $weeks weeks to reach $targetWeightFormatted';
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          _StepTitle(
            emoji: '✨',
            title: 'Your Personal Plan',
            subtitle: 'Tailored for your fitness goals & metabolic profile',
          ),
          const SizedBox(height: 20),

          if (isAutoAdjusted) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF2196F3).withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF2196F3).withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Text('💡', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      autoAdjustMessage,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: context.auraTheme.textPrimary,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Main calories card
          _PlanCalorieCard(
            calories: tdee['calories']!,
            goalLabel: goal.label,
            goalEmoji: goal.emoji,
            goalAccent: goal.accent(context),
            calorieAdjust: goal.calorieAdjust,
          ),
          const SizedBox(height: 14),

          // Macros row
          Row(
            children: [
              Expanded(
                  child:
                      _MacroTile(label: 'Protein', value: tdee['protein']!, unit: 'g', color: const Color(0xFF2196F3))),
              const SizedBox(width: 10),
              Expanded(
                  child: _MacroTile(label: 'Carbs', value: tdee['carbs']!, unit: 'g', color: const Color(0xFFFFC107))),
              const SizedBox(width: 10),
              Expanded(
                  child: _MacroTile(label: 'Fats', value: tdee['fats']!, unit: 'g', color: const Color(0xFFFF5722))),
            ],
          ),
          const SizedBox(height: 14),

          // Workout suggestion card
          _WorkoutSuggestionCard(
            isIncluded: _includeWorkoutPlan,
            split: _selectedRoutine != null ? '${_selectedRoutine!.name} · ${_workoutDays}×/week' : workoutSplit,
            activityLabel: activity.label,
            onTap: () => _showWorkoutPlanSheet(context),
          ),
          const SizedBox(height: 14),

          // Timeline (optional)
          if (timelineText != null) ...[
            _TimelineCard(text: timelineText),
            const SizedBox(height: 14),
          ],

          // TDEE info
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.auraTheme.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.auraTheme.border),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, color: context.auraTheme.primary, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'BMR: ${tdee['bmr']} kcal/day · TDEE: ${tdee['tdee']} kcal/day',
                    style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'These numbers are automatically saved to your account and update your daily targets.',
            style: GoogleFonts.inter(fontSize: 11, color: context.auraTheme.textMuted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// REUSABLE WIDGETS
// ══════════════════════════════════════════════════════════════

class _StepTitle extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  const _StepTitle({required this.emoji, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 40)),
        const SizedBox(height: 12),
        Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 26,
            fontWeight: FontWeight.w900,
            color: context.auraTheme.textPrimary,
            letterSpacing: -0.5,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: GoogleFonts.inter(fontSize: 14, color: context.auraTheme.textSecondary, height: 1.5),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;
  const _FieldLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: context.auraTheme.textSecondary,
        letterSpacing: 0.3,
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String suffix;
  const _NumberField({required this.controller, required this.hint, required this.suffix});

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: GoogleFonts.inter(
        color: context.auraTheme.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: 16,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(color: context.auraTheme.textMuted, fontWeight: FontWeight.w500),
        suffixText: suffix,
        suffixStyle: GoogleFonts.inter(color: context.auraTheme.primary, fontWeight: FontWeight.w700, fontSize: 14),
        filled: true,
        fillColor: context.auraTheme.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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

class _UnitToggleTab extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  const _UnitToggleTab({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? context.auraTheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isSelected ? context.auraTheme.onPrimary : context.auraTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _GenderCard extends StatelessWidget {
  final String label;
  final String emoji;
  final bool isSelected;
  final VoidCallback onTap;
  const _GenderCard({
    required this.label,
    required this.emoji,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isSelected ? Color.alphaBlend(context.auraTheme.primary.withOpacity(0.08), context.auraTheme.card) : context.auraTheme.card,
          border: Border.all(
            color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(height: 8),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? context.auraTheme.primary : context.auraTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final _GoalOption goal;
  final bool isSelected;
  final VoidCallback onTap;
  const _GoalCard({required this.goal, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isSelected ? Color.alphaBlend(goal.accent(context).withOpacity(0.10), context.auraTheme.card) : context.auraTheme.card,
          border: Border.all(
            color: isSelected ? goal.accent(context) : context.auraTheme.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: goal.accent(context).withOpacity(0.15),
              ),
              child: Center(child: Text(goal.emoji, style: const TextStyle(fontSize: 22))),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    goal.label,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? goal.accent(context) : context.auraTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    goal.subtitle,
                    style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? goal.accent(context) : Colors.transparent,
                border: Border.all(
                  color: isSelected ? goal.accent(context) : context.auraTheme.border,
                  width: 2,
                ),
              ),
              child: isSelected ? Icon(Icons.check_rounded, color: context.auraTheme.onPrimary, size: 14) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  final _ActivityOption activity;
  final bool isSelected;
  final VoidCallback onTap;
  const _ActivityCard({required this.activity, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isSelected ? Color.alphaBlend(context.auraTheme.primary.withOpacity(0.08), context.auraTheme.card) : context.auraTheme.card,
          border: Border.all(
            color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Text(activity.emoji, style: const TextStyle(fontSize: 26)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activity.label,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? context.auraTheme.primary : context.auraTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    activity.frequency,
                    style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? context.auraTheme.primary : Colors.transparent,
                border: Border.all(
                  color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                  width: 2,
                ),
              ),
              child: isSelected ? Icon(Icons.check_rounded, color: context.auraTheme.onPrimary, size: 14) : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Plan Preview Widgets ──────────────────────────────────────

class _PlanCalorieCard extends StatelessWidget {
  final int calories;
  final String goalLabel;
  final String goalEmoji;
  final Color goalAccent;
  final int calorieAdjust;
  const _PlanCalorieCard({
    required this.calories,
    required this.goalLabel,
    required this.goalEmoji,
    required this.goalAccent,
    required this.calorieAdjust,
  });

  Widget _buildAdjustmentPill(BuildContext context) {
    final String text;
    final Color bg;
    final Color border;
    final Color fg;
    final IconData icon;

    if (calorieAdjust > 0) {
      text = '+$calorieAdjust kcal Surplus';
      bg = context.auraTheme.surface;
      border = context.auraTheme.primary;
      fg = context.auraTheme.primary;
      icon = Icons.trending_up_rounded;
    } else if (calorieAdjust < 0) {
      text = '-${calorieAdjust.abs()} kcal Deficit';
      bg = context.auraTheme.surface;
      border = context.auraTheme.primary;
      fg = context.auraTheme.primary;
      icon = Icons.trending_down_rounded;
    } else {
      text = 'Maintenance';
      bg = context.auraTheme.surface;
      border = context.auraTheme.border;
      fg = context.auraTheme.textSecondary;
      icon = Icons.horizontal_rule_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Color.alphaBlend(context.auraTheme.primary.withOpacity(0.08), context.auraTheme.card),
        border: Border.all(color: context.auraTheme.primary.withOpacity(0.3), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(goalEmoji, style: const TextStyle(fontSize: 19)),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        goalLabel,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: context.auraTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildAdjustmentPill(context),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$calories',
                style: GoogleFonts.inter(
                  fontSize: 52,
                  fontWeight: FontWeight.w900,
                  color: context.auraTheme.primary,
                  letterSpacing: -2,
                  height: 1.0,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8, left: 6),
                child: Text(
                  'kcal/day',
                  style: GoogleFonts.inter(fontSize: 16, color: context.auraTheme.textSecondary, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Your personalised daily calorie target',
            style: GoogleFonts.inter(fontSize: 13, color: context.auraTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _MacroTile extends StatelessWidget {
  final String label;
  final int value;
  final String unit;
  final Color color;
  const _MacroTile({required this.label, required this.value, required this.unit, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: context.auraTheme.card,
        border: Border.all(color: context.auraTheme.border),
      ),
      child: Column(
        children: [
          Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: color,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '$value',
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: context.auraTheme.textPrimary,
              letterSpacing: -0.5,
            ),
          ),
          Text(
            unit,
            style: GoogleFonts.inter(fontSize: 11, color: color, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 11, color: context.auraTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _WorkoutSuggestionCard extends StatelessWidget {
  final bool isIncluded;
  final String split;
  final String activityLabel;
  final VoidCallback onTap;

  const _WorkoutSuggestionCard({
    required this.isIncluded,
    required this.split,
    required this.activityLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (!isIncluded) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: context.auraTheme.card,
              border: Border.all(color: context.auraTheme.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.auraTheme.surface,
                  ),
                  child: const Center(child: Text('🥗', style: TextStyle(fontSize: 22))),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Workout Plan',
                        style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Nutrition Only (No Workout Plan)',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.auraTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tap to add a workout routine',
                        style: GoogleFonts.inter(fontSize: 11.5, color: context.auraTheme.primary, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: context.auraTheme.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.auraTheme.primary.withOpacity(0.3)),
                  ),
                  child: Text(
                    '+ Add',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: context.auraTheme.card,
            border: Border.all(color: context.auraTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF7C4DFF), Color(0xFF3F51B5)],
                  ),
                ),
                child: const Center(child: Text('🏋️', style: TextStyle(fontSize: 22))),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Suggested Workout Plan',
                          style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.textSecondary, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: context.auraTheme.surface,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Active',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: context.auraTheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      split,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: context.auraTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$activityLabel · Tap to preview or change',
                      style: GoogleFonts.inter(fontSize: 12, color: context.auraTheme.primary, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, color: context.auraTheme.textMuted, size: 14),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineCard extends StatelessWidget {
  final String text;
  const _TimelineCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: const Color(0xFFE19D80).withOpacity(0.08),
        border: Border.all(color: const Color(0xFFE19D80).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.timeline_rounded, color: Color(0xFFE19D80), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFFE19D80),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Primary CTA Button ─────────────────────────────────────────
class _PrimaryButton extends StatefulWidget {
  final String label;
  final VoidCallback onTap;
  final bool isLoading;
  const _PrimaryButton({required this.label, required this.onTap, this.isLoading = false});

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 100));
    _scale = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) {
        _ctrl.reverse();
        widget.onTap();
      },
      onTapCancel: () => _ctrl.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: context.auraTheme.primary,
          ),
          child: Center(
            child: widget.isLoading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(context.auraTheme.onPrimary),
                    ),
                  )
                : Text(
                    widget.label,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: context.auraTheme.onPrimary,
                      letterSpacing: 0.2,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
