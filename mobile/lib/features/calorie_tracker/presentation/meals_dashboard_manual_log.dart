part of 'meals_dashboard_screen.dart';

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
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json'
        },
      ),
    );
    useServerRoute(_dio);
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

  /// The server's name for a meal type, if it is one the server knows.
  static String? _mealType(String category) {
    final type = category.toLowerCase();
    return const ['breakfast', 'lunch', 'dinner', 'snack'].contains(type)
        ? type
        : null;
  }

  /// Returns the new MealLog id.
  Future<String> postManualLog({
    required String mealName,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
    required String category,
  }) async {
    final res = await _dio.post<dynamic>(
      '/meals/manual',
      data: {
        'mealName': mealName.isEmpty ? 'Manual Entry' : mealName,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fats': fats,
        'loggedAt': DateTime.now().toIso8601String(),
        if (_mealType(category) != null) 'mealType': _mealType(category),
      },
    );
    return res.data['data']['logId'].toString();
  }

  /// Saves a scan the user confirmed with Done. Returns the new MealLog id.
  Future<String> saveScannedMeal(LlamaMealAnalysis a, String category) async {
    final name = a.detectedFood.trim();
    final res = await _dio.post<dynamic>('/meals/manual', data: {
      if (name.isNotEmpty)
        'mealName': name.length > 200 ? name.substring(0, 200) : name,
      'calories': a.calories,
      'protein': a.protein,
      'carbs': a.carbs,
      'fats': a.fats,
      if (_mealType(category) != null) 'mealType': _mealType(category),
      'source': 'image',
    });
    return res.data['data']['logId'].toString();
  }

  // â”€â”€ Update MealLog (manual / ai scan) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> updateMealLog(
    String id, {
    required String mealName,
    required double calories,
    required double protein,
    required double carbs,
    required double fats,
    String? category,
  }) async {
    final mealType = category == null ? null : _mealType(category);
    await _dio.put<dynamic>(
      '/meals/$id',
      data: {
        'mealName': mealName.isEmpty ? 'Manual Entry' : mealName,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fats': fats,
        if (mealType != null) 'mealType': mealType,
      },
    );
  }

  // â”€â”€ Update FoodLog (db-search entries â€” servings only) â”€â”€â”€â”€

  Future<void> updateFoodLog(
    String id, {
    required double servings,
    required String category,
  }) async {
    await _dio.put<dynamic>('/food-logs/$id', data: {
      'servings': servings,
      if (_mealType(category) != null) 'mealType': _mealType(category),
    });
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
  final VoidCallback? onDeleted;
  final String? initialCategory; // the meal being logged
  final MealEntry? initialEntry; // non-null â†’ edit mode

  const _ManualLogSheet({
    required this.onSaved,
    required this.service,
    this.onDeleted,
    this.initialCategory,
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
  bool _isDeleting = false;
  // Shown in the sheet, since a snackbar would be hidden behind it.
  String? _error;
  bool get _isEdit => widget.initialEntry != null;

  /// Foods from the database keep their own nutrition: only the amount changes.
  bool get _isFood => widget.initialEntry?.source == 'food_db';
  final _servingsCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final e = widget.initialEntry;
    if (e != null) {
      _servingsCtrl.text = e.servings % 1 == 0
          ? e.servings.toInt().toString()
          : e.servings.toString();
      _mealNameCtrl.text = e.foodName;
      _caloriesCtrl.text = e.calories.round().toString();
      _proteinCtrl.text = e.protein.round().toString();
      _carbsCtrl.text = e.carbs.round().toString();
      _fatsCtrl.text = e.fat.round().toString();
      _selectedCategory = e.mealCategory ??
          MealCategoryHelper.detectCategory(e.foodName, e.createdAt);
    } else {
      _selectedCategory = widget.initialCategory ??
          MealCategoryHelper.detectCategory('', DateTime.now());
    }
  }

  @override
  void dispose() {
    _mealNameCtrl.dispose();
    _caloriesCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatsCtrl.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  Future<void> _calculateWithAi() async {
    final description = _mealNameCtrl.text.trim();
    if (description.length < 2) {
      setState(() => _error =
          'Type what you ate first, e.g. "2 eggs, toast and a latte".');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isCalculating = true;
      _error = null;
    });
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
      setState(() => _error = AppErrorHandler.getUserMessage(
            e,
            'Could not calculate this meal. Please try again or enter macros manually.',
          ));
    }
  }

  Future<void> _handleSave() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    final MealEntry entry;
    try {
      entry = _isFood ? await _saveFood() : await _saveMeal();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = AppErrorHandler.getUserMessage(
            e,
            _isEdit
                ? 'Could not save meal changes. Please try again.'
                : 'Could not log meal. Please try again.');
      });
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('meal_cat_${entry.id}', _selectedCategory);
      await prefs.setString(
          'meal_cat_${entry.foodName.toLowerCase().trim()}', _selectedCategory);
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onSaved(entry);
  }

  /// Creates the meal, or updates the one being edited.
  Future<MealEntry> _saveMeal() async {
    final orig = widget.initialEntry;
    final calories = parseDecimal(_caloriesCtrl.text)!;
    final protein = parseDecimal(_proteinCtrl.text)!;
    final carbs = parseDecimal(_carbsCtrl.text)!;
    final fats = parseDecimal(_fatsCtrl.text)!;
    final typedName = _mealNameCtrl.text.trim();
    final name =
        typedName.isNotEmpty ? typedName : orig?.foodName ?? 'Manual Entry';
    final isHighlyNutritious = protein > 25 && calories < 400;

    if (orig != null) {
      await widget.service.updateMealLog(
        orig.id,
        mealName: name,
        calories: calories,
        protein: protein,
        carbs: carbs,
        fats: fats,
        category: _selectedCategory,
      );
      return orig.copyWith(
        foodName: name,
        protein: protein,
        carbs: carbs,
        fat: fats,
        calories: calories,
        isHighlyNutritious: isHighlyNutritious,
        mealCategory: _selectedCategory,
      );
    }

    final id = await widget.service.postManualLog(
      mealName: name,
      calories: calories,
      protein: protein,
      carbs: carbs,
      fats: fats,
      category: _selectedCategory,
    );
    return MealEntry(
      id: id,
      foodName: name,
      restaurantName: 'Manual Log',
      protein: protein,
      carbs: carbs,
      fat: fats,
      calories: calories,
      warnings: const [],
      isHighlyNutritious: isHighlyNutritious,
      createdAt: DateTime.now(),
      source: 'manual',
      mealCategory: _selectedCategory,
      ingredientsBreakdown: const [],
    );
  }

  Future<MealEntry> _saveFood() async {
    final updated = _foodWithTypedServings()!;
    await widget.service.updateFoodLog(updated.id,
        servings: updated.servings, category: _selectedCategory);
    return updated.copyWith(mealCategory: _selectedCategory);
  }

  /// The food at the typed amount, or null if the amount isn't valid.
  MealEntry? _foodWithTypedServings() {
    final orig = widget.initialEntry!;
    if (_servingsValidator(_servingsCtrl.text) != null) return null;
    final servings = parseDecimal(_servingsCtrl.text)!;
    final ratio = servings / orig.servings;
    return orig.copyWith(
      servings: servings,
      calories: orig.calories * ratio,
      protein: orig.protein * ratio,
      carbs: orig.carbs * ratio,
      fat: orig.fat * ratio,
    );
  }

  Future<void> _handleDelete() async {
    final theme = context.auraTheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.card,
        title: Text('Delete this meal?',
            style: GoogleFonts.sora(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: theme.textPrimary)),
        content: Text(
            '"${widget.initialEntry!.foodName}" will be removed from today.',
            style: GoogleFonts.inter(color: theme.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: GoogleFonts.inter(color: theme.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700, color: context.auraTheme.error)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isDeleting = true;
      _error = null;
    });
    final id = widget.initialEntry!.id;
    try {
      await (_isFood
          ? widget.service.deleteFoodLog(id)
          : widget.service.deleteMealLog(id));
    } catch (e) {
      final alreadyGone = e is DioException && e.response?.statusCode == 404;
      if (!alreadyGone) {
        if (!mounted) return;
        setState(() {
          _isDeleting = false;
          _error = AppErrorHandler.getUserMessage(
              e, 'Could not delete this meal. Please try again.');
        });
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onDeleted?.call();
  }

  Widget _buildFoodFields(AuraThemeExtension theme) {
    final food = _foodWithTypedServings();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.initialEntry!.foodName,
          style: GoogleFonts.sora(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: theme.textPrimary),
        ),
        const SizedBox(height: 12),
        _MacroField(
          controller: _servingsCtrl,
          label: 'Servings',
          hint: '1',
          unit: '',
          icon: Icons.scale_rounded,
          iconColor: theme.primary,
          validator: _servingsValidator,
          onChanged: (_) => setState(() {}),
          theme: theme,
        ),
        const SizedBox(height: 10),
        Text(
          food == null
              ? ' '
              : '${food.calories.round()} kcal · ${food.protein.round()}g protein · '
                  '${food.carbs.round()}g carbs · ${food.fat.round()}g fats',
          style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.textSecondary),
        ),
      ],
    );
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
        child: SingleChildScrollView(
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
                        _isFood
                            ? 'Change how much you had'
                            : _isEdit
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
                  icon: Icon(Icons.close_rounded,
                      color: theme.textSecondary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Close',
                ),
              ],
            ),

            const SizedBox(height: 22),

            if (_isFood)
              _buildFoodFields(theme)
            else ...[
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
                      onPressed: (_isCalculating || _isSaving)
                          ? null
                          : _calculateWithAi,
                      icon: _isCalculating
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: theme.primary),
                            )
                          : Icon(Icons.auto_awesome_rounded,
                              size: 18, color: theme.primary),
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
                        side: BorderSide(
                            color: theme.primary.withValues(alpha: 0.5)),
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
                style:
                    GoogleFonts.inter(fontSize: 11, color: theme.textSecondary),
              ),
            ],

            const SizedBox(height: 26),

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
                  final isSel =
                      _selectedCategory.toLowerCase() == catLabel.toLowerCase();
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: isSel,
                      showCheckmark: false,
                      avatar: Text(cat['icon']!,
                          style: const TextStyle(fontSize: 14)),
                      label: Text(
                        catLabel,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                          color: isSel ? context.auraTheme.onPrimary : theme.textPrimary,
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

            if (!_isFood) ...[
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
                      iconColor: context.auraTheme.success,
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
                      iconColor: context.auraTheme.protein,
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
                      iconColor: context.auraTheme.carbs,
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
                      iconColor: context.auraTheme.fats,
                      validator: _numValidator,
                      theme: theme,
                    ),
                  ),
                ],
              ),
            ],

            if (_error != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded,
                        color: context.auraTheme.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.auraTheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            // ── Save button ───────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving || _isDeleting ? null : _handleSave,
                    icon: _isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.auraTheme.onPrimary,
                            ),
                          )
                        : Icon(
                            _isEdit
                                ? Icons.check_circle_rounded
                                : Icons.add_rounded,
                            size: 20),
                    label: Text(
                      _isSaving
                          ? 'Saving...'
                          : (_isEdit ? 'Save Changes' : 'Save Log'),
                      style: GoogleFonts.sora(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primary,
                      foregroundColor: context.auraTheme.onPrimary,
                      disabledBackgroundColor:
                          theme.primary.withValues(alpha: 0.5),
                      disabledForegroundColor: Colors.white70,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  )),
            ),

            if (_isEdit)
              Center(
                child: TextButton.icon(
                  onPressed: _isSaving || _isDeleting ? null : _handleDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(_isDeleting ? 'Deleting...' : 'Delete Meal',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                  style: TextButton.styleFrom(foregroundColor: context.auraTheme.error),
                ),
              ),
          ],
        )),
      ),
    );
  }

  // The amounts the server accepts.
  String? _servingsValidator(String? value) {
    final n = parseDecimal(value);
    return n == null || n < 0.1 || n > 50 ? '0.1 – 50' : null;
  }

  String? _numValidator(String? value) {
    if (value == null || value.trim().isEmpty) return 'Required';
    final n = parseDecimal(value);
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
  final ValueChanged<String>? onChanged;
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
    this.onChanged,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: isOptional
          ? TextInputType.text
          : const TextInputType.numberWithOptions(decimal: true),
      validator: isOptional ? null : validator,
      onChanged: onChanged,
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
          borderSide: BorderSide(color: context.auraTheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: context.auraTheme.error,
            width: 1.5,
          ),
        ),
        errorStyle: GoogleFonts.inter(
          fontSize: 10,
          color: context.auraTheme.error,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }
}

// â”€â”€ Custom Circular Progress Painter (preserved) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
