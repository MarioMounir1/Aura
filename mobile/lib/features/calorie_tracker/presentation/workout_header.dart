part of 'workout_screen.dart';

class WeeklyCalendarRow extends StatelessWidget {
  final List<WeekDayDetail> weekScheduleDetails;
  final List<bool> completedDaysThisWeek;
  final bool isArabic;
  final String? todaySessionName;
  final bool isTodaySkipped;
  final void Function(WeekDayDetail detail) onDayTap;

  const WeeklyCalendarRow({
    super.key,
    required this.weekScheduleDetails,
    required this.completedDaysThisWeek,
    required this.isArabic,
    this.todaySessionName,
    this.isTodaySkipped = false,
    required this.onDayTap,
  });

  @override
  Widget build(BuildContext context) {
    final weekDayLabels = isArabic
        ? const ['إث', 'ثل', 'أر', 'خم', 'جم', 'سب', 'أح']
        : const ['M', 'Tu', 'W', 'Th', 'F', 'Sa', 'Su'];
    const weekDayFullNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday'
    ];
    final todayIndex = DateTime.now().weekday - 1;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (i) {
        final label = weekDayLabels[i];
        final bool isCompleted =
            (i < completedDaysThisWeek.length && completedDaysThisWeek[i]) ||
                (i < weekScheduleDetails.length &&
                    weekScheduleDetails[i].isCompleted);
        final bool isToday = (i == todayIndex);
        final bool isDaySkipped = (isToday && isTodaySkipped) ||
            (i < weekScheduleDetails.length &&
                weekScheduleDetails[i].isSkipped);

        final bool isFallbackRest = (i == 5 || i == 6);
        final dayDate = DateTime.now()
            .subtract(Duration(days: todayIndex))
            .add(Duration(days: i));
        final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
        final detail = (i < weekScheduleDetails.length &&
                weekScheduleDetails[i].dayName.isNotEmpty)
            ? weekScheduleDetails[i].copyWith(
                isCompleted: isCompleted,
                isToday: isToday,
                isSkipped: isDaySkipped,
                dateStr: dayDateStr,
                dayType: (isToday &&
                        todaySessionName != null &&
                        todaySessionName!.isNotEmpty)
                    ? todaySessionName!
                    : null,
              )
            : WeekDayDetail(
                dayName: weekDayFullNames[i],
                dateStr: dayDateStr,
                dayType: isCompleted
                    ? 'Completed'
                    : (isDaySkipped
                        ? 'Skipped'
                        : (isFallbackRest
                            ? 'Rest'
                            : (isToday
                                ? (todaySessionName ?? 'Today')
                                : 'Scheduled'))),
                isRest: isFallbackRest,
                isSkipped: isDaySkipped,
                isOverridden: false,
                isCompleted: isCompleted,
                isMissed: false,
                isFuture: i > todayIndex,
                isToday: isToday,
              );

        final isRest = !isCompleted &&
            !isDaySkipped &&
            (detail.isRest || detail.isSkipped);

        return GestureDetector(
          onTap: () => onDayTap(detail),
          behavior: HitTestBehavior.opaque,
          child: Column(children: [
            Text(label,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                  color: isToday
                      ? (isDaySkipped
                          ? const Color(0xFFD97706)
                          : context.auraTheme.primary)
                      : context.auraTheme.textSecondary,
                )),
            const SizedBox(height: 6),
            _buildDayCircleWidget(
              isCompleted: isCompleted,
              isToday: isToday,
              isRest: isRest,
              isSkipped: isDaySkipped,
            ),
          ]),
        );
      }),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// REDESIGNED WORKOUT TIMELINE WIDGETS
// ══════════════════════════════════════════════════════════════

class _WorkoutHeader extends StatelessWidget {
  final VoidCallback onActionTap;
  final bool showAction;
  final int streakDays;

  const _WorkoutHeader({
    required this.onActionTap,
    this.showAction = true,
    this.streakDays = 0,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr =
        DateFormat('EEEE, d MMM').format(DateTime.now()).toUpperCase();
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
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.auraTheme.textSecondary,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Workout Hub',
              style: GoogleFonts.inter(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        if (streakDays > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: const Color(0xFFFFD166).withOpacity(0.6), width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🔥', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 5),
                Text(
                  '$streakDays Day Streak',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.auraTheme.warning,
                  ),
                ),
              ],
            ),
          )
        else if (showAction)
          GestureDetector(
            onTap: onActionTap,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: context.auraTheme.primary,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Icon(
                  Icons.bolt_rounded,
                  color: context.auraTheme.onPrimary,
                  size: 22,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

void _showAIExerciseGuideModal(
    BuildContext context, String title, String targetSetsReps, bool isArabic) {
  final lower = title.toLowerCase();
  String muscleGroup = 'Chest & Triceps';
  String setupGuide =
      'Lie flat on the bench, grip the bar slightly wider than shoulder-width, and retract your shoulder blades.';
  String executionGuide =
      'Unrack the weight, lower it steadily to mid-chest while keeping elbows at a 45° angle, then explode upward.';
  String proTip =
      'Maintain a solid arch with feet planted firmly. Focus on squeezing your chest at peak contraction.';

  if (lower.contains('pulldown') || lower.contains('lat pull')) {
    muscleGroup = 'Lats & Upper Back';
    setupGuide =
        'Sit upright with thighs locked under the pad, grip the wide bar slightly wider than shoulder-width, and keep your chest lifted.';
    executionGuide =
        'Pull the bar smoothly down toward your upper chest by driving your elbows down and back. Pause and squeeze your lats, then return slowly with full control.';
    proTip =
        'Avoid swinging your torso backward. Focus on pulling through your elbows rather than your hands to maximize lat engagement.';
  } else if (lower.contains('pull up') ||
      lower.contains('pullup') ||
      lower.contains('chin up')) {
    muscleGroup = 'Lats, Upper Back & Biceps';
    setupGuide =
        'Hang from the bar with an overhand grip slightly wider than shoulder-width, depress your shoulder blades, and brace your core.';
    executionGuide =
        'Pull your chest toward the bar by driving elbows down toward your ribs, then lower yourself steadily to a full dead hang.';
    proTip =
        'Avoid kipping or swinging your legs. Control the eccentric lowering phase for maximum back growth.';
  } else if (lower.contains('face pull') || lower.contains('rear delt')) {
    muscleGroup = 'Rear Delts & Upper Back';
    setupGuide =
        'Set the cable pulley at upper-chest to eye level with a rope attachment, step back into a staggered stance, and grip with thumbs pointing back.';
    executionGuide =
        'Pull the rope toward your forehead while flaring your elbows high and externally rotating your shoulders at peak contraction.';
    proTip =
        'Keep the weight light and controlled—focus on squeezing your rear delts and upper back rather than leaning back.';
  } else if (lower.contains('row')) {
    muscleGroup = 'Mid-Back, Lats & Rhomboids';
    setupGuide =
        'Maintain a neutral spine with chest proud and core braced. Grip the handle or bar firmly with shoulders pulled down away from your ears.';
    executionGuide =
        'Drive your elbows straight back toward your hips, squeezing your shoulder blades together firmly before extending smoothly.';
    proTip =
        'Avoid rounding your lower back or jerking the weight with momentum. Hold the peak squeeze for a full second.';
  } else if (lower.contains('incline')) {
    muscleGroup = 'Upper Chest & Front Delts';
    setupGuide =
        'Set the bench angle to 30°, press your back firmly against the pad, and position dumbbells at upper chest level.';
    executionGuide =
        'Drive dumbbells straight up toward the ceiling, keeping wrists neutral. Lower smoothly under full tension.';
    proTip =
        'Do not set bench angle higher than 30° to prevent shifting load away from upper chest onto front shoulders.';
  } else if (lower.contains('overhead') || lower.contains('military')) {
    muscleGroup = 'Shoulders (Front & Side Delts)';
    setupGuide =
        'Stand tall with core braced, hold dumbbells/barbell at collarbone height with elbows stacked under wrists.';
    executionGuide =
        'Press vertically overhead until arms are fully extended. Lower with control back to shoulder level.';
    proTip =
        'Brace glutes and abs tight to avoid arching lower back during heavy overhead pressing.';
  } else if (lower.contains('lateral') || lower.contains('delt')) {
    muscleGroup = 'Side Deltoids';
    setupGuide =
        'Stand with slight forward lean, hold handles with neutral grip, lead slightly with your elbows.';
    executionGuide =
        'Raise arms outward in a broad arc until parallel to floor. Pause briefly before lowering smoothly.';
    proTip =
        'Avoid using momentum or shrugging shoulders. Treat it as a controlled lateral sweep.';
  } else if (lower.contains('fly') || lower.contains('crossover')) {
    muscleGroup = 'Inner Chest & Pectoralis Major';
    setupGuide =
        'Set pulleys at chest height, step forward into a staggered stance, and keep a subtle bend in elbows.';
    executionGuide =
        'Hug the handles together in front of your chest, squeezing hard at peak contraction.';
    proTip =
        'Think about hugging a big tree trunk to maintain optimal elbow angle throughout the entire range.';
  } else if (lower.contains('squat') || lower.contains('leg press')) {
    muscleGroup = 'Quadriceps & Glutes';
    setupGuide =
        'Position feet shoulder-width apart, keep chest lifted, and brace your core deeply.';
    executionGuide =
        'Sit back and down between your hips until thighs are parallel. Press through full foot to drive up.';
    proTip =
        'Ensure knees track in line with your toes throughout the entire movement.';
  } else if (lower.contains('deadlift') || lower.contains('rdl')) {
    muscleGroup = 'Hamstrings, Glutes & Lower Back';
    setupGuide =
        'Stand hip-width apart, hinge at your hips while keeping spine flat and chest upright.';
    executionGuide =
        'Lower bar down along your shins until feeling a stretch in hamstrings, then drive hips forward to stand.';
    proTip =
        'Keep the bar close to your body at all times to protect lower back and maximize hamstring tension.';
  } else if (lower.contains('leg curl') || lower.contains('hamstring')) {
    muscleGroup = 'Hamstrings';
    setupGuide =
        'Adjust the pad just above your heels and press your hips firmly into the bench throughout the set.';
    executionGuide =
        'Curl the pad smoothly toward your glutes, pause at peak contraction, and lower slowly without letting the stack slam.';
    proTip =
        'Keep your hips glued to the pad—lifting your hips shifts tension away from the hamstrings.';
  } else if (lower.contains('calf')) {
    muscleGroup = 'Calves (Gastrocnemius & Soleus)';
    setupGuide =
        'Place the balls of your feet firmly on the platform edge with knees straight (or slightly bent) and core braced.';
    executionGuide =
        'Lower heels into a full stretch at the bottom, then press high onto your toes and squeeze hard at the top.';
    proTip =
        'Pause for 1–2 seconds at both the bottom stretch and top peak to eliminate Achilles tendon bounce.';
  } else if (lower.contains('pushdown') ||
      lower.contains('tricep') ||
      lower.contains('skull') ||
      lower.contains('crusher')) {
    muscleGroup = 'Triceps';
    setupGuide =
        'Pin your elbows tightly against your sides (or stacked over shoulders for skull crushers) with wrists neutral.';
    executionGuide =
        'Extend your elbows smoothly to full lockout, squeezing the triceps hard before returning with control.';
    proTip =
        'Do not let your elbows flare out or drift forward—pure elbow hinge keeps 100% tension on the triceps.';
  } else if (lower.contains('curl') || lower.contains('bicep')) {
    muscleGroup = 'Biceps & Forearms';
    setupGuide =
        'Stand tall with elbows pinned at your sides, shoulders pulled back, and grip the bar or dumbbells firmly.';
    executionGuide =
        'Curl the weight smoothly up toward your shoulders, squeeze the biceps at the top, and lower slowly under control.';
    proTip =
        'Avoid swinging your torso or letting elbows travel forward. Control the lowering phase for 2–3 seconds.';
  } else if (lower.contains('crunch') ||
      lower.contains('leg raise') ||
      lower.contains('ab') ||
      lower.contains('core')) {
    muscleGroup = 'Core & Abdominals';
    setupGuide =
        'Brace your midsection, keep your lower back controlled, and avoid pulling on your neck.';
    executionGuide =
        'Curl your ribcage toward your pelvis (or raise your legs with pelvic tilt), exhaling firmly at peak contraction.';
    proTip =
        'Focus on spinal flexion rather than hip-flexor swinging to keep maximum tension on your abs.';
  }

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.auraTheme.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.auto_awesome_rounded,
                    color: context.auraTheme.onPrimary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: context.auraTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      targetSetsReps,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.auraTheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Animated GIF Demonstration Banner
          Builder(
            builder: (ctx) {
              final gifUrl = ExerciseMediaService.getGifUrl(title);
              if (gifUrl == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    height: 200,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: context.auraTheme.border),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CachedNetworkImage(
                          imageUrl: gifUrl,
                          fit: BoxFit.contain,
                          placeholder: (c, u) => Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: context.auraTheme.primary,
                              ),
                            ),
                          ),
                          errorWidget: (c, u, e) => Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.fitness_center_rounded,
                                    color: context.auraTheme.textSecondary,
                                    size: 36),
                                const SizedBox(height: 6),
                                Text(
                                  isArabic ? 'عرض الحركة' : 'Demonstration',
                                  style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: context.auraTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: context.auraTheme.textPrimary
                                  .withOpacity(0.7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_circle_filled_rounded,
                                    color: context.auraTheme.onPrimary, size: 12),
                                const SizedBox(width: 4),
                                Text(
                                  'FORM DEMO',
                                  style: GoogleFonts.inter(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: context.auraTheme.onPrimary,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.auraTheme.border, width: 1),
            ),
            child: Row(
              children: [
                Icon(Icons.track_changes_rounded,
                    color: context.auraTheme.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isArabic
                        ? 'العضلة المستهدفة: $muscleGroup'
                        : 'Primary Target: $muscleGroup',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.auraTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isArabic
                ? '💡 دليل الأداء الفني'
                : '💡 Execution & Technique Guide',
            style: GoogleFonts.inter(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: context.auraTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          _buildGuideStep(context, '1',
              isArabic ? 'الإعداد والوضعية' : 'Setup & Position', setupGuide),
          const SizedBox(height: 10),
          _buildGuideStep(context, '2', isArabic ? 'طريقة الحركة' : 'Movement Drive',
              executionGuide),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.auraTheme.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.tips_and_updates_rounded,
                    color: Color(0xFFFBBF24), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    proTip,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: context.auraTheme.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 50),
            child: PressScale(
                scale: 0.97,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.auraTheme.primary,
                    foregroundColor: context.auraTheme.onPrimary,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: Text(
                    isArabic ? 'تم، شكراً كوتش!' : 'Got it, Coach!',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.onPrimary,
                    ),
                  ),
                )),
          ),
        ],
      ),
    ),
  );
}

Widget _buildGuideStep(BuildContext context, String step, String title, String body) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(
          color: Color(0xFFC2552B),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            step,
            style: GoogleFonts.inter(
                fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.auraTheme.textPrimary),
            ),
            const SizedBox(height: 3),
            Text(
              body,
              style: GoogleFonts.inter(
                  fontSize: 12.5, color: context.auraTheme.textSecondary, height: 1.4),
            ),
          ],
        ),
      ),
    ],
  );
}
