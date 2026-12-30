part of 'workout_screen.dart';

class CoachChatMessage {
  final String text;
  final bool isUser;
  final bool isTyping;
  final bool isError;
  final String? retryQuery;

  const CoachChatMessage({
    required this.text,
    required this.isUser,
    this.isTyping = false,
    this.isError = false,
    this.retryQuery,
  });
}

class CoachChatCard extends StatefulWidget {
  final String? coachNote;
  final bool isArabic;
  final Dio dio;
  final bool isFirstTime;
  final ValueChanged<CurrentSession> onSessionUpdated;
  final VoidCallback
      onRoutineUpdated; // called after a change_plan or setup_routine is confirmed

  const CoachChatCard({
    super.key,
    required this.coachNote,
    required this.isArabic,
    required this.dio,
    required this.onSessionUpdated,
    required this.onRoutineUpdated,
    this.isFirstTime = false,
  });

  @override
  State<CoachChatCard> createState() => _CoachChatCardState();
}

class _CoachChatCardState extends State<CoachChatCard> {
  /// Free AI Coach messages left today (from X-Coach-Remaining); null = unknown/unlimited.
  int? _coachRemaining;

  final List<CoachChatMessage> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isInterpreting = false;

  @override
  void initState() {
    super.initState();
    if (widget.isFirstTime) {
      // Pre-seed the coach greeting for brand-new users
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _messages.add(CoachChatMessage(
              text: widget.isArabic
                  ? 'مرحباً! أنا مدربك الشخصي. لنبدأ بإعداد خطة تدريبية مخصصة لك. كم يوماً في الأسبوع تريد التدريب؟'
                  : "Hi! I'm your AI Coach 💪 Let's set up your personalized workout plan. How many days a week do you want to train, from 1 to 6?",
              isUser: false,
            ));
          });
          _scrollToBottom();
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _submit([String? retryMsg]) async {
    final msg = retryMsg ?? _controller.text.trim();
    if (msg.isEmpty || _isInterpreting) return;

    // Free users get a few AI Coach messages per day; the server enforces
    // the limit and answers 403 PREMIUM_REQUIRED once it's used up.
    final profileState = context.read<ProfileBloc>().state;
    final isPremium = profileState is ProfileLoaded && profileState.isPremium;
    if (!isPremium && _coachRemaining == 0) {
      AnalyticsService.instance.coachLimitHit();
      PurchaseService.instance.presentPaywall(context, trigger: 'coach_limit');
      return;
    }

    if (retryMsg == null) {
      _controller.clear();
    }

    setState(() {
      _messages.removeWhere((m) => m.isError && m.retryQuery == msg);
      if (retryMsg == null) {
        _messages.add(CoachChatMessage(text: msg, isUser: true));
      }
      _messages
          .add(const CoachChatMessage(text: '', isUser: false, isTyping: true));
      _isInterpreting = true;
    });
    _scrollToBottom();

    try {
      final resp = await widget.dio
          .post('/workouts/session/interpret', data: {'message': msg});
      AnalyticsService.instance.coachMessageSent();
      final remaining =
          int.tryParse(resp.headers.value('x-coach-remaining') ?? '');
      if (mounted) setState(() => _coachRemaining = remaining);
      final data = resp.data['data'];
      final intent = data?['intent'] as String? ?? 'unrecognized';
      final actionExecuted = data?['actionExecuted'] as bool? ?? false;
      final confirmationMsg =
          data?['confirmationMessage'] as String? ?? 'Session updated.';
      final updatedSessionJson = data?['currentSession'];

      if (updatedSessionJson != null) {
        final session =
            CurrentSession.fromJson(updatedSessionJson as Map<String, dynamic>);
        widget.onSessionUpdated(session);
      }

      if (actionExecuted) {
        widget.onRoutineUpdated();
      }

      if (mounted) {
        setState(() {
          _messages.removeWhere((m) => m.isTyping);
          _messages.add(CoachChatMessage(text: confirmationMsg, isUser: false));
          _isInterpreting = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      // Switched off while the chat was open: asking again hides it.
      if (e is DioException &&
          e.response?.data is Map &&
          e.response?.data['code'] == 'COACH_OFF') {
        await AppSwitches.instance.refresh(force: true);
      }
      if (mounted) {
        final isPremiumRequired = e is DioException &&
            (e.response?.statusCode == 403 ||
                (e.response?.data is Map &&
                    (e.response?.data['code'] == 'PREMIUM_REQUIRED' ||
                        (e.response?.data['error'] as String? ?? '')
                            .contains('Premium'))));

        final serverMsg = e is DioException && e.response?.data is Map
            ? e.response?.data['error'] as String?
            : null;
        setState(() {
          if (isPremiumRequired) _coachRemaining = 0;
          _messages.removeWhere((m) => m.isTyping);
          _messages.add(CoachChatMessage(
            text: isPremiumRequired
                ? (widget.isArabic
                    ? 'لقد استخدمت رسائل المدرب المجانية لليوم. اشترك في Premium لمدرب ذكي غير محدود!'
                    : (serverMsg ??
                        "You've used today's free AI Coach messages. Upgrade to Premium for an unlimited AI coach!"))
                : (widget.isArabic
                    ? 'تعذر الاتصال بالخادم الآن. اضغط لإعادة المحاولة.'
                    : 'Connection issue. Tap to retry sending.'),
            isUser: false,
            isError: !isPremiumRequired,
            retryQuery: isPremiumRequired ? null : msg,
          ));
          _isInterpreting = false;
        });
        _scrollToBottom();

        if (isPremiumRequired) {
          AnalyticsService.instance.coachLimitHit();
          PurchaseService.instance
              .presentPaywall(context, trigger: 'coach_limit');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final coachNote = widget.coachNote;
    final hasNote = coachNote != null && coachNote.trim().isNotEmpty;
    final isArabic = widget.isArabic;
    final profileState = context.watch<ProfileBloc>().state;
    final isPremium = profileState is ProfileLoaded && profileState.isPremium;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
        border: Border.all(color: context.auraTheme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Icon Badge + "Your Coach" Label & Note ─────────────
          if (hasNote) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: context.auraTheme.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(Icons.auto_awesome_rounded,
                        color: context.auraTheme.primary, size: 18),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isArabic ? 'مدربك الشخصي' : 'Your Coach',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.auraTheme.primary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        UnitConverter.textInUnits(
                            coachNote, context.watch<UnitCubit>().state),
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: context.auraTheme.textPrimary,
                          height: 1.45,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],

          // ── Chat Bubbles (if active conversation) ──────────────
          if (_messages.isNotEmpty) ...[
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.builder(
                controller: _scrollController,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  return _buildBubble(message, isArabic);
                },
              ),
            ),
            const SizedBox(height: 12),
          ],

          // ── Pill-Shaped Input Bar ──────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: context.auraTheme.border, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline_rounded,
                    color: context.auraTheme.textSecondary, size: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    readOnly: !isPremium && _coachRemaining == 0,
                    onTap: !isPremium && _coachRemaining == 0
                        ? () {
                            AnalyticsService.instance.coachLimitHit();
                            PurchaseService.instance.presentPaywall(context,
                                trigger: 'coach_limit');
                          }
                        : null,
                    enabled: !_isInterpreting,
                    style: GoogleFonts.inter(
                        fontSize: 13, color: context.auraTheme.textPrimary),
                    decoration: InputDecoration(
                      hintText: isArabic
                          ? 'اسأل مدربك أي شيء...'
                          : (!isPremium && _coachRemaining != null
                              ? (_coachRemaining == 0
                                  ? 'Free messages used today. Tap to upgrade'
                                  : 'Ask your coach ($_coachRemaining free left today)')
                              : 'Ask your coach anything'),
                      hintStyle: GoogleFonts.inter(
                          fontSize: 13, color: context.auraTheme.textSecondary),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 6),
                _AnimatedPressable(
                  onTap: _isInterpreting ? null : _submit,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: context.auraTheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: _isInterpreting
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(context.auraTheme.onPrimary),
                              ),
                            )
                          : Icon(Icons.arrow_upward_rounded,
                              color: context.auraTheme.onPrimary, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(CoachChatMessage message, bool isArabic) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8, left: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: context.auraTheme.primary,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(14),
              bottomLeft: Radius.circular(14),
              bottomRight: Radius.circular(2),
            ),
          ),
          child: Text(
            message.text,
            style: GoogleFonts.inter(
                fontSize: 12.5,
                color: context.auraTheme.onPrimary,
                fontWeight: FontWeight.w500),
          ),
        ),
      );
    }

    // Normal coach bubble
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8, right: 32),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: message.isError
              ? context.auraTheme.error.withValues(alpha: 0.12)
              : context.auraTheme.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomRight: Radius.circular(14),
            bottomLeft: Radius.circular(2),
          ),
          border: Border.all(
            color:
                message.isError ? Color(0xFFEF9A9A) : context.auraTheme.border,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  message.isError
                      ? Icons.error_outline_rounded
                      : Icons.auto_awesome_rounded,
                  color: message.isError
                      ? Color(0xFFD32F2F)
                      : context.auraTheme.primary,
                  size: 13,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: message.isTyping
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isArabic
                                  ? 'المدرب يفكر...'
                                  : 'Coach is thinking...',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: context.auraTheme.textSecondary,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 10,
                              height: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                    context.auraTheme.primary),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          UnitConverter.textInUnits(message.text,
                              context.watch<UnitCubit>().state),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: message.isError
                                ? Color(0xFFC62828)
                                : context.auraTheme.textPrimary,
                            height: 1.35,
                          ),
                        ),
                ),
              ],
            ),
            if (message.isError && message.retryQuery != null) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => _submit(message.retryQuery),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.refresh_rounded,
                        size: 12, color: Color(0xFFD32F2F)),
                    const SizedBox(width: 4),
                    Text(
                      isArabic ? 'إعادة المحاولة 🔄' : 'Tap to retry 🔄',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFFD32F2F),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// EXTRACTED COMPONENT 2: WorkoutExerciseRow (Isolated accordion state)
// ══════════════════════════════════════════════════════════════
