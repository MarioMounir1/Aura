part of 'meals_dashboard_screen.dart';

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
    _baseTdee =
        _computeTdeeFromProfile(widget.userProfile, widget.currentCalories);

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

    _calCtrl =
        TextEditingController(text: widget.currentCalories.round().toString());
    _protCtrl =
        TextEditingController(text: widget.currentProtein.round().toString());
    _carbCtrl =
        TextEditingController(text: widget.currentCarbs.round().toString());
    _fatCtrl =
        TextEditingController(text: widget.currentFats.round().toString());
  }

  @override
  void dispose() {
    _calCtrl.dispose();
    _protCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  int _computeTdeeFromProfile(
      Map<String, dynamic>? user, double fallbackCalories) {
    if (user != null) {
      final w = double.tryParse((user['weightKg'] ?? '').toString());
      final h = double.tryParse((user['heightCm'] ?? '').toString());
      final a = int.tryParse((user['age'] ?? '').toString());
      final g = (user['gender'] ?? 'male').toString().toLowerCase();
      final act = (user['activityLevel'] ?? 'moderate').toString();

      if (w != null && w > 0 && h != null && h > 0 && a != null && a > 0) {
        final double bmr =
            (10 * w) + (6.25 * h) - (5 * a) + (g == 'male' ? 5 : -161);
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

    final int targetCalories =
        (_baseTdee + goalPreset.calorieDelta).clamp(1200, 5000);
    final int proteinGrams = ((targetCalories * macroPreset.proteinRatio) / 4.0)
        .round()
        .clamp(40, 350);
    final int carbsGrams = ((targetCalories * macroPreset.carbsRatio) / 4.0)
        .round()
        .clamp(15, 700);
    final int fatsGrams =
        ((targetCalories * macroPreset.fatsRatio) / 9.0).round().clamp(20, 250);

    _calCtrl.text = targetCalories.toString();
    _protCtrl.text = proteinGrams.toString();
    _carbCtrl.text = carbsGrams.toString();
    _fatCtrl.text = fatsGrams.toString();
  }

  int get _previewCalories =>
      (int.tryParse(_calCtrl.text.trim()) ?? 2000).clamp(1000, 8000);
  int get _previewProtein =>
      (int.tryParse(_protCtrl.text.trim()) ?? 150).clamp(20, 500);
  int get _previewCarbs =>
      (int.tryParse(_carbCtrl.text.trim()) ?? 200).clamp(5, 900);
  int get _previewFats =>
      (int.tryParse(_fatCtrl.text.trim()) ?? 65).clamp(10, 400);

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
                  icon: Icon(Icons.close_rounded,
                      color: context.auraTheme.textSecondary),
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
                                color: context.auraTheme.textSecondary,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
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
                            _buildPreviewStat('Calories', '$_previewCalories',
                                'kcal', context.auraTheme.textPrimary),
                            _buildPreviewStat('Protein', '${_previewProtein}g',
                                'target', context.auraTheme.protein),
                            _buildPreviewStat('Carbs', '${_previewCarbs}g',
                                'target', context.auraTheme.carbs),
                            _buildPreviewStat('Fats', '${_previewFats}g',
                                'target', context.auraTheme.fats),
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Color.alphaBlend(
                                    context.auraTheme.primary.withValues(alpha: 0.12),
                                    context.auraTheme.surface)
                                : context.auraTheme.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? context.auraTheme.primary
                                  : context.auraTheme.border,
                              width: isSelected ? 1.6 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(preset.emoji,
                                  style: const TextStyle(fontSize: 20)),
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
                                isSelected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: isSelected
                                    ? context.auraTheme.primary
                                    : const Color(0xFFC4BBB5),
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 13, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.auraTheme.primary
                                : context.auraTheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? context.auraTheme.primary
                                  : context.auraTheme.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(macro.emoji,
                                      style: const TextStyle(fontSize: 14)),
                                  const SizedBox(width: 6),
                                  Text(
                                    macro.label,
                                    style: GoogleFonts.sora(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected
                                          ? context.auraTheme.onPrimary
                                          : context.auraTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                macro.subtitle,
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: isSelected
                                      ? context.auraTheme.onPrimary.withOpacity(0.85)
                                      : context.auraTheme.textSecondary,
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
                          child: _buildCustomNumberField(
                              'Calories (kcal)', _calCtrl),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child:
                              _buildCustomNumberField('Protein (g)', _protCtrl),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child:
                              _buildCustomNumberField('Carbs (g)', _carbCtrl),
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 52),
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _handleSave,
                    icon: _isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: context.auraTheme.onPrimary),
                          )
                        : const Icon(Icons.check_circle_outline_rounded,
                            size: 20),
                    label: Text(
                      _isSaving ? 'Updating Plan...' : 'Apply Diet Plan',
                      style: GoogleFonts.sora(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.auraTheme.primary,
                      foregroundColor: context.auraTheme.onPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                  )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewStat(
      String label, String value, String sub, Color color) {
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
        labelStyle: GoogleFonts.inter(
            fontSize: 12, color: context.auraTheme.textSecondary),
        filled: true,
        fillColor: context.auraTheme.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
