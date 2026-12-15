part of 'workout_screen.dart';

class WorkoutExerciseRow extends StatefulWidget {
  final SessionExercise exercise;
  final int index;
  final bool isFirst;
  final Dio dio;
  final bool isArabic;
  final ValueChanged<CurrentSession> onSessionUpdated;

  const WorkoutExerciseRow({
    super.key,
    required this.exercise,
    required this.index,
    required this.isFirst,
    required this.dio,
    required this.isArabic,
    required this.onSessionUpdated,
  });

  @override
  State<WorkoutExerciseRow> createState() => _WorkoutExerciseRowState();
}

class _WorkoutExerciseRowState extends State<WorkoutExerciseRow> {
  bool _isExpanded = false;
  bool _showAlternatives = false;
  bool _isLoadingAlternatives = false;
  bool _isSwapping = false;
  List<dynamic>? _alternatives;

  Future<void> _toggleAlternatives() async {
    if (_showAlternatives) {
      setState(() {
        _showAlternatives = false;
      });
      return;
    }

    setState(() {
      _showAlternatives = true;
    });

    if (_alternatives == null) {
      final exId = widget.exercise.id;
      if (exId == null || exId.isEmpty) {
        setState(() {
          _alternatives = [];
        });
        return;
      }

      setState(() {
        _isLoadingAlternatives = true;
      });

      try {
        final resp =
            await widget.dio.get('/workouts/exercises/$exId/alternatives');
        final data = resp.data['data'] as List<dynamic>? ?? [];
        if (mounted) {
          setState(() {
            _alternatives = data;
            _isLoadingAlternatives = false;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _alternatives = [];
            _isLoadingAlternatives = false;
          });
        }
      }
    }
  }

  Future<void> _performSwap(String altName) async {
    if (_isSwapping) return;
    setState(() {
      _isSwapping = true;
    });

    try {
      final resp = await widget.dio.post(
        '/workouts/session/interpret',
        data: {'message': 'swap ${widget.exercise.name} for $altName'},
      );
      final data = resp.data['data'];
      final updatedSessionJson = data?['currentSession'];

      if (updatedSessionJson != null) {
        final session =
            CurrentSession.fromJson(updatedSessionJson as Map<String, dynamic>);
        widget.onSessionUpdated(session);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.isArabic
                ? 'فشل تبديل التمرين'
                : 'Failed to swap exercise'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSwapping = false;
          _showAlternatives = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final ex = widget.exercise;
    final i = widget.index;
    final isFirst = widget.isFirst;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AnimatedPressable(
            onTap: () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Index badge
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: isFirst
                        ? theme.primary.withValues(alpha: 0.15)
                        : theme.surfaceVariant,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isFirst ? theme.primary : theme.border,
                      width: 1.2,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '${i + 1}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: isFirst ? theme.primary : theme.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Exercise name + muscle group
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              ex.name,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight:
                                    isFirst ? FontWeight.w700 : FontWeight.w600,
                                color: theme.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (ex.isPlateaued) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _C.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: _C.amber.withValues(alpha: 0.4),
                                    width: 0.8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.show_chart_rounded,
                                      color: _C.amber, size: 10),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Plateau',
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: _C.amber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        ex.muscleGroup,
                        style: GoogleFonts.inter(
                            fontSize: 10, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),

                // Sets badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.surfaceVariant,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '${ex.targetSets} sets',
                    style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary),
                  ),
                ),
                const SizedBox(width: 8),

                // Alternatives Swap Icon Badge Button (34x34px, 10px corner radius, bg-accent background, text-accent icon, 0 0 8px accent glow)
                _AnimatedPressable(
                  onTap: _toggleAlternatives,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _C.cyan
                          .withValues(alpha: _showAlternatives ? 0.25 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(
                          color:
                              Color(0x4000BCD4), // 0 0 8px rgba(0,188,212,0.25)
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.swap_horiz_rounded,
                        color: _C.cyan,
                        size: 16,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),

                // Chevron accordion indicator
                Icon(
                  _isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: _C.textMut,
                  size: 20,
                ),
              ],
            ),
          ),

          // Accordion Expanded Alternatives Body
          if (_showAlternatives) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _C.cardElev,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _C.cyan.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.swap_horiz_rounded,
                          color: _C.cyan, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        widget.isArabic ? 'التمارين البديلة' : 'ALTERNATIVES',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: _C.cyan,
                          letterSpacing: 0.8,
                        ),
                      ),
                      if (_isSwapping) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            valueColor: AlwaysStoppedAnimation<Color>(_C.cyan),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_isLoadingAlternatives)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Center(
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(_C.cyan),
                          ),
                        ),
                      ),
                    )
                  else if (_alternatives == null || _alternatives!.isEmpty)
                    Text(
                      widget.isArabic
                          ? 'لا توجد بدائل مدرجة لهذا التمرين بعد'
                          : 'No alternatives listed for this one yet',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: _C.textMut,
                        fontStyle: FontStyle.italic,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _alternatives!.map<Widget>((dynamic alt) {
                        final altName = (alt is Map
                                ? alt['name']
                                : alt.toString()) as String? ??
                            'Alternative';
                        return InkWell(
                          onTap:
                              _isSwapping ? null : () => _performSwap(altName),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _C.cyan.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _C.cyan.withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              altName,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _C.textPri,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ],

          // Accordion Expanded Coach Note Body
          if (_isExpanded) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _C.cardElev,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _C.borderMid),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lightbulb_outline_rounded,
                      color: _C.amber, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ex.coachNote ??
                          (ex.lastWeekWeight != null
                              ? 'Target matching ${ex.lastWeekWeight}kg × ${ex.lastWeekReps} reps.'
                              : 'First time on this exercise — start conservative and focus on form.'),
                      style: GoogleFonts.inter(
                          fontSize: 12, color: _C.textSec, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Reusable Press Motion Scale Feedback Widget ──────────────

class _AnimatedPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _AnimatedPressable({
    required this.child,
    this.onTap,
  });

  @override
  State<_AnimatedPressable> createState() => _AnimatedPressableState();
}

class _AnimatedPressableState extends State<_AnimatedPressable> {
  bool _isPressed = false;

  void _onTapDown(TapDownDetails details) {
    if (widget.onTap != null) {
      setState(() => _isPressed = true);
    }
  }

  void _onTapUp(TapUpDetails details) {
    if (_isPressed) {
      setState(() => _isPressed = false);
    }
  }

  void _onTapCancel() {
    if (_isPressed) {
      setState(() => _isPressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedScale(
        scale: _isPressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

// ── Dashed Circle Painter for Rest Days ──────────────────────

class _DashedCirclePainter extends CustomPainter {
  final Color color;
  final double strokeWidth;

  _DashedCirclePainter({required this.color, this.strokeWidth = 1.0});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    const dashCount = 12;
    const dashArc = (2 * 3.141592653589793) / dashCount;
    const drawArc = dashArc * 0.55;

    for (int i = 0; i < dashCount; i++) {
      final startAngle = i * dashArc;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        drawArc,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}

// ── Weekly Calendar Day Circle Builder ────────────────────────

Widget _buildDayCircleWidget({
  required bool isCompleted,
  required bool isToday,
  required bool isRest,
  bool isSkipped = false,
}) {
  if (isCompleted) {
    return Container(
      width: 28,
      height: 28,
      decoration: const BoxDecoration(
        color: _C.success,
        shape: BoxShape.circle,
      ),
      child: const Center(
        child: Icon(Icons.check_rounded, color: Colors.white, size: 13),
      ),
    );
  } else if (isSkipped) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: const Color(0xFFD97706),
          width: isToday ? 2.5 : 1.2,
        ),
      ),
      child: const Center(
        child: Icon(Icons.do_not_disturb_on_rounded,
            color: Color(0xFFD97706), size: 13),
      ),
    );
  } else if (isToday) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.surface,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFC2552B), width: 2.5),
      ),
    );
  } else if (isRest) {
    return CustomPaint(
      size: const Size(28, 28),
      painter:
          _DashedCirclePainter(color: AppColors.borderMid, strokeWidth: 1.0),
    );
  } else {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.borderMid, width: 1.0),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// EXTRACTED COMPONENT 3: WeeklyCalendarRow (Isolated status dots)
// ══════════════════════════════════════════════════════════════
