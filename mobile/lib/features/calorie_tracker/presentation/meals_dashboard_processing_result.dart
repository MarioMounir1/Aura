part of 'meals_dashboard_screen.dart';

class _ProcessingStateWidget extends StatefulWidget {
  final File? selectedImage;

  const _ProcessingStateWidget({super.key, this.selectedImage});

  @override
  State<_ProcessingStateWidget> createState() => _ProcessingStateWidgetState();
}

class _ProcessingStateWidgetState extends State<_ProcessingStateWidget>
    with TickerProviderStateMixin {
  late final AnimationController _laserController;
  late final AnimationController _shimmerController;
  late final AnimationController _pulseController;
  late final AnimationController _stepController;

  late final Animation<double> _shimmerAnim;
  late final Animation<double> _pulseAnim;

  static const List<Map<String, dynamic>> _aiSteps = [
    {
      'title': 'Detecting meal components...',
      'subtitle': 'Looking at your photo',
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
                                    context.auraTheme.protein.withValues(alpha: 0.22),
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
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.85),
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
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
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: _pulseAnim.value),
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
                            color: context.auraTheme.card.withValues(
                                alpha: 0.25 * _pulseAnim.value + 0.1),
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.auraTheme.card
                                  .withValues(alpha: 0.5 * _pulseAnim.value),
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
                  final stepIndex = (_stepController.value * _aiSteps.length)
                      .floor()
                      .clamp(0, _aiSteps.length - 1);
                  final currentStep = _aiSteps[stepIndex];

                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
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
                            valueColor:
                                AlwaysStoppedAnimation<Color>(theme.primary),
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
            child:
                Icon(icon, size: 16, color: accentColor.withValues(alpha: 0.6)),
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
    canvas.drawLine(
        Offset(w - pad - 18, h - pad), Offset(w - pad, h - pad), paint);
    canvas.drawLine(
        Offset(w - pad, h - pad), Offset(w - pad, h - pad - 18), paint);
  }

  @override
  bool shouldRepaint(covariant _ScannerReticlePainter oldDelegate) =>
      oldDelegate.color != color;
}

// ——— Result Card Widget (Fully Interactive & Editable) —————————

class _ResultCardWidget extends StatefulWidget {
  final LlamaMealResponse llamaResult;
  final File? selectedImage;

  /// The meal being logged, when "Log Breakfast" started this scan.
  final String? initialCategory;

  /// Set for the sample meal, which can only lead to a real scan.
  final VoidCallback? onScanOwnMeal;

  /// Coach line for the meal as currently edited and portioned.
  final ({String text, bool isWarning})? Function(
      int calories, int protein, int carbs, int fats) tipFor;
  final Function(LlamaMealResponse updatedResult, [String? category])?
      onLogWithResult;
  final VoidCallback onLog;
  final VoidCallback onDiscard;

  const _ResultCardWidget({
    super.key,
    required this.llamaResult,
    this.selectedImage,
    this.initialCategory,
    this.onScanOwnMeal,
    required this.tipFor,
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
  late String? _selectedCategory = widget.initialCategory;
  bool _isSharing = false;

  Future<void> _shareResult(BuildContext btnCtx, int calories, int protein,
      int carbs, int fats) async {
    AnalyticsService.instance.shareClicked(content: 'scan_result');
    final box = btnCtx.findRenderObject() as RenderBox?;
    final origin =
        box != null ? box.localToGlobal(Offset.zero) & box.size : null;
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
          const SnackBar(
              content:
                  Text("Couldn't create the share image. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  String get _foodName =>
      _editedFoodName ?? widget.llamaResult.mealAnalysis.detectedFood;
  int get _calories =>
      _editedCalories ?? widget.llamaResult.mealAnalysis.calories;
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
    final currentCat = _selectedCategory ??
        MealCategoryHelper.detectCategory(_foodName, DateTime.now());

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
                    icon: Icon(Icons.close_rounded,
                        color: theme.textSecondary, size: 20),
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
                  final isSelected =
                      currentCat.toLowerCase() == label.toLowerCase();
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedCategory = label;
                      });
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? theme.primary.withValues(alpha: 0.12)
                            : theme.surface,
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
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: isSelected
                                  ? theme.primary
                                  : theme.textPrimary,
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
            child: Text('Cancel',
                style: GoogleFonts.inter(color: theme.textSecondary)),
          ),
          PressScale(
              scale: 0.97,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final text = controller.text.trim();
                  if (text.isNotEmpty) {
                    setState(() => _editedFoodName = text);
                  }
                  Navigator.pop(ctx);
                },
                child: Text('Save',
                    style: GoogleFonts.sora(
                        fontWeight: FontWeight.bold, color: context.auraTheme.onPrimary)),
              )),
        ],
      ),
    );
  }

  void _editMacro(BuildContext context, String macroName, int currentValue,
      Function(int) onSaved) {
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
            child: Text('Cancel',
                style: GoogleFonts.inter(color: theme.textSecondary)),
          ),
          PressScale(
              scale: 0.97,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final val = int.tryParse(controller.text.trim());
                  if (val != null && val >= 0) {
                    setState(() => onSaved(val));
                  }
                  Navigator.pop(ctx);
                },
                child: Text('Save',
                    style: GoogleFonts.sora(
                        fontWeight: FontWeight.bold, color: context.auraTheme.onPrimary)),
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
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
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
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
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
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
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
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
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
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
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
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: context.auraTheme.error),
                    label: Text('Discard Scan',
                        style: GoogleFonts.inter(
                            color: context.auraTheme.error, fontSize: 13)),
                  ),
                  const Spacer(),
                  PressScale(
                      scale: 0.97,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.primary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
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
                          style: GoogleFonts.sora(
                              fontWeight: FontWeight.bold, color: context.auraTheme.onPrimary),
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

    final scaledCalories = (_calories * _servingMultiplier).round();
    final scaledProtein = (_protein * _servingMultiplier).round();
    final scaledCarbs = (_carbs * _servingMultiplier).round();
    final scaledFats = (_fats * _servingMultiplier).round();

    final tip =
        widget.tipFor(scaledCalories, scaledProtein, scaledCarbs, scaledFats);
    final healthScore = _calculateHealthScore(
        scaledCalories, scaledProtein, scaledCarbs, scaledFats);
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

    final isSample = widget.onScanOwnMeal != null;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isSample)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: theme.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: theme.warning.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, color: theme.warning),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    'Sample meal. This is an example and is not saved to your day.',
                    style: AppType.body.copyWith(color: theme.textPrimary),
                  ),
                ),
              ],
            ),
          ),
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
                  // Estimate badge top-right
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: theme.card.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: context.auraTheme.accentCyan.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome,
                              size: 13, color: context.auraTheme.accentCyan),
                          const SizedBox(width: 4),
                          Text(
                            'AI estimate',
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
                    if (!isSample) Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Category Badge (Interactive — tap to change)
                        InkWell(
                          onTap: () => _showCategoryPicker(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: theme.primary.withValues(alpha: 0.3)),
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: _servingMultiplier > 0.5
                                    ? () => setState(
                                        () => _servingMultiplier -= 0.5)
                                    : null,
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.remove,
                                      size: 16, color: theme.textPrimary),
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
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
                                onTap: () =>
                                    setState(() => _servingMultiplier += 0.5),
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.add,
                                      size: 16, color: theme.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (!isSample) const SizedBox(height: 10),
                    // Tappable Meal Name
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: isSample ? null : () => _editFoodName(context),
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
                                ),
                              ),
                              if (!isSample) const SizedBox(width: 8),
                              if (!isSample) Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: theme.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: theme.border),
                                ),
                                child: Icon(Icons.edit_outlined,
                                    size: 16, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Divider(height: 1, color: context.auraTheme.border),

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
                            iconColor: context.auraTheme.success,
                            theme: theme,
                            onTap: isSample ? null : () => _editMacro(context, 'Calories',
                                _calories, (v) => _editedCalories = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Carbs',
                            value: '${scaledCarbs}g',
                            icon: Icons.grain_rounded,
                            iconColor: context.auraTheme.carbs,
                            theme: theme,
                            onTap: isSample ? null : () => _editMacro(context, 'Carbs', _carbs,
                                (v) => _editedCarbs = v),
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
                            iconColor: context.auraTheme.protein,
                            theme: theme,
                            onTap: isSample ? null : () => _editMacro(context, 'Protein',
                                _protein, (v) => _editedProtein = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildMacroCard(
                            title: 'Fats',
                            value: '${scaledFats}g',
                            icon: Icons.opacity_rounded,
                            iconColor: context.auraTheme.fats,
                            theme: theme,
                            onTap: isSample ? null : () => _editMacro(
                                context, 'Fats', _fats, (v) => _editedFats = v),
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
                              Icon(Icons.favorite_rounded,
                                  size: 16, color: context.auraTheme.success),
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
                                  ? context.auraTheme.success
                                  : (healthScore >= 50
                                      ? context.auraTheme.warning
                                      : context.auraTheme.error),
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
                                ? context.auraTheme.success
                                : (healthScore >= 50
                                    ? context.auraTheme.warning
                                    : context.auraTheme.error),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ——— AI COACH NOTE —————————————————————————————————————————————————
              if (tip != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tip.isWarning
                          ? context.auraTheme.warning.withValues(alpha: 0.12)
                          : theme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: tip.isWarning
                            ? context.auraTheme.warning.withValues(alpha: 0.4)
                            : theme.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              tip.isWarning
                                  ? Icons.warning_amber_rounded
                                  : Icons.auto_awesome,
                              color: tip.isWarning
                                  ? context.auraTheme.warning
                                  : theme.primary,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Your AI Coach',
                              style: GoogleFonts.sora(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: tip.isWarning
                                    ? context.auraTheme.warning
                                    : theme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tip.text,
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
              if (!isSample) Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Builder(
                  builder: (btnCtx) => TextButton.icon(
                    onPressed: _isSharing
                        ? null
                        : () => _shareResult(btnCtx, scaledCalories,
                            scaledProtein, scaledCarbs, scaledFats),
                    icon: _isSharing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(Icons.ios_share_rounded,
                            size: 18, color: theme.primary),
                    label: Text(
                      'Share',
                      style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: theme.primary),
                    ),
                  ),
                ),
              ),

              if (!isSample) const SizedBox(height: 8),

              if (!isSample) Center(
                child: TextButton.icon(
                  onPressed: widget.onDiscard,
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: context.auraTheme.error),
                  label: Text(
                    "Discard, don't save",
                    style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.auraTheme.error),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: content,
          ),
        ),
        // Pinned, with bottom room for the shell's floating tab bar.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
          child: isSample
              ? Row(
                  children: [
                    Expanded(
                      child: AppButton.secondary(
                        label: 'Close',
                        icon: Icons.close_rounded,
                        onPressed: widget.onDiscard,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppButton.primary(
                        label: 'Scan my meal',
                        icon: Icons.photo_camera_rounded,
                        onPressed: widget.onScanOwnMeal!,
                      ),
                    ),
                  ],
                )
              : Row(
            children: [
              // Fix Results (Opens complete edit modal)
              Expanded(
                child: AppButton.secondary(
                  label: 'Fix results',
                  icon: Icons.tune_rounded,
                  iconColor: context.auraTheme.warning,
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
                      llamaRecommendation:
                          widget.llamaResult.llamaRecommendation,
                    );
                    final cat = _selectedCategory ??
                        MealCategoryHelper.detectCategory(
                            _foodName, DateTime.now());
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
    );
  }

  Widget _buildFloatingTag(String text, AuraThemeExtension theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: theme.primary.withValues(alpha: 0.6), width: 1),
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
              Icon(Icons.edit_outlined,
                  size: 14, color: theme.textMuted.withValues(alpha: 0.45)),
            ],
          ),
        ),
      ),
    );
  }
}

// ——— Barcode Scanner Overlay (½-screen modal) ———————————————————
