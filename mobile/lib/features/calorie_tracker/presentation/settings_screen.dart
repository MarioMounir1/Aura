// lib/features/calorie_tracker/presentation/settings_screen.dart
// Modernized Profile & Settings Screen for Aura (Mint & Forest Green UI Redesign)

import 'package:aura/features/calorie_tracker/presentation/widgets/widget_tip.dart';
import '../../../core/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_cubit.dart';
import '../../../core/cubit/unit_cubit.dart';
import '../../../core/utils/number_input.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../l10n/app_localizations.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_event.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../auth/presentation/bloc/auth_event.dart';
import '../../premium/data/services/purchase_service.dart';
import '../../../core/services/notification_service.dart';
import 'widgets/app_update_line.dart';
import 'widgets/follow_aura_tile.dart';
import 'widgets/health_sync_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  // Form field controllers
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _weightController = TextEditingController();
  final _targetWeightController = TextEditingController();
  final _heightController = TextEditingController();
  final _inchesController = TextEditingController();
  final _calorieGoalController = TextEditingController();
  final _waterGoalController = TextEditingController();

  // The profile the form shows, and the text that was put in each field for it.
  Map<String, dynamic> _user = const {};
  UnitSystem _units = UnitSystem.metric;
  final Map<TextEditingController, String> _filled = {};
  bool _isFilling = false;

  String _gender = 'male';
  String _activityLevel = 'moderate';
  String _goal = 'maintain';
  bool _isInitialized = false;
  bool _hasUnsavedChanges = false;
  bool _isPersonalInfoExpanded = false;

  // Push Notification Preferences
  bool _isLoadingNotificationPrefs = false;
  bool _notifyWorkoutReminders = true;
  bool _notifyMealReminders = true;
  bool _notifyHydrationReminders = true;
  bool _notifyStreakProtection = true;
  bool _notifyWeeklyRecap = true;
  bool _notifyAiCoachInsights = true;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _nameController,
      _ageController,
      _weightController,
      _targetWeightController,
      _heightController,
      _inchesController,
      _calorieGoalController,
    ]) {
      controller.addListener(_onFieldChanged);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ProfileBloc>().add(LoadProfile());
        _loadNotificationPreferences();
      }
    });
  }

  Future<void> _loadNotificationPreferences() async {
    setState(() => _isLoadingNotificationPrefs = true);
    final prefs = await NotificationService().getPreferences();
    if (mounted && prefs != null) {
      setState(() {
        _notifyWorkoutReminders = prefs['notifyWorkoutReminders'] ?? true;
        _notifyMealReminders = prefs['notifyMealReminders'] ?? true;
        _notifyHydrationReminders = prefs['notifyHydrationReminders'] ?? true;
        _notifyStreakProtection = prefs['notifyStreakProtection'] ?? true;
        _notifyWeeklyRecap = prefs['notifyWeeklyRecap'] ?? true;
        _notifyAiCoachInsights = prefs['notifyAiCoachInsights'] ?? true;
        _isLoadingNotificationPrefs = false;
      });
    } else if (mounted) {
      setState(() => _isLoadingNotificationPrefs = false);
    }
  }

  Future<void> _updateNotificationPreference(String key, bool value) async {
    setState(() {
      switch (key) {
        case 'notifyWorkoutReminders':
          _notifyWorkoutReminders = value;
          break;
        case 'notifyMealReminders':
          _notifyMealReminders = value;
          break;
        case 'notifyHydrationReminders':
          _notifyHydrationReminders = value;
          break;
        case 'notifyStreakProtection':
          _notifyStreakProtection = value;
          break;
        case 'notifyWeeklyRecap':
          _notifyWeeklyRecap = value;
          break;
        case 'notifyAiCoachInsights':
          _notifyAiCoachInsights = value;
          break;
      }
    });

    final success = await NotificationService().updatePreferences({key: value});
    if (!success && mounted) {
      setState(() {
        switch (key) {
          case 'notifyWorkoutReminders':
            _notifyWorkoutReminders = !value;
            break;
          case 'notifyMealReminders':
            _notifyMealReminders = !value;
            break;
          case 'notifyHydrationReminders':
            _notifyHydrationReminders = !value;
            break;
          case 'notifyStreakProtection':
            _notifyStreakProtection = !value;
            break;
          case 'notifyWeeklyRecap':
            _notifyWeeklyRecap = !value;
            break;
          case 'notifyAiCoachInsights':
            _notifyAiCoachInsights = !value;
            break;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update notification setting.'),
          backgroundColor: context.auraTheme.error,
        ),
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _weightController.dispose();
    _targetWeightController.dispose();
    _heightController.dispose();
    _inchesController.dispose();
    _calorieGoalController.dispose();
    _waterGoalController.dispose();
    super.dispose();
  }

  /// Puts [user] in the form, in [units]. Runs again whenever the profile
  /// changes elsewhere (a new diet plan, a weigh-in), so that saving never sends
  /// old values back. What the user is still editing stays as they typed it.
  void _showProfile(Map<String, dynamic> user, UnitSystem units) {
    final weightKg = _isEdited(_weightController) ? _typedWeightKg() : null;
    final targetKg =
        _isEdited(_targetWeightController) ? _typedTargetWeightKg() : null;
    final heightCm = _isEdited(_heightController) || _isEdited(_inchesController)
        ? _typedHeightCm()
        : null;
    String or(Object? value, String other) => (value ?? other).toString();

    if (!_hasUnsavedChanges || _gender == or(_user['gender'], 'male')) {
      _gender = or(user['gender'], 'male');
    }
    if (!_hasUnsavedChanges ||
        _activityLevel == or(_user['activityLevel'], 'moderate')) {
      _activityLevel = or(user['activityLevel'], 'moderate');
    }
    if (!_hasUnsavedChanges || _goal == or(_user['goal'], 'maintain')) {
      _goal = or(user['goal'], 'maintain');
    }

    final unitsChanged = units != _units;
    _user = user;
    _units = units;
    _isFilling = true;
    _fill(_nameController, or(user['name'], ''));
    _fill(_ageController, or(user['age'], ''));
    _fill(_calorieGoalController, _calorieGoalOf(user).toString());
    _fill(_waterGoalController, or(user['dailyWaterGoalMl'], '2500'));
    _fill(_weightController, _weightText(_number(user['weightKg'])));
    _fill(_targetWeightController, _weightText(_number(user['targetWeightKg'])));
    final (height, inches) = _heightText(_number(user['heightCm']));
    _fill(_heightController, height);
    _fill(_inchesController, inches);
    // An unsaved weight or height moves to the new unit with everything else.
    if (unitsChanged && weightKg != null) {
      _weightController.text = _weightText(weightKg);
    }
    if (unitsChanged && targetKg != null) {
      _targetWeightController.text = _weightText(targetKg);
    }
    if (unitsChanged && heightCm != null) {
      final (editedHeight, editedInches) = _heightText(heightCm);
      _heightController.text = editedHeight;
      _inchesController.text = editedInches;
    }
    _isFilling = false;
    _isInitialized = true;
  }

  void _fill(TextEditingController controller, String text) {
    if (!_isEdited(controller)) controller.text = text;
    _filled[controller] = text;
  }

  bool _isEdited(TextEditingController controller) =>
      _hasUnsavedChanges && controller.text != _filled[controller];

  static double? _number(Object? value) => double.tryParse('$value');

  String _weightText(double? kg) =>
      kg == null ? '' : UnitConverter.editableWeight(kg, _units);

  /// The height field and the inches field, which only shows with feet.
  (String, String) _heightText(double? cm) {
    if (cm == null) return ('', '');
    if (_units == UnitSystem.metric) {
      return (UnitConverter.trimmed(cm), '');
    }
    final height = UnitConverter.cmToFeetInches(cm);
    return ('${height.feet}', '${height.inches}');
  }

  /// The saved value while the field is untouched, so that showing it in
  /// another unit never changes it.
  double? _typedWeightKg() => _weightKgIn(_weightController, 'weightKg');

  double? _typedTargetWeightKg() =>
      _weightKgIn(_targetWeightController, 'targetWeightKg');

  double? _weightKgIn(TextEditingController controller, String field) {
    if (controller.text == _filled[controller]) return _number(_user[field]);
    final typed = parseDecimal(controller.text);
    return typed == null ? null : UnitConverter.toKg(typed, _units);
  }

  double? _typedHeightCm() {
    if (_heightController.text == _filled[_heightController] &&
        _inchesController.text == _filled[_inchesController]) {
      return _number(_user['heightCm']);
    }
    if (_units == UnitSystem.metric) return parseDecimal(_heightController.text);
    final feet = parseWhole(_heightController.text);
    final inches =
        _inchesController.text.trim().isEmpty ? 0 : parseWhole(_inchesController.text);
    if (feet == null || inches == null || inches < 0 || inches > 11) return null;
    return UnitConverter.feetInchesToCm(feet, inches);
  }

  int _calorieGoalOf(Map<String, dynamic> user) {
    final initialCalories = user['dailyCalorieGoal'];
    int calGoal = (initialCalories is int && initialCalories > 0)
        ? initialCalories
        : int.tryParse(user['dailyCalorieGoal']?.toString() ?? '') ?? 0;

    if (calGoal <= 0) {
      final w = double.tryParse((user['weightKg'] ?? '').toString()) ?? 70.0;
      final h = double.tryParse((user['heightCm'] ?? '').toString()) ?? 170.0;
      final a = int.tryParse((user['age'] ?? '').toString()) ?? 25;
      final g = user['gender'] ?? 'male';
      final act = user['activityLevel'] ?? 'moderate';
      final goalType = user['goal'] ?? 'maintain';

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
      calGoal = (bmr * mult + adj).round().clamp(1200, 5000);
    }

    return calGoal;
  }

  void _onFieldChanged() {
    if (!_isFilling && !_hasUnsavedChanges && mounted) {
      setState(() => _hasUnsavedChanges = true);
    }
  }

  void _saveProfile(BuildContext context, AppLocalizations l10n) {
    // Closed, the section has no fields to check or to show an error on.
    if (!_isPersonalInfoExpanded) {
      setState(() => _isPersonalInfoExpanded = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _saveProfile(this.context, l10n);
      });
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    final age = parseWhole(_ageController.text)!;
    final weight = _typedWeightKg()!;
    final height = _typedHeightCm()!;
    final calories = parseWhole(_calorieGoalController.text)!;
    final water = int.tryParse(_waterGoalController.text.trim()) ?? 2500;

    context.read<ProfileBloc>().add(
          UpdateProfileEvent(
            name: name,
            age: age,
            weightKg: weight,
            heightCm: height,
            targetWeightKg: _typedTargetWeightKg(),
            gender: _gender,
            activityLevel: _activityLevel,
            goal: _goal,
            dailyCalorieGoal: calories,
            dailyWaterGoalMl: water,
          ),
        );

    setState(() => _hasUnsavedChanges = false);
  }

  /// Shows the allowed range (the server's limits) when the number is missing,
  /// unreadable or outside it.
  String? Function(String?) _numberBetween(int min, int max, {bool whole = false}) {
    return (text) {
      final num? value = whole ? parseWhole(text) : parseDecimal(text);
      return value == null || value < min || value > max ? '$min – $max' : null;
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return Scaffold(
      backgroundColor: context.auraTheme.background,
      body: SafeArea(
        child: BlocConsumer<ProfileBloc, ProfileState>(
          listener: (context, state) {
            if (state is ProfileLoaded && _isInitialized) {
              setState(() => _showProfile(state.user, _units));
            }
            if (state is ProfileUpdateSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(l10n.profileSaved),
                  backgroundColor: context.auraTheme.primary,
                  duration: const Duration(seconds: 2),
                ),
              );
            } else if (state is ProfileFailure) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.message),
                  backgroundColor: context.auraTheme.error,
                ),
              );
            }
          },
          builder: (context, state) {
            if (state is ProfileInitial) {
              context.read<ProfileBloc>().add(LoadProfile());
              return Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(minHeight: 3, color: context.auraTheme.primary),
              );
            }
            if (state is ProfileLoading && !_isInitialized) {
              return Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(minHeight: 3, color: context.auraTheme.primary),
              );
            }
            if (state is ProfileLoaded) {
              if (!_isInitialized) {
                _showProfile(state.user, context.read<UnitCubit>().state);
              }
              // Rebuilds when the keyboard opens or closes, as that resizes it.
              return LayoutBuilder(builder: (context, _) {
                final keyboardOpen = View.of(context).viewInsets.bottom > 0;
                return Stack(
                  children: [
                    _buildForm(context, state.user, l10n, isArabic),
                    if (_hasUnsavedChanges)
                      Positioned(
                        left: 20,
                        right: 20,
                        // Clear of the shell's tab bar, which the keyboard hides.
                        bottom: keyboardOpen ? 12 : 92,
                        child: _buildFloatingSaveBar(context, l10n),
                      ),
                  ],
                );
              });
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildForm(
    BuildContext context,
    Map<String, dynamic> user,
    AppLocalizations l10n,
    bool isArabic,
  ) {
    final bool isPremium = user['isPremium'] == true;
    final String email = user['email'] ?? '';
    final String name = _nameController.text.isNotEmpty ? _nameController.text : (user['name'] ?? 'User');

    return Form(
      key: _formKey,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(20, 8, 20, _hasUnsavedChanges ? 180 : 140),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 1. Top Header (Date + Title) ─────────────────────────
                _buildProfileHeader(context),
                const SizedBox(height: 16),

                // ── 2. User Profile Card ──────────────────────────────────
                _buildIdentityRow(context, name, email, isPremium),
                const SizedBox(height: 16),

                // ── 4. Membership Banner ──────────────────────────────────
                _buildMembershipBanner(context, isPremium, isArabic),
                const SizedBox(height: 22),

                // ── 5. Personal Info (Collapsible) ────────────────────────
                _buildCollapsiblePersonalInfo(context, l10n),
                const SizedBox(height: 22),

                // ── 6. Preferences Section ────────────────────────────────
                _buildSectionTitle(context, isArabic ? 'التفضيلات' : 'PREFERENCES'),
                const SizedBox(height: 10),
                _buildDarkModeTile(context, isArabic),
                const SizedBox(height: 12),
                _buildPreferencesGroup(context, isArabic),
                const SizedBox(height: 22),

                const WidgetSettingsTile(),
                const SizedBox(height: 22),

                // ── Health sync ───────────────────────────────────────────
                _buildSectionTitle(context, isArabic ? 'الصحة' : 'HEALTH'),
                const SizedBox(height: 10),
                const HealthSyncTile(),
                const SizedBox(height: 22),

                // ── 7. Push Notifications Section ─────────────────────────
                _buildSectionTitle(context, isArabic ? 'الإشعارات' : 'NOTIFICATIONS'),
                const SizedBox(height: 10),
                _buildNotificationPreferencesGroup(context, isArabic),
                const SizedBox(height: 22),

                _buildSectionTitle(context, isArabic ? 'تابع Aura' : 'FOLLOW AURA'),
                const SizedBox(height: 10),
                const FollowAuraTile(),
                const SizedBox(height: 22),

                // ── 8. Account Actions Section ────────────────────────────
                _buildSectionTitle(context, isArabic ? 'الحساب' : 'ACCOUNT ACTIONS'),
                const SizedBox(height: 10),
                _buildAccountActionsGroup(context, l10n),
                const SizedBox(height: 10),
                const AppUpdateLine(),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Top App Bar / Header ───────────────────────────────────────────
  Widget _buildProfileHeader(BuildContext context) {
    final theme = Theme.of(context);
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
                textStyle: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: context.auraTheme.textSecondary,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Profile',
              style: GoogleFonts.sora(
                textStyle: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: context.auraTheme.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIdentityRow(BuildContext context, String name, String email, bool isPremium) {
    final t = context.auraTheme;
    final initials = name.trim().isNotEmpty ? name.trim().substring(0, 1).toUpperCase() : 'A';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: t.card, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: t.primary,
            child:
                Text(initials, style: GoogleFonts.sora(fontSize: 22, fontWeight: FontWeight.w700, color: context.auraTheme.onPrimary)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w600, color: t.textPrimary)),
                  ),
                  if (isPremium) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.workspace_premium_rounded, size: 18, color: t.primary),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 15, color: t.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── User Avatar Card ──────────────────────────────────────────────
  Widget _buildUserAvatarHeader(BuildContext context, String name, String email, bool isPremium) {
    final theme = Theme.of(context);
    final String initials = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'A';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.auraTheme.primary,
                ),
                child: Center(
                  child: Text(
                    initials,
                    style: GoogleFonts.sora(
                      textStyle: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.auraTheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              if (isPremium)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: context.auraTheme.textPrimary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.stars_rounded,
                      color: Color(0xFFFBBF24),
                      size: 20,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            name,
            style: GoogleFonts.sora(
              textStyle: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
              ),
            ),
          ),
          if (email.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              email,
              style: GoogleFonts.inter(
                textStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: context.auraTheme.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _setUnits(UnitSystem units) {
    context.read<UnitCubit>().setUnitSystem(units);
    setState(() => _showProfile(_user, units));
  }

  // ── Key Metrics Horizontal Summary Row ────────────────────────────
  Widget _buildKeyMetricsSummaryRow(BuildContext context, AppLocalizations l10n) {
    final wKg = _typedWeightKg();
    final hCm = _typedHeightCm();

    final weightStr = wKg != null ? UnitConverter.formatWeight(wKg, _units) : '--';
    final heightStr = hCm != null ? UnitConverter.formatHeight(hCm, _units) : '--';
    final goalStr = _goal == 'lose'
        ? l10n.onboardingGoalLose
        : _goal == 'gain'
            ? l10n.onboardingGoalGain
            : l10n.onboardingGoalMaintain;

    return Row(
      children: [
        Expanded(child: _buildMetricTile(context, l10n.profileWeight, weightStr, Icons.scale_rounded)),
        const SizedBox(width: 10),
        Expanded(child: _buildMetricTile(context, l10n.profileHeight, heightStr, Icons.height_rounded)),
        const SizedBox(width: 10),
        Expanded(child: _buildMetricTile(context, l10n.profileGoal, goalStr, Icons.track_changes_rounded)),
      ],
    );
  }

  Widget _buildMetricTile(BuildContext context, String label, String value, IconData icon) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: context.auraTheme.primary, size: 18),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.sora(
              textStyle: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
              ),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: GoogleFonts.inter(
              textStyle: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: context.auraTheme.textSecondary,
              ),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  // ── Membership Banner Widget ──────────────────────────────────────
  Widget _buildMembershipBanner(BuildContext context, bool isPremium, bool isArabic) {
    final theme = Theme.of(context);
    if (isPremium) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: context.auraTheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.auraTheme.primary, width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.auraTheme.primary,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.workspace_premium_rounded, color: context.auraTheme.onPrimary, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isArabic ? 'عضو مميز في أورا' : 'Aura Premium Member',
                    style: GoogleFonts.sora(
                      textStyle: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.auraTheme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isArabic ? 'أنت تستمتع بجميع الميزات المميزة.' : 'You are enjoying full unlimited premium access.',
                    style: GoogleFonts.inter(
                      textStyle: theme.textTheme.bodySmall?.copyWith(
                        color: context.auraTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      return PressScale(
          scale: 0.98,
          child: InkWell(
            onTap: () => PurchaseService.instance.presentPaywall(context, trigger: 'settings'),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [context.auraTheme.primary, Color.lerp(context.auraTheme.primary, Colors.black, 0.45)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.auraTheme.card.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.stars_rounded, color: Color(0xFFFBBF24), size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArabic ? 'ترقية إلى أورا بريميوم' : 'Upgrade to Aura Premium',
                          style: GoogleFonts.sora(
                            textStyle: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isArabic
                              ? 'تحليل ذكاء اصطناعي بلا حدود وبدون إعلانات.'
                              : 'Get unlimited AI scans & 100% ad-free experience.',
                          style: GoogleFonts.inter(
                            textStyle: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 16),
                ],
              ),
            ),
          ));
    }
  }

  // ── Section Title Helper ─────────────────────────────────────────
  Widget _buildSectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Text(
      title.toUpperCase(),
      style: GoogleFonts.inter(
        textStyle: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: context.auraTheme.textSecondary,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  // ── Collapsible Personal Info Section ───────────────────────────
  Widget _buildCollapsiblePersonalInfo(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final name = _nameController.text.trim();
    final age = _ageController.text.trim();
    final weight = _typedWeightKg();
    final height = _typedHeightCm();
    final goalStr = _goal == 'lose'
        ? l10n.onboardingGoalLose
        : _goal == 'gain'
            ? l10n.onboardingGoalGain
            : l10n.onboardingGoalMaintain;
    final summaryParts = [
      if (name.isNotEmpty) name,
      if (age.isNotEmpty) '${age}y',
      if (weight != null) UnitConverter.shortWeight(weight, _units),
      if (height != null) UnitConverter.formatHeight(height, _units),
      goalStr,
    ];
    final summary = summaryParts.join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Header row (always visible)
          PressScale(
              scale: 0.98,
              child: InkWell(
                onTap: () => setState(() => _isPersonalInfoExpanded = !_isPersonalInfoExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: context.auraTheme.surface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.person_rounded, color: context.auraTheme.primary, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.profilePersonalInfo,
                              style: GoogleFonts.sora(
                                textStyle: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: context.auraTheme.textPrimary,
                                ),
                              ),
                            ),
                            if (!_isPersonalInfoExpanded && summary.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                summary,
                                style: GoogleFonts.inter(
                                  textStyle: theme.textTheme.bodySmall?.copyWith(
                                    color: context.auraTheme.textSecondary,
                                  ),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: _isPersonalInfoExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(Icons.expand_more_rounded, color: context.auraTheme.textSecondary, size: 22),
                      ),
                    ],
                  ),
                ),
              )),
          // Expandable fields
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: Column(
              children: [
                Divider(height: 1, color: context.auraTheme.border),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: _buildFitnessMetricsGroup(context, l10n),
                ),
              ],
            ),
            crossFadeState: _isPersonalInfoExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 250),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }

  // ── Group 1: Fitness & Health Metrics ─────────────────────────────
  Widget _buildFitnessMetricsGroup(BuildContext context, AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(context, l10n.profileName),
        TextFormField(
          controller: _nameController,
          decoration: _buildInputDecoration(hint: 'Full Name', icon: Icons.person_rounded),
          style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
          validator: (val) => val == null || val.trim().isEmpty ? l10n.errorGeneric : null,
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFieldLabel(context, l10n.profileAge),
                  TextFormField(
                    controller: _ageController,
                    keyboardType: TextInputType.number,
                    decoration: _buildInputDecoration(hint: 'Years', icon: Icons.cake_rounded),
                    style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
                    validator: _numberBetween(5, 120, whole: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFieldLabel(context, l10n.profileGender),
                  DropdownButtonFormField<String>(
                    value: _gender,
                    dropdownColor: context.auraTheme.surface,
                    decoration: _buildInputDecoration(hint: '', icon: Icons.wc_rounded),
                    style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
                    items: [
                      DropdownMenuItem(value: 'male', child: Text(l10n.profileGenderMale)),
                      DropdownMenuItem(value: 'female', child: Text(l10n.profileGenderFemale)),
                    ],
                    onChanged: (val) {
                      setState(() => _gender = val ?? 'male');
                      _onFieldChanged();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFieldLabel(context, l10n.profileWeight),
                  TextFormField(
                    controller: _weightController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: _buildInputDecoration(
                        hint: UnitConverter.weightUnit(_units),
                        icon: Icons.scale_rounded,
                        suffix: UnitConverter.weightUnit(_units)),
                    style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
                    validator: _units == UnitSystem.metric
                        ? _numberBetween(20, 400)
                        : _numberBetween(45, 880),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildFieldLabel(context, l10n.profileHeight),
                  if (_units == UnitSystem.metric)
                    TextFormField(
                      controller: _heightController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _buildInputDecoration(
                          hint: 'cm', icon: Icons.height_rounded, suffix: 'cm'),
                      style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
                      validator: _numberBetween(50, 300),
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildFeetOrInches(_heightController, 'ft', 2, 9)),
                        const SizedBox(width: 6),
                        Expanded(child: _buildFeetOrInches(_inchesController, 'in', 0, 11)),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildFieldLabel(
            context,
            Localizations.localeOf(context).languageCode == 'ar'
                ? 'الوزن المستهدف (اختياري)'
                : 'Target weight (optional)'),
        TextFormField(
          controller: _targetWeightController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _buildInputDecoration(
              hint: UnitConverter.weightUnit(_units),
              icon: Icons.flag_rounded,
              suffix: UnitConverter.weightUnit(_units)),
          style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
          validator: (text) => (text ?? '').trim().isEmpty
              ? null
              : (_units == UnitSystem.metric
                  ? _numberBetween(20, 400)
                  : _numberBetween(45, 880))(text),
        ),
        const SizedBox(height: 16),
        _buildFieldLabel(context, l10n.profileGoal),
        DropdownButtonFormField<String>(
          value: _goal,
          dropdownColor: context.auraTheme.surface,
          decoration: _buildInputDecoration(hint: '', icon: Icons.track_changes_rounded),
          style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
          items: [
            DropdownMenuItem(value: 'lose', child: Text(l10n.onboardingGoalLose)),
            DropdownMenuItem(value: 'maintain', child: Text(l10n.onboardingGoalMaintain)),
            DropdownMenuItem(value: 'gain', child: Text(l10n.onboardingGoalGain)),
          ],
          onChanged: (val) {
            setState(() => _goal = val ?? 'maintain');
            _onFieldChanged();
          },
        ),
        const SizedBox(height: 16),
        _buildFieldLabel(context, l10n.profileActivity),
        DropdownButtonFormField<String>(
          value: _activityLevel,
          dropdownColor: context.auraTheme.surface,
          decoration: _buildInputDecoration(hint: '', icon: Icons.directions_run_rounded),
          style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
          items: [
            DropdownMenuItem(value: 'sedentary', child: Text(l10n.onboardingActivitySedentary)),
            DropdownMenuItem(value: 'lightly_active', child: Text(l10n.onboardingActivityLight)),
            DropdownMenuItem(value: 'moderate', child: Text(l10n.onboardingActivityModerate)),
            DropdownMenuItem(value: 'very_active', child: Text(l10n.onboardingActivityVeryActive)),
          ],
          onChanged: (val) {
            setState(() => _activityLevel = val ?? 'moderate');
            _onFieldChanged();
          },
        ),
        const SizedBox(height: 16),
        _buildFieldLabel(context, l10n.profileCalorieGoal),
        TextFormField(
          controller: _calorieGoalController,
          keyboardType: TextInputType.number,
          decoration: _buildInputDecoration(hint: 'kcal', icon: Icons.local_fire_department_rounded),
          style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
          validator: _numberBetween(500, 10000, whole: true),
        ),
      ],
    );
  }

  Widget _buildDarkModeTile(BuildContext context, bool isArabic) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: MergeSemantics(
        child: _buildSwitchRow(
          context: context,
          icon: Icons.dark_mode_rounded,
          title: isArabic ? 'الوضع الداكن' : 'Dark Mode',
          value: Theme.of(context).brightness == Brightness.dark,
          onChanged: (on) => context
              .read<ThemeCubit>()
              .setThemeMode(on ? ThemeMode.dark : ThemeMode.light),
        ),
      ),
    );
  }

  // ── Group 2: Preferences (Units) ─────────────────────────────────
  Widget _buildPreferencesGroup(BuildContext context, bool isArabic) {
    final theme = Theme.of(context);
    final isMetric = _units == UnitSystem.metric;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.auraTheme.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.straighten_rounded, color: context.auraTheme.primary, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic ? 'وحدات القياس' : 'Measurement Units',
                      style: GoogleFonts.sora(
                        textStyle: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: context.auraTheme.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isArabic ? 'اختر وحدات عرض الوزن والطول' : 'Choose how weight & height are displayed',
                      style: GoogleFonts.inter(
                        textStyle: theme.textTheme.bodySmall?.copyWith(
                          color: context.auraTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildUnitCardOption(
                  context: context,
                  title: isArabic ? 'متري' : 'Metric',
                  subtitle: isArabic ? 'كجم · سم' : 'kg · cm',
                  isSelected: isMetric,
                  onTap: () {
                    if (!isMetric) {
                      _setUnits(UnitSystem.metric);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildUnitCardOption(
                  context: context,
                  title: isArabic ? 'إمبراطوري' : 'Imperial',
                  subtitle: isArabic ? 'باوند · قدم/بوصة' : 'lbs · ft/in',
                  isSelected: !isMetric,
                  onTap: () {
                    if (isMetric) {
                      _setUnits(UnitSystem.imperial);
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnitCardOption({
    required BuildContext context,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return PressScale(
        scale: 0.98,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected ? context.auraTheme.surface : context.auraTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                width: isSelected ? 1.6 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.sora(
                          textStyle: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: isSelected ? context.auraTheme.primary : context.auraTheme.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.inter(
                          textStyle: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                            color: isSelected ? context.auraTheme.primary : context.auraTheme.textSecondary,
                          ),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? context.auraTheme.primary : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? context.auraTheme.primary : context.auraTheme.textSecondary,
                      width: 1.5,
                    ),
                  ),
                  child: isSelected ? Icon(Icons.check_rounded, color: context.auraTheme.onPrimary, size: 13) : null,
                ),
              ],
            ),
          ),
        ));
  }

  // ── Push Notifications Group ──────────────────────────────────────
  Widget _buildNotificationPreferencesGroup(BuildContext context, bool isArabic) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSwitchRow(
            context: context,
            icon: Icons.fitness_center_rounded,
            title: isArabic ? 'تذكير التمارين والراحة' : 'Workouts',
            subtitle: isArabic
                ? 'تنبيهات التدريب اليومية ومؤقت الراحة بين المجموعات'
                : 'Daily workout prompts & in-workout rest timers',
            value: _notifyWorkoutReminders,
            onChanged: (val) => _updateNotificationPreference('notifyWorkoutReminders', val),
          ),
          Divider(height: 1, color: context.auraTheme.surface),
          _buildSwitchRow(
            context: context,
            icon: Icons.restaurant_rounded,
            title: isArabic ? 'الوجبات والمغذيات الكبرى' : 'Meals',
            subtitle: isArabic
                ? 'تذكير الغداء وفحص عجز السعرات والبروتين مساءً'
                : 'Lunch logging & evening macro deficit closing checks',
            value: _notifyMealReminders,
            onChanged: (val) => _updateNotificationPreference('notifyMealReminders', val),
          ),
          Divider(height: 1, color: context.auraTheme.surface),
          _buildSwitchRow(
            context: context,
            icon: Icons.water_drop_rounded,
            title: isArabic ? 'تذكير الترطيب اليومي' : 'Hydration',
            subtitle: isArabic
                ? 'تلميحة صحية خفيفة بعد الظهر للحفاظ على نشاطك'
                : 'A friendly 2:30 PM reminder to stay hydrated and refreshed',
            value: _notifyHydrationReminders,
            onChanged: (val) => _updateNotificationPreference('notifyHydrationReminders', val),
          ),
          Divider(height: 1, color: context.auraTheme.surface),
          _buildSwitchRow(
            context: context,
            icon: Icons.local_fire_department_rounded,
            title: isArabic ? 'حماية الحماس والاستمرار' : 'Streak',
            subtitle: isArabic
                ? 'تنبيه مسائي قبل انتهاء اليوم لحفظ سلسلة إنجازك'
                : 'Evening alert at 8:30 PM so you never lose your logging streak',
            value: _notifyStreakProtection,
            onChanged: (val) => _updateNotificationPreference('notifyStreakProtection', val),
          ),
          Divider(height: 1, color: context.auraTheme.surface),
          _buildSwitchRow(
            context: context,
            icon: Icons.psychology_rounded,
            title: isArabic ? 'توجيهات مدرب الذكاء الاصطناعي' : 'Coach Tips',
            subtitle: isArabic
                ? 'كشف ثبات الوزن والإفراط في التدريب ونصائح الاستشفاء'
                : 'Plateau breaker cues & overtraining fatigue warnings',
            value: _notifyAiCoachInsights,
            onChanged: (val) => _updateNotificationPreference('notifyAiCoachInsights', val),
          ),
          Divider(height: 1, color: context.auraTheme.surface),
          _buildSwitchRow(
            context: context,
            icon: Icons.insights_rounded,
            title: isArabic ? 'ملخص التقدم الأسبوعي' : 'Weekly Recap',
            subtitle: isArabic
                ? 'تقرير شامل مساء الأحد بالتمارين والسعرات والالتزام'
                : 'Sunday 7:00 PM summary of weekly workouts & macros',
            value: _notifyWeeklyRecap,
            onChanged: (val) => _updateNotificationPreference('notifyWeeklyRecap', val),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: context.auraTheme.primary, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: GoogleFonts.sora(
                    textStyle: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            child: Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: context.auraTheme.primary,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: context.auraTheme.surfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ── Group 3: Account Actions (Logout) ────────────────────────────
  Widget _buildAccountActionsGroup(BuildContext context, AppLocalizations l10n) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Container(
      decoration: BoxDecoration(
        color: context.auraTheme.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.auraTheme.error.withValues(alpha: 0.25), width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            _buildAccountActionTile(
              context,
              icon: Icons.logout_rounded,
              title: l10n.profileLogout,
              subtitle: l10n.profileLogoutConfirm,
              onTap: () => _showLogoutConfirmDialog(context, l10n),
            ),
            Divider(height: 1, color: context.auraTheme.error.withValues(alpha: 0.2)),
            _buildAccountActionTile(
              context,
              icon: Icons.delete_forever_rounded,
              title: isArabic ? 'حذف الحساب' : 'Delete Account',
              subtitle: isArabic ? 'حذف حسابك وكل بياناتك نهائيًا' : 'Permanently remove your account and data',
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => _DeleteAccountDialog(authBloc: context.read<AuthBloc>()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountActionTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: context.auraTheme.error.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: context.auraTheme.error, size: 18),
      ),
      title: Text(
        title,
        style: GoogleFonts.sora(
          textStyle: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: context.auraTheme.error,
          ),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: GoogleFonts.inter(
          textStyle: theme.textTheme.bodySmall?.copyWith(
            color: context.auraTheme.textSecondary,
          ),
        ),
      ),
      trailing: Icon(Icons.arrow_forward_ios_rounded, color: context.auraTheme.error, size: 14),
    );
  }

  // ── Floating Action Bar for Unsaved Changes ──────────────────────
  Widget _buildFloatingSaveBar(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: context.auraTheme.primary,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x30000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.edit_note_rounded, color: context.auraTheme.onPrimary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'You have unsaved changes',
              style: GoogleFonts.inter(
                textStyle: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: context.auraTheme.onPrimary,
                ),
              ),
            ),
          ),
          PressScale(
              scale: 0.97,
              child: ElevatedButton(
                onPressed: () => _saveProfile(context, l10n),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.auraTheme.surface,
                  foregroundColor: context.auraTheme.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  l10n.saveButton,
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                ),
              )),
        ],
      ),
    );
  }

  // ── Input Styling Helpers ─────────────────────────────────────────
  Widget _buildFeetOrInches(
      TextEditingController controller, String unit, int min, int max) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: _buildInputDecoration(hint: unit, suffix: unit),
      style: GoogleFonts.inter(color: context.auraTheme.textPrimary),
      validator: _numberBetween(min, max, whole: true),
    );
  }

  InputDecoration _buildInputDecoration(
      {required String hint, IconData? icon, String? suffix}) {
    return InputDecoration(
      hintText: hint,
      suffixText: suffix,
      prefixIcon: icon == null
          ? null
          : Icon(icon, color: context.auraTheme.textSecondary, size: 18),
      filled: true,
      fillColor: context.auraTheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
    );
  }

  Widget _buildFieldLabel(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2),
      child: Text(
        text,
        style: GoogleFonts.inter(
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: context.auraTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  void _showLogoutConfirmDialog(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: context.auraTheme.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            l10n.profileLogout,
            style: GoogleFonts.sora(
              textStyle: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
              ),
            ),
          ),
          content: Text(
            l10n.profileLogoutConfirm,
            style: GoogleFonts.inter(
              textStyle: theme.textTheme.bodyMedium?.copyWith(
                color: context.auraTheme.textSecondary,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                l10n.cancelButton,
                style: GoogleFonts.inter(
                  textStyle: theme.textTheme.labelLarge?.copyWith(
                    color: context.auraTheme.textSecondary,
                  ),
                ),
              ),
            ),
            PressScale(
                scale: 0.97,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.read<AuthBloc>().add(LogoutRequested());
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE53935),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    l10n.profileLogout,
                    style: GoogleFonts.inter(
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                )),
          ],
        );
      },
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  final AuthBloc authBloc;
  const _DeleteAccountDialog({required this.authBloc});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  bool _isDeleting = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _isDeleting = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final error = await widget.authBloc.deleteAccount();
    if (error == null) {
      navigator.popUntil((route) => route.isFirst);
    } else if (mounted) {
      setState(() {
        _isDeleting = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      canPop: !_isDeleting,
      child: AlertDialog(
        backgroundColor: t.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isArabic ? 'حذف حسابك؟' : 'Delete your account?',
          style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: t.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isArabic
                  ? 'سيتم حذف وجباتك وتمارينك ووزنك وملفك الشخصي نهائيًا. لا يمكن التراجع عن ذلك.\n\nحذف الحساب لا يلغي اشتراك Aura Pro. ألغِه من متجر التطبيقات أولًا.'
                  : "Your meals, workouts, weight and profile will be deleted for good. This can't be undone.\n\nThis doesn't cancel an Aura Pro subscription. Cancel it in your app store first.",
              style: GoogleFonts.inter(fontSize: 14, height: 1.4, color: t.textSecondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: GoogleFonts.inter(fontSize: 13, color: t.error)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isDeleting ? null : () => Navigator.pop(context),
            child: Text(
              AppLocalizations.of(context)!.cancelButton,
              style: GoogleFonts.inter(color: t.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: _isDeleting ? null : _delete,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE53935),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _isDeleting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    isArabic ? 'حذف نهائي' : 'Delete Forever',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }
}
