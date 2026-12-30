// lib/features/profile/presentation/onboarding_screen.dart
// First-time setup: only what the calorie target needs, then the first scan.
//
// Steps:
//   0  Goal (a tap moves on)
//   1  About you (sex, age, height, weight)
//   2  Activity level (a tap moves on)
//   3  Daily target + "Scan your first meal"

import '../../../core/widgets/press_scale.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/number_input.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../core/cubit/unit_cubit.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import '../../calorie_tracker/presentation/home_shell_screen.dart';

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

  /// The step and answers so far, so closing the app does not lose them. Wiped
  /// with the rest of the personal data when someone else signs in.
  static const draftKey = 'onboarding_draft';

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with TickerProviderStateMixin {
  final _pageController = PageController();
  int _currentStep = 0;

  FirstScan? _firstScan; // the choice being saved

  // ── Goal ──────────────────────────────────────────────────
  int? _selectedGoalIndex;

  // ── About You ─────────────────────────────────────────────
  final _ageController = TextEditingController(text: '');
  String? _gender;
  UnitSystem _unitSystem = UnitSystem.metric;
  final _heightController = TextEditingController(text: '');
  final _heightFtController = TextEditingController(text: '');
  final _heightInController = TextEditingController(text: '');
  final _weightController = TextEditingController(text: '');
  final _ageFocus = FocusNode();
  final _heightFocus = FocusNode(); // cm, or feet
  final _inchesFocus = FocusNode();
  final _weightFocus = FocusNode();

  // ── Activity ──────────────────────────────────────────────
  int? _selectedActivityIndex;

  // ── Animation ─────────────────────────────────────────────
  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..forward();
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final currentUnit = context.read<UnitCubit>().state;
        setState(() => _unitSystem = currentUnit);
        unawaited(_restoreDraft());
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
    _ageFocus.dispose();
    _heightFocus.dispose();
    _inchesFocus.dispose();
    _weightFocus.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  // ── Draft ─────────────────────────────────────────────────
  Map<String, TextEditingController> get _draftFields => {
        'age': _ageController,
        'height': _heightController,
        'feet': _heightFtController,
        'inches': _heightInController,
        'weight': _weightController,
      };

  Future<void> _saveDraft(int step) async {
    final draft = jsonEncode({
      'step': step,
      'goal': _selectedGoalIndex,
      'gender': _gender,
      'units': _unitSystem.name,
      'activity': _selectedActivityIndex,
      for (final field in _draftFields.entries) field.key: field.value.text,
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(OnboardingScreen.draftKey, draft);
    } catch (e) {
      debugPrint('Could not keep the setup answers: $e');
    }
  }

  /// Reopens setup where it was left. Starts from the beginning if the answers
  /// are missing or no longer fit.
  Future<void> _restoreDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(OnboardingScreen.draftKey);
      if (stored == null || !mounted) return;
      final draft = jsonDecode(stored) as Map<String, dynamic>;
      final step = draft['step'] as int;
      final goal = draft['goal'] as int?;
      final gender = draft['gender'] as String?;
      final activity = draft['activity'] as int?;
      final units = UnitSystem.values.byName(draft['units'] as String);
      final texts = {
        for (final key in _draftFields.keys) key: draft[key] as String,
      };
      if (step < 1 ||
          step > 3 ||
          goal == null ||
          goal < 0 ||
          goal >= _goals.length ||
          (step >= 2 && gender == null) ||
          (step == 3 && activity == null) ||
          (activity != null && (activity < 0 || activity >= _activities.length))) {
        return;
      }
      setState(() {
        _selectedGoalIndex = goal;
        _gender = gender;
        _selectedActivityIndex = activity;
        _unitSystem = units;
        _draftFields.forEach((key, field) => field.text = texts[key]!);
      });
      _pageController.jumpToPage(step);
    } catch (e) {
      debugPrint('Could not read the setup answers: $e');
    }
  }

  Future<void> _clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(OnboardingScreen.draftKey);
    } catch (e) {
      debugPrint('Could not remove the setup answers: $e');
    }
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

  // ── Navigation ────────────────────────────────────────────
  /// Always a fixed step, so a double tap can't skip one.
  void _goTo(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    unawaited(_saveDraft(step));
    _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeInOutCubic,
    );
  }

  void _submitAboutYou() {
    if (_validateAboutYou()) _goTo(2);
  }

  /// Moves to [next] once [length] digits are in, unless it is already filled.
  /// The iPhone number pad has no Next key.
  void _advance(String text, int length, FocusNode next, TextEditingController nextField) {
    if (text.trim().length >= length && nextField.text.isEmpty) next.requestFocus();
  }

  bool _validateAboutYou() {
    if (_gender == null) {
      _showError('Please choose male or female');
      return false;
    }
    final age = int.tryParse(_ageController.text.trim());
    if (age == null || age < 10 || age > 100) {
      _showError('Please enter a valid age (10–100)');
      return false;
    }
    final w = parseDecimal(_weightController.text);
    if (_unitSystem == UnitSystem.imperial) {
      final ft = int.tryParse(_heightFtController.text.trim());
      final inch = int.tryParse(_heightInController.text.trim()) ?? 0;
      if (ft == null || ft < 3 || ft > 8 || inch < 0 || inch > 11) {
        _showError('Please enter a valid height (e.g. 5 ft 10 in)');
        return false;
      }
      if (w == null || w < 65 || w > 880) {
        _showError('Please enter a valid weight (65–880 lbs)');
        return false;
      }
    } else {
      final h = parseDecimal(_heightController.text);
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

  Map<String, int> _target() {
    return _calcTdee(
      weight: _getWeightInKg(),
      height: _getHeightInCm(),
      age: int.tryParse(_ageController.text.trim()) ?? 25,
      gender: _gender ?? 'male',
      multiplier: _activities[_selectedActivityIndex ?? 0].multiplier,
      calorieAdjust: _goals[_selectedGoalIndex ?? 2].calorieAdjust,
    );
  }

  /// Saves the target. Today then opens and starts [choice].
  Future<void> _finish(FirstScan choice) async {
    if (_firstScan != null) return;
    HapticFeedback.lightImpact();
    setState(() => _firstScan = choice);

    final profile = context.read<ProfileBloc>();
    final target = _target();
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    HomeShellScreen.firstScan = choice;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(HomeShellScreen.askNotificationsAfterMealKey, true);
    } catch (_) {}
    profile.add(UpdateProfileEvent(
      age: int.tryParse(_ageController.text.trim()),
      weightKg: _getWeightInKg(),
      heightCm: _getHeightInCm(),
      gender: _gender,
      activityLevel: _activities[_selectedActivityIndex!].id,
      goal: _goals[_selectedGoalIndex!].id,
      dailyCalorieGoal: target['calories'],
      dailyProteinGoal: target['protein'],
      dailyCarbsGoal: target['carbs'],
      dailyFatsGoal: target['fats'],
      language: isArabic ? 'ar' : 'en',
    ));
  }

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
              HomeShellScreen.firstScan = null;
              setState(() => _firstScan = null);
              _showError(state.message);
            } else if (state is ProfileLoaded && state.isOnboardingCompleted) {
              unawaited(_clearDraft());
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
                        _buildGoal(),
                        _buildAboutYou(),
                        _buildActivity(),
                        _buildTarget(),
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
      'Activity',
      'Your Target',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Progress bar
          Row(
            children: List.generate(4, (i) {
              final done = i < _currentStep;
              final active = i == _currentStep;
              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: EdgeInsets.only(right: i < 3 ? 4 : 0),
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
                'Step ${_currentStep + 1} of 4',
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
    if (_currentStep == 0) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      decoration: BoxDecoration(
        color: context.auraTheme.background,
        border: Border(top: BorderSide(color: context.auraTheme.border, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: PressScale(
                scale: 0.97,
                child: OutlinedButton(
                  onPressed: _firstScan != null ? null : () => _goTo(_currentStep - 1),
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
          ),
          const SizedBox(width: 12),
          // Only "About you" needs a button: the other steps move on by themselves.
          Expanded(
            flex: 4,
            child: _currentStep == 1
                ? _PrimaryButton(label: 'Continue', onTap: _submitAboutYou)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 0 — Goal
  // ══════════════════════════════════════════════════════════

  Widget _buildGoal() {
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
                onTap: () {
                  setState(() => _selectedGoalIndex = i);
                  _goTo(1);
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 1 — About You
  // ══════════════════════════════════════════════════════════

  void _selectGender(String gender) {
    setState(() => _gender = gender);
    if (_ageController.text.isEmpty) _ageFocus.requestFocus();
  }

  Widget _buildAboutYou() {
    final metric = _unitSystem == UnitSystem.metric;
    Widget labelled(String label, Widget field) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [_FieldLabel(label), const SizedBox(height: 8), field],
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          const _StepTitle(
            title: 'About you',
            subtitle: 'Used only to work out your calories. Not shared.',
          ),
          const SizedBox(height: 20),
          const _FieldLabel('Biological sex'),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (value, label) in const [('male', 'Male'), ('female', 'Female')]) ...[
                if (value == 'female') const SizedBox(width: 12),
                Expanded(
                  child: _GenderCard(
                    label: label,
                    isSelected: _gender == value,
                    onTap: () => _selectGender(value),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              labelled(
                'Age',
                _NumberField(
                  controller: _ageController,
                  focusNode: _ageFocus,
                  hint: '25',
                  suffix: 'years',
                  onChanged: (v) => _advance(
                      v, 2, _heightFocus, metric ? _heightController : _heightFtController),
                  onSubmitted: _heightFocus.requestFocus,
                ),
              ),
              const SizedBox(width: 14),
              if (metric)
                labelled(
                  'Height',
                  _NumberField(
                    controller: _heightController,
                    focusNode: _heightFocus,
                    hint: '175',
                    suffix: 'cm',
                    onChanged: (v) => _advance(v, 3, _weightFocus, _weightController),
                    onSubmitted: _weightFocus.requestFocus,
                  ),
                )
              else ...[
                labelled(
                  'Height',
                  _NumberField(
                    controller: _heightFtController,
                    focusNode: _heightFocus,
                    hint: '5',
                    suffix: 'ft',
                    onChanged: (v) => _advance(v, 1, _inchesFocus, _heightInController),
                    onSubmitted: _inchesFocus.requestFocus,
                  ),
                ),
                const SizedBox(width: 14),
                labelled(
                  '',
                  _NumberField(
                    controller: _heightInController,
                    focusNode: _inchesFocus,
                    hint: '10',
                    suffix: 'in',
                    // 2–9 can only be a whole answer; 1 may become 10 or 11.
                    onChanged: (v) =>
                        _advance(v, v == '1' ? 2 : 1, _weightFocus, _weightController),
                    onSubmitted: _weightFocus.requestFocus,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              labelled(
                'Weight',
                _NumberField(
                  controller: _weightController,
                  focusNode: _weightFocus,
                  hint: metric ? '75' : '165',
                  suffix: metric ? 'kg' : 'lbs',
                  isLast: true,
                  onSubmitted: _weightFocus.unfocus,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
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
                    isSelected: metric,
                    onTap: () => _onUnitSystemChanged(UnitSystem.metric),
                  ),
                ),
                Expanded(
                  child: _UnitToggleTab(
                    label: 'Imperial (lbs / ft)',
                    isSelected: !metric,
                    onTap: () => _onUnitSystemChanged(UnitSystem.imperial),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 2 — Activity Level
  // ══════════════════════════════════════════════════════════

  Widget _buildActivity() {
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
                  setState(() => _selectedActivityIndex = i);
                  _goTo(3);
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // STEP 3 — Daily Target + First Scan
  // ══════════════════════════════════════════════════════════

  Widget _buildTarget() {
    final t = context.auraTheme;
    final goal = _goals[_selectedGoalIndex ?? 2];
    final target = _target();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _PlanCalorieCard(
            calories: target['calories']!,
            goalLabel: goal.label,
            goalEmoji: goal.emoji,
            goalAccent: goal.accent(context),
            calorieAdjust: goal.calorieAdjust,
          ),
          const SizedBox(height: 10),
          Text(
            'Protein ${target['protein']} g · Carbs ${target['carbs']} g · Fats ${target['fats']} g',
            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: t.textSecondary),
          ),
          const SizedBox(height: 24),
          const _StepTitle(
            title: 'Scan your first meal',
            subtitle: 'Aura estimates the calories and macros from one photo.',
          ),
          const SizedBox(height: 14),
          for (final (choice, icon, title, subtitle) in const [
            (FirstScan.camera, Icons.photo_camera_rounded, 'Take a photo', 'Your plate, right now'),
            (FirstScan.gallery, Icons.photo_library_rounded, 'Pick from gallery', 'A photo you already have'),
            (FirstScan.sample, Icons.restaurant_rounded, 'Try a sample meal', 'See how it works. Nothing is saved'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _FirstScanCard(
                icon: icon,
                title: title,
                subtitle: subtitle,
                isLoading: _firstScan == choice,
                onTap: _firstScan == null ? () => _finish(choice) : null,
              ),
            ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// REUSABLE WIDGETS
// ══════════════════════════════════════════════════════════════

class _StepTitle extends StatelessWidget {
  final String? emoji;
  final String title;
  final String subtitle;
  const _StepTitle({this.emoji, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (emoji != null) ...[
          Text(emoji!, style: const TextStyle(fontSize: 40)),
          const SizedBox(height: 12),
        ],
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
  final FocusNode focusNode;
  final bool isLast;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  const _NumberField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.suffix,
    this.isLast = false,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: isLast ? TextInputAction.done : TextInputAction.next,
      onChanged: onChanged,
      // Replaces the default, which would also move the focus by itself. An
      // empty field keeps it: typing already moved on, so a habitual Next
      // would skip this field.
      onEditingComplete: () {
        if (controller.text.trim().isNotEmpty) onSubmitted?.call();
      },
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
  final bool isSelected;
  final VoidCallback onTap;
  const _GenderCard({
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
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isSelected ? Color.alphaBlend(context.auraTheme.primary.withOpacity(0.08), context.auraTheme.card) : context.auraTheme.card,
          border: Border.all(
            color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? context.auraTheme.primary : context.auraTheme.textPrimary,
            ),
          ),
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
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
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

/// One of the three ways to make the first scan.
class _FirstScanCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isLoading;
  final VoidCallback? onTap;
  const _FirstScanCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return PressScale(
      scale: 0.98,
      child: Material(
        color: t.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: t.primary),
          title: Text(title,
              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: t.textPrimary)),
          subtitle: Text(subtitle, style: GoogleFonts.inter(fontSize: 12.5, color: t.textSecondary)),
          trailing: isLoading
              ? SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: t.primary))
              : Icon(Icons.chevron_right_rounded, color: t.textMuted),
        ),
      ),
    );
  }
}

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
