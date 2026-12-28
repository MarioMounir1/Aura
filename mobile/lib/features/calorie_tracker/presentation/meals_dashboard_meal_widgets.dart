part of 'meals_dashboard_screen.dart';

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
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}

class _BarcodeNamePromptSheet extends StatefulWidget {
  final String barcode;
  final BarcodeService service;

  const _BarcodeNamePromptSheet({
    required this.barcode,
    required this.service,
  });

  @override
  State<_BarcodeNamePromptSheet> createState() =>
      _BarcodeNamePromptSheetState();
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
        final cleanMsg = AppErrorHandler.getUserMessage(
            e, 'Could not estimate nutrition. Please try again.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1F1F1F),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                  child:
                      Icon(Icons.auto_awesome, color: theme.primary, size: 22),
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
                if (v == null || v.trim().isEmpty)
                  return 'Please enter a product name';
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
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 24),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 50),
              child: PressScale(
                  scale: 0.97,
                  child: ElevatedButton(
                    onPressed: _isEstimating ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primary,
                      foregroundColor: context.auraTheme.onPrimary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                    child: _isEstimating
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.5, color: context.auraTheme.onPrimary),
                          )
                        : Text(
                            'Estimate Nutrition with AI',
                            style: GoogleFonts.sora(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                  )),
            ),
          ],
        ),
      ),
    );
  }
}

/// One logged meal in the Today list. Opens the editor.
class _MealRow extends StatelessWidget {
  final MealEntry meal;
  final VoidCallback onTap;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;

  const _MealRow({
    super.key,
    required this.meal,
    required this.onTap,
    required this.isFavorite,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final saved = meal.mealCategory;
    final category = saved != null && saved.isNotEmpty
        ? saved
        : MealCategoryHelper.detectCategory(meal.foodName, meal.createdAt);
    final kcal = Text.rich(
      TextSpan(children: [
        TextSpan(
            text: NumberFormat.decimalPattern().format(meal.calories.round()),
            style: AppType.body.copyWith(color: t.textPrimary)),
        TextSpan(
            text: ' kcal',
            style: AppType.caption.copyWith(color: t.textSecondary)),
      ]),
    );
    final large = isAccessibilityTextSize(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpace.lg, AppSpace.md, AppSpace.xs, AppSpace.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(meal.foodName,
                      maxLines: large ? 4 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
                  const SizedBox(height: 2),
                  Text(
                      '$category · ${DateFormat('HH:mm').format(meal.createdAt)}',
                      style: AppType.caption.copyWith(color: t.textSecondary)),
                  if (large) kcal,
                ],
              ),
            ),
            if (!large) ...[const SizedBox(width: AppSpace.md), kcal],
            IconButton(
              tooltip:
                  isFavorite ? 'Remove from favorites' : 'Save to favorites',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: onToggleFavorite,
              icon: Icon(
                isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: isFavorite ? t.carbs : t.textMuted,
                size: 22,
              ),
            ),
          ],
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

  Widget _buildNutrientRow(BuildContext context, String label, double consumed, double target,
      Color accentColor, String unit) {
    final double pct = target > 0 ? (consumed / target).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.auraTheme.textPrimary),
            ),
            Text(
              '${consumed.round()} / ${target.round()} $unit',
              style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.auraTheme.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            backgroundColor: context.auraTheme.border,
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
                style: GoogleFonts.sora(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: context.auraTheme.textPrimary),
              ),
              if (onChangeDietPlan != null)
                TextButton.icon(
                  onPressed: onChangeDietPlan,
                  icon: Icon(Icons.tune_rounded,
                      size: 16, color: context.auraTheme.primary),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _buildNutrientRow(context, 'Calories', caloriesConsumed, caloriesTarget,
              const Color(0xFFE07A5F), 'kcal'),
          _buildNutrientRow(context, 'Protein', proteinConsumed, proteinTarget,
              const Color(0xFF2563EB), 'g'),
          _buildNutrientRow(context, 'Carbs', carbsConsumed, carbsTarget,
              const Color(0xFFF59E0B), 'g'),
          _buildNutrientRow(context, 
              'Fats', fatsConsumed, fatsTarget, const Color(0xFF10B981), 'g'),
        ],
      ),
    );
  }
}
