// lib/features/calorie_tracker/presentation/workout_screen.dart
// Aura — Workout Hub (Full Dynamic Refactor)
//
// State Machine:
//   unconfigured → loading → ready → activeWorkout
//
// Flow:
//   1. onInit: GET /workouts/routine → unconfigured | ready
//   2. unconfigured → CoachChatCard with greeting (AI-chat-only setup)
//   3. User types → POST /workouts/session/interpret → setup_routine → state = ready
//   4. Start Workout → state = activeWorkout (inline tracker)
//   5. Finish → state = ready, sets cleared

import '../../../core/widgets/press_scale.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/number_input.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../core/cubit/unit_cubit.dart';
import '../../../core/services/analytics_service.dart';
import '../../premium/data/services/purchase_service.dart';
import '../../profile/presentation/bloc/profile_bloc.dart';
import '../../profile/presentation/bloc/profile_state.dart';
import '../data/models/workout_models.dart';
import 'bloc/workout_bloc.dart';
import 'bloc/workout_event.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/services/notification_service.dart';
import 'bloc/workout_state.dart';

import 'workout_plan_wizard.dart';
import 'widgets/train_hub.dart';
import 'widgets/home_today.dart' show SectionTitle, PrimaryActionButton;
import '../../../core/theme/app_tokens.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../data/services/exercise_media_service.dart';
import '../data/services/workout_outbox.dart';

part 'workout_coach_chat.dart';
part 'workout_exercise_row.dart';
part 'workout_header.dart';

// ── State Machine ─────────────────────────────────────────────
enum WorkoutHubState { unconfigured, loading, ready, activeWorkout }

typedef _C = AppColors;

// ── Active Workout In-Place Set Draft ────────────────────────
class _ActiveSetDraft {
  final int setIndex;
  final String label;
  double weight;
  int reps;
  bool isCompleted;
  String? workoutExerciseId;

  _ActiveSetDraft({
    required this.setIndex,
    required this.label,
    required this.weight,
    required this.reps,
    this.isCompleted = false,
    this.workoutExerciseId,
  });

  Map<String, dynamic> toJson() => {
        'setIndex': setIndex,
        'label': label,
        'weight': weight,
        'reps': reps,
        'isCompleted': isCompleted,
        if (workoutExerciseId != null) 'workoutExerciseId': workoutExerciseId,
      };

  factory _ActiveSetDraft.fromJson(Map<String, dynamic> json) =>
      _ActiveSetDraft(
        setIndex: json['setIndex'] as int? ?? 1,
        label: json['label'] as String? ?? 'Working Set',
        weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
        reps: json['reps'] as int? ?? 10,
        isCompleted: json['isCompleted'] as bool? ?? false,
        workoutExerciseId: json['workoutExerciseId'] as String?,
      );
}

// ═══════════════════════════════════════════════════════════════
// WorkoutScreen
// ═══════════════════════════════════════════════════════════════

class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({super.key});

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // ── State ──────────────────────────────────────────────────
  WorkoutHubState _state = WorkoutHubState.loading;
  int _activeDays = 4;
  RoutineSuggestion? _activeRoutine;
  CurrentSession? _currentSession;
  String? _errorMessage;
  String? _swapSuggestionNote;
  bool _overtrainingRisk = false;
  String? _overtrainingNote;
  int? _expandedExerciseIndex;
  List<WeekDayDetail> _weekScheduleDetails = [];

  bool _showAllExercises = false;

  // ── Streak & Real-Time Weekly Completion ──────────────────────
  int _streakDays = 0;
  List<bool> _completedDaysThisWeek = List.filled(7, false);
  bool _isRefreshingInPlace = false;

  // ── In-Place Active Workout Session State ──────────────────────
  int _activeExerciseIndex = 0;
  Timer? _sessionTimer;
  int _sessionElapsedSeconds = 0;
  int? _sessionStartTimeMs;
  String? _activeSessionId;
  Timer? _restTimer;
  int _restSecondsRemaining = 0;
  int? _restEndTimeMs;
  int _totalRestSeconds = 90;
  final Map<int, List<_ActiveSetDraft>> _activeExerciseSets = {};

  late final Dio _dio;
  final _outbox = WorkoutOutbox();
  String _lastLoadedDate = DateTime.now().toIso8601String().split("T")[0];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dio = ApiClient().dio;
    _loadCachedRoutine().then((_) {
      _loadRoutine(silent: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionTimer?.cancel();
    _restTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (_state == WorkoutHubState.activeWorkout) {
        _persistActiveWorkoutState();
      }
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_outbox.flush());
      final currentTodayStr = DateTime.now().toIso8601String().split('T')[0];
      if (_lastLoadedDate != currentTodayStr) {
        _lastLoadedDate = currentTodayStr;
        _loadRoutine(silent: true);
      }
      if (_state == WorkoutHubState.activeWorkout &&
          _sessionStartTimeMs != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        setState(() {
          _sessionElapsedSeconds = ((nowMs - _sessionStartTimeMs!) / 1000)
              .floor()
              .clamp(0, 86400 * 2);
          if (_restEndTimeMs != null) {
            final remaining = ((_restEndTimeMs! - nowMs) / 1000).ceil();
            _restSecondsRemaining = remaining > 0 ? remaining : 0;
          }
        });
        _startSessionTimer();
        if (_restSecondsRemaining > 0 && _restEndTimeMs != null) {
          _startRestTimerCountdownFromEpoch(_restEndTimeMs!);
        }
      }
    }
  }

  static const String _cachedRoutineKey = 'cached_workout_routine_payload';
  static const String _completedDatesKey = 'completed_workout_dates_v1';
  static const String _workoutSummaryPrefix = 'workout_summary_';

  // Active workout persistence keys (ensures session survives backgrounding & app kills)
  static const String _activeWorkoutIsActiveKey = 'active_workout_is_active';
  static const String _activeWorkoutStartTimeKey =
      'active_workout_start_epoch_ms';
  static const String _activeWorkoutExerciseIndexKey =
      'active_workout_exercise_index';
  static const String _activeWorkoutSetsDataKey =
      'active_workout_sets_data_json';
  static const String _activeWorkoutSessionIdKey = 'active_workout_session_id';
  static const String _activeWorkoutRestEndKey =
      'active_workout_rest_end_epoch_ms';
  static const String _activeWorkoutRestTotalKey =
      'active_workout_rest_total_seconds';

  final Map<String, Map<String, dynamic>> _savedSessionSummaries = {};

  Future<void> _persistActiveWorkoutState() async {
    if (_state != WorkoutHubState.activeWorkout) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_activeWorkoutIsActiveKey, true);
      if (_sessionStartTimeMs != null) {
        await prefs.setInt(_activeWorkoutStartTimeKey, _sessionStartTimeMs!);
      }
      await prefs.setInt(_activeWorkoutExerciseIndexKey, _activeExerciseIndex);
      if (_activeSessionId != null) {
        await prefs.setString(_activeWorkoutSessionIdKey, _activeSessionId!);
      }
      if (_restSecondsRemaining > 0 && _restEndTimeMs != null) {
        await prefs.setInt(_activeWorkoutRestEndKey, _restEndTimeMs!);
        await prefs.setInt(_activeWorkoutRestTotalKey, _totalRestSeconds);
      } else {
        await prefs.remove(_activeWorkoutRestEndKey);
        await prefs.remove(_activeWorkoutRestTotalKey);
      }

      final Map<String, dynamic> setsMap = {};
      _activeExerciseSets.forEach((key, list) {
        setsMap[key.toString()] = list.map((s) => s.toJson()).toList();
      });
      await prefs.setString(_activeWorkoutSetsDataKey, jsonEncode(setsMap));
    } catch (_) {}
  }

  Future<void> _clearActiveWorkoutPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeWorkoutIsActiveKey);
      await prefs.remove(_activeWorkoutStartTimeKey);
      await prefs.remove(_activeWorkoutExerciseIndexKey);
      await prefs.remove(_activeWorkoutSetsDataKey);
      await prefs.remove(_activeWorkoutSessionIdKey);
      await prefs.remove(_activeWorkoutRestEndKey);
      await prefs.remove(_activeWorkoutRestTotalKey);
    } catch (_) {}
  }

  Future<bool> _restoreActiveWorkoutState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isActive = prefs.getBool(_activeWorkoutIsActiveKey) ?? false;
      if (!isActive) return false;

      final startMs = prefs.getInt(_activeWorkoutStartTimeKey);
      if (startMs == null) return false;

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      // Stale guard: discard only if older than 20 hours to prevent abandoned past sessions from lingering
      if (nowMs - startMs > 20 * 60 * 60 * 1000) {
        await _clearActiveWorkoutPersistedState();
        return false;
      }

      _sessionStartTimeMs = startMs;
      _sessionElapsedSeconds =
          ((nowMs - startMs) / 1000).floor().clamp(0, 86400 * 2);
      _activeExerciseIndex = prefs.getInt(_activeWorkoutExerciseIndexKey) ?? 0;
      _activeSessionId = prefs.getString(_activeWorkoutSessionIdKey);

      final rawSetsJson = prefs.getString(_activeWorkoutSetsDataKey);
      if (rawSetsJson != null && rawSetsJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawSetsJson) as Map<String, dynamic>;
          _activeExerciseSets.clear();
          decoded.forEach((key, value) {
            final idx = int.tryParse(key);
            if (idx != null && value is List) {
              _activeExerciseSets[idx] = value
                  .whereType<Map<String, dynamic>>()
                  .map((item) => _ActiveSetDraft.fromJson(item))
                  .toList();
            }
          });
        } catch (_) {}
      }

      final restEndMs = prefs.getInt(_activeWorkoutRestEndKey);
      final restTotal = prefs.getInt(_activeWorkoutRestTotalKey) ?? 90;
      if (restEndMs != null && restEndMs > nowMs) {
        final remaining = ((restEndMs - nowMs) / 1000).ceil();
        _restEndTimeMs = restEndMs;
        _totalRestSeconds = restTotal;
        _restSecondsRemaining = remaining;
        _startRestTimerCountdownFromEpoch(restEndMs);
      } else {
        _restSecondsRemaining = 0;
        _restEndTimeMs = null;
      }

      _startSessionTimer();

      if (mounted) {
        setState(() {
          _state = WorkoutHubState.activeWorkout;
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadCachedRoutine() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. Load saved session summaries and completed dates
      final completedDates =
          prefs.getStringList(_completedDatesKey) ?? <String>[];
      for (final dateStr in completedDates) {
        final summaryStr = prefs.getString('$_workoutSummaryPrefix$dateStr');
        if (summaryStr != null && summaryStr.isNotEmpty) {
          try {
            _savedSessionSummaries[dateStr] =
                jsonDecode(summaryStr) as Map<String, dynamic>;
          } catch (_) {}
        }
      }

      // 2. Clean up any previously mock-seeded summaries so unstarted workouts are never logged
      final mockKeysToRemove = <String>[];
      for (final entry in _savedSessionSummaries.entries) {
        final s = entry.value;
        if (s['routineName'] == 'Upper Session' &&
            s['totalRepsCompleted'] == 138 &&
            s['totalVolumeKg'] == 3780.0) {
          mockKeysToRemove.add(entry.key);
        }
      }
      for (final k in mockKeysToRemove) {
        _savedSessionSummaries.remove(k);
        completedDates.remove(k);
        await prefs.remove('$_workoutSummaryPrefix$k');
      }
      if (mockKeysToRemove.isNotEmpty) {
        await prefs.setStringList(_completedDatesKey, completedDates);
      }

      // 3. Restore any in-progress active workout before applying cached routine
      final hasActiveWorkout = await _restoreActiveWorkoutState();

      // 4. Load cached routine payload
      final cachedStr = prefs.getString(_cachedRoutineKey);
      if (cachedStr != null && cachedStr.isNotEmpty) {
        final decoded = jsonDecode(cachedStr) as Map<String, dynamic>;
        if (mounted) {
          _applyRoutineData(decoded, preserveActiveState: hasActiveWorkout);
        }
      }
    } catch (_) {
      // Ignore cache read errors
    }
  }

  Future<void> _persistWorkoutSummary(
      String dateStr, Map<String, dynamic> summaryData) async {
    try {
      _savedSessionSummaries[dateStr] = summaryData;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          '$_workoutSummaryPrefix$dateStr', jsonEncode(summaryData));
      final completedDates =
          prefs.getStringList(_completedDatesKey) ?? <String>[];
      if (!completedDates.contains(dateStr)) {
        completedDates.add(dateStr);
        await prefs.setStringList(_completedDatesKey, completedDates);
      }
    } catch (_) {}
  }

  Future<void> _saveCachedRoutine(Map<String, dynamic> rootData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedRoutineKey, jsonEncode(rootData));
    } catch (_) {
      // Ignore cache write errors
    }
  }

  void _applyRoutineData(Map<String, dynamic> rootData,
      {bool preserveActiveState = false}) {
    final data = rootData['routine'] as Map<String, dynamic>?;
    final sessionData = rootData['currentSession'] as Map<String, dynamic>?;
    final swapNote = rootData['swapSuggestionNote'] as String?;
    if (data == null) return;

    final splitType = data['splitType'] as String;
    final splitName =
        data['splitName'] as String? ?? data['splitType'] as String;
    final days = data['daysPerWeek'] as int? ?? 4;
    final suggestions = RoutineCatalogue.forDays(days);
    final found = suggestions.where((s) => s.splitType == splitType).toList();
    final streak = (rootData['streakDays'] as num?)?.toInt() ?? 0;
    final completedList = (rootData['completedDaysThisWeek'] as List<dynamic>?)
            ?.map((e) => e == true)
            .toList() ??
        List.filled(7, false);

    final rawWeekDetails = data['weekScheduleDetails'] as List<dynamic>?;
    final now = DateTime.now();
    final todayIndex = now.weekday - 1; // Mon = 0, Sun = 6
    final monday = now.subtract(Duration(days: todayIndex));
    const dayNamesShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

    final List<String> scheduleDays = (data['weekSchedule'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        (found.isNotEmpty ? found.first.breakdown : <String>[]);

    final todaySessionObj =
        sessionData != null ? CurrentSession.fromJson(sessionData) : null;
    final List<WeekDayDetail> weekDetails =
        (rawWeekDetails != null && rawWeekDetails.isNotEmpty)
            ? List.generate(7, (i) {
                final dayDate = monday.add(Duration(days: i));
                final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
                final base = i < rawWeekDetails.length
                    ? WeekDayDetail.fromJson(
                        rawWeekDetails[i] as Map<String, dynamic>)
                    : null;
                final isToday = i == todayIndex;
                final isPast = i < todayIndex;
                final isCompleted =
                    _savedSessionSummaries.containsKey(dayDateStr) ||
                        (i < completedList.length && completedList[i]) ||
                        (base?.isCompleted ?? false);
                final isRest = base?.isRest ?? false;
                final dayType = (isToday &&
                        todaySessionObj?.todayDayName != null &&
                        todaySessionObj!.todayDayName.isNotEmpty)
                    ? todaySessionObj.todayDayName
                    : (base?.dayType ??
                        (i < scheduleDays.length ? scheduleDays[i] : 'Rest'));

                return (base ??
                        WeekDayDetail(
                          dayName: dayNamesShort[i],
                          dateStr: dayDateStr,
                          dayType: dayType,
                          isRest: isRest,
                          isSkipped: false,
                          isOverridden: false,
                          isCompleted: isCompleted,
                          isMissed: isPast && !isCompleted && !isRest,
                          isFuture: i > todayIndex,
                          isToday: isToday,
                        ))
                    .copyWith(
                  dayName: dayNamesShort[i],
                  dateStr: dayDateStr,
                  dayType: dayType,
                  isToday: isToday,
                  isCompleted: isCompleted,
                );
              })
            : List.generate(7, (i) {
                final dayDate = monday.add(Duration(days: i));
                final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
                final dType = (i == todayIndex &&
                        todaySessionObj?.todayDayName != null &&
                        todaySessionObj!.todayDayName.isNotEmpty)
                    ? todaySessionObj.todayDayName
                    : (i < scheduleDays.length ? scheduleDays[i] : 'Rest');
                final isRest = dType.toLowerCase().contains('rest');
                final isToday = i == todayIndex;
                final isPast = i < todayIndex;
                final isCompleted =
                    _savedSessionSummaries.containsKey(dayDateStr) ||
                        (i < completedList.length && completedList[i]);
                return WeekDayDetail(
                  dayName: dayNamesShort[i],
                  dateStr: dayDateStr,
                  dayType: dType,
                  isRest: isRest,
                  isSkipped: false,
                  isOverridden: false,
                  isCompleted: isCompleted,
                  isMissed: isPast && !isCompleted && !isRest,
                  isFuture: i > todayIndex,
                  isToday: isToday,
                );
              });

    // ── Merge locally persisted completed workouts ──────────────────
    for (int i = 0; i < 7; i++) {
      final dayDate = monday.add(Duration(days: i));
      final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
      if (_savedSessionSummaries.containsKey(dayDateStr)) {
        if (i < completedList.length) {
          completedList[i] = true;
        }
        if (i < weekDetails.length) {
          weekDetails[i] = weekDetails[i].copyWith(
            isCompleted: true,
            isMissed: false,
          );
        }
      }
    }

    final overtrainRisk = data['overtrainingRisk'] as bool? ?? false;
    final overtrainNote = data['overtrainingNote'] as String?;

    if (!mounted) return;
    setState(() {
      _streakDays = streak;
      _completedDaysThisWeek = completedList;
      _weekScheduleDetails = weekDetails;
      _swapSuggestionNote = swapNote;
      _overtrainingRisk = overtrainRisk;
      _overtrainingNote = overtrainNote;
      _activeDays = days;
      _activeRoutine = found.isNotEmpty
          ? found.first
          : RoutineSuggestion(
              name: splitName,
              splitType: splitType,
              tagline: data['description'] as String? ?? '',
              breakdown: (data['weekSchedule'] as List<dynamic>?)
                      ?.map((e) => e.toString())
                      .toList() ??
                  [],
            );
      _currentSession =
          sessionData != null ? CurrentSession.fromJson(sessionData) : null;
      if (!preserveActiveState && _state != WorkoutHubState.activeWorkout) {
        _state = WorkoutHubState.ready;
      }
      _isRefreshingInPlace = false;
    });
  }

  // ── Load existing routine from backend ─────────────────────
  Future<void> _loadRoutine({bool silent = false}) async {
    if (!mounted) return;
    setState(() => _isRefreshingInPlace = true);
    try {
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      _lastLoadedDate = todayStr;
      // First, so the plan counts workouts that were finished offline.
      await _outbox.flush();
      final resp = await _dio.get('/workouts/routine?date=$todayStr');
      if (!mounted) return;
      final rootData =
          resp.data is Map ? resp.data['data'] as Map<String, dynamic>? : null;
      final data = rootData?['routine'] as Map<String, dynamic>?;
      if (data != null && rootData != null) {
        // Backend returned a saved routine
        _applyRoutineData(rootData,
            preserveActiveState: _state == WorkoutHubState.activeWorkout);
        _saveCachedRoutine(rootData);
      } else {
        if (!mounted) return;
        final prefs = await SharedPreferences.getInstance();
        final hasCache = prefs.containsKey(_cachedRoutineKey);
        if (!hasCache) {
          setState(() {
            _isRefreshingInPlace = false;
            if (_state != WorkoutHubState.activeWorkout) {
              _state = WorkoutHubState.unconfigured;
              _activeRoutine = null;
            }
          });
        } else {
          setState(() => _isRefreshingInPlace = false);
        }
      }
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _isRefreshingInPlace = false;
        if (_state != WorkoutHubState.activeWorkout && _activeRoutine == null) {
          _state = WorkoutHubState.unconfigured;
          _activeRoutine = null;
          if (e.response?.statusCode != 404 && e.response?.statusCode != 401) {
            _errorMessage = 'Could not load routine. Please try again.';
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRefreshingInPlace = false;
        if (_state != WorkoutHubState.activeWorkout && _activeRoutine == null) {
          _state = WorkoutHubState.unconfigured;
          _activeRoutine = null;
        }
      });
    }
  }

  // ── Active Workout In-Place Helpers ──────────────────────────
  List<SessionExercise> _getEffectiveExercises() {
    if (_currentSession != null && _currentSession!.exercises.isNotEmpty) {
      return _currentSession!.exercises;
    }
    return const [
      SessionExercise(
        name: 'Barbell Bench Press',
        targetSets: 3,
        muscleGroup: 'Chest · Triceps',
        lastWeekWeight: 80,
        lastWeekReps: 8,
      ),
      SessionExercise(
        name: 'Incline Dumbbell Press',
        targetSets: 3,
        muscleGroup: 'Upper Chest',
        lastWeekWeight: 28,
        lastWeekReps: 10,
      ),
      SessionExercise(
        name: 'Overhead Press',
        targetSets: 3,
        muscleGroup: 'Front Delts',
        lastWeekWeight: 50,
        lastWeekReps: 8,
      ),
      SessionExercise(
        name: 'Cable Lateral Raises',
        targetSets: 3,
        muscleGroup: 'Side Delts',
        lastWeekWeight: 12,
        lastWeekReps: 12,
      ),
      SessionExercise(
        name: 'Cable Chest Flyes',
        targetSets: 3,
        muscleGroup: 'Chest',
        lastWeekWeight: 20,
        lastWeekReps: 12,
      ),
    ];
  }

  String _formatDuration(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  void _startWorkout() {
    // A workout kept running in the background goes on where it was.
    if (_sessionStartTimeMs != null) {
      setState(() => _state = WorkoutHubState.activeWorkout);
      return;
    }

    final exercises = _getEffectiveExercises();

    _activeExerciseSets.clear();
    for (int i = 0; i < exercises.length; i++) {
      final ex = exercises[i];
      final setsCount = ex.targetSets > 0 ? ex.targetSets : 3;
      final isBw = _isBodyweightExercise(ex.name);
      final defaultWeight =
          (ex.lastWeekWeight != null && ex.lastWeekWeight! >= 0)
              ? ex.lastWeekWeight!
              : (isBw ? 0.0 : _firstTimeWeight);
      final defaultReps = (ex.lastWeekReps != null && ex.lastWeekReps! > 0)
          ? ex.lastWeekReps!
          : 10;

      _activeExerciseSets[i] = List.generate(setsCount, (sIdx) {
        return _ActiveSetDraft(
          setIndex: sIdx + 1,
          label: sIdx == setsCount - 1 ? 'Top Set' : 'Working Set',
          weight: defaultWeight,
          reps: defaultReps,
          workoutExerciseId: ex.workoutExerciseId ?? ex.id,
        );
      });
    }

    _activeExerciseIndex = 0;
    _sessionStartTimeMs = DateTime.now().millisecondsSinceEpoch;
    _sessionElapsedSeconds = 0;
    _startSessionTimer();

    final sessionId = WorkoutOutbox.newId();
    _activeSessionId = sessionId;
    context.read<WorkoutBloc>().add(StartWorkoutSession(
          sessionId,
          _workoutName,
          initialExercises: exercises,
        ));

    setState(() {
      _state = WorkoutHubState.activeWorkout;
    });

    _persistActiveWorkoutState();
  }

  String get _workoutName => _currentSession?.routineName ?? 'Live Workout';

  void _startSessionTimer() {
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_sessionStartTimeMs != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final elapsed =
            ((nowMs - _sessionStartTimeMs!) / 1000).floor().clamp(0, 86400 * 2);
        if (elapsed != _sessionElapsedSeconds) {
          setState(() => _sessionElapsedSeconds = elapsed);
        }
      } else {
        setState(() => _sessionElapsedSeconds++);
      }
    });
  }

  Future<void> _finishWorkout() async {
    // Finished from the dialog and the last set at once: only the first counts.
    if (_sessionStartTimeMs == null) return;
    // Missing only for a workout started before the phone made the ids.
    final sessionId = _activeSessionId ?? WorkoutOutbox.newId();
    final startedAt =
        DateTime.fromMillisecondsSinceEpoch(_sessionStartTimeMs!);
    final durationSeconds = _sessionElapsedSeconds > 0
        ? _sessionElapsedSeconds
        : (_sessionStartTimeMs != null
            ? ((DateTime.now().millisecondsSinceEpoch - _sessionStartTimeMs!) ~/
                    1000)
                .clamp(0, 86400 * 2)
            : 0);

    _sessionTimer?.cancel();
    _restTimer?.cancel();
    _sessionStartTimeMs = null;
    _activeSessionId = null;

    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    final todayDayName = DateFormat('EEEE').format(now);

    final exercises = _getEffectiveExercises();
    // Stored before the running workout is cleared, so it can't get lost.
    await _outbox.save(sessionId, {
      'name': _workoutName,
      'startedAt': startedAt.toUtc().toIso8601String(),
      'endedAt': (now.isBefore(startedAt) ? startedAt : now)
          .toUtc()
          .toIso8601String(),
      'notes': 'Great workout!',
      'exercises': [
        for (var i = 0; i < exercises.length; i++)
          {
            if (exercises[i].id != null) 'id': exercises[i].id,
            'name': exercises[i].name,
            'muscleGroup': exercises[i].muscleGroup,
            'sets': [
              for (final s in _activeExerciseSets[i] ?? const <_ActiveSetDraft>[])
                if (s.isCompleted)
                  {
                    'setNumber': s.setIndex,
                    'reps': s.reps,
                    'weightKg': s.weight,
                  },
            ],
          },
      ],
    });
    await _clearActiveWorkoutPersistedState();

    int totalSets = 0;
    int totalReps = 0;
    double totalVol = 0;
    final List<Map<String, dynamic>> loggedSummary = [];

    for (int eIdx = 0; eIdx < exercises.length; eIdx++) {
      final ex = exercises[eIdx];
      final sets = _activeExerciseSets[eIdx];
      final List<String> setDetails = [];

      if (sets != null && sets.isNotEmpty) {
        for (final s in sets) {
          if (s.isCompleted) {
            totalSets++;
            totalReps += s.reps;
            totalVol += (s.weight * s.reps);
            setDetails.add(
                '${s.weight % 1 == 0 ? s.weight.toInt() : s.weight} kg × ${s.reps}');
          }
        }
      }

      // Only record exercises where at least one set was actually logged!
      if (setDetails.isNotEmpty) {
        loggedSummary.add({
          'name': ex.name,
          'muscle': ex.muscleGroup,
          'sets': setDetails,
        });
      }
    }

    _activeExerciseSets.clear();

    final routineTitle = _currentSession?.todayDayName ??
        _activeRoutine?.name ??
        'Training Session';

    // If user finished workout based on time (e.g. 10+ min session) without checking sets,
    // ensure session is properly saved and attributed rather than discarded.
    if (loggedSummary.isEmpty) {
      final durationText = _formatDuration(durationSeconds);
      for (final ex in exercises) {
        loggedSummary.add({
          'name': ex.name,
          'muscle': ex.muscleGroup,
          'sets': ['Session completed ($durationText)'],
        });
      }
      if (loggedSummary.isEmpty) {
        loggedSummary.add({
          'name': routineTitle,
          'muscle': 'Full Body',
          'sets': ['Session completed ($durationText)'],
        });
      }
    }

    final estCal = totalVol > 0
        ? (totalVol * 0.14).clamp(30, 650).round()
        : ((durationSeconds / 60) * 6.5).clamp(25, 500).round();

    final summaryData = {
      'dateStr': todayStr,
      'dayName': todayDayName,
      'routineName': routineTitle,
      'totalSetsCompleted': totalSets,
      'totalRepsCompleted': totalReps,
      'totalVolumeKg': totalVol,
      'durationSeconds': durationSeconds,
      'durationFormatted': _formatDuration(durationSeconds),
      'estCalories': estCal,
      'exercises': loggedSummary,
      'completedAt': now.toIso8601String(),
    };

    await _persistWorkoutSummary(todayStr, summaryData);
    AnalyticsService.instance.workoutSessionCompleted(
      durationMinutes: durationSeconds ~/ 60,
      exercises: loggedSummary.length,
    );

    // Offline or slow: the summary shows anyway and the workout is sent later.
    final sent = (await _outbox
            .flush()
            .timeout(const Duration(seconds: 8), onTimeout: () => {}))
        [sessionId];

    final dayIdx = now.weekday - 1;
    if (dayIdx >= 0 && dayIdx < _completedDaysThisWeek.length) {
      _completedDaysThisWeek[dayIdx] = true;
    }
    for (int i = 0; i < _weekScheduleDetails.length; i++) {
      if (_weekScheduleDetails[i].dateStr == todayStr || i == dayIdx) {
        _weekScheduleDetails[i] = _weekScheduleDetails[i].copyWith(
          isCompleted: true,
          isMissed: false,
        );
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedStr = prefs.getString(_cachedRoutineKey);
      if (cachedStr != null) {
        final decoded = jsonDecode(cachedStr) as Map<String, dynamic>;
        decoded['completedDaysThisWeek'] = _completedDaysThisWeek;
        final routine = decoded['routine'] as Map<String, dynamic>?;
        if (routine != null) {
          routine['weekScheduleDetails'] =
              _weekScheduleDetails.map((w) => w.toJson()).toList();
        }
        await prefs.setString(_cachedRoutineKey, jsonEncode(decoded));
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _state = WorkoutHubState.ready;
        _restSecondsRemaining = 0;
      });
      final completionMsg = totalSets > 0
          ? 'Workout successfully completed! Logged $totalSets sets across ${loggedSummary.length} exercise${loggedSummary.length == 1 ? "" : "s"}.'
          : 'Workout session completed! Duration: ${_formatDuration(durationSeconds)} ($estCal kcal burned).';
      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
      context.read<WorkoutBloc>().add(FinishWorkoutSession(sent == null
          ? '$completionMsg\n\n${isArabic ? 'محفوظ على هاتفك وسيُرسل عند عودة الاتصال.' : "Saved on this phone. It will be sent when you're back online."}'
          : sent['summaryNote'] as String? ?? completionMsg));
    }
  }

  void _startRestTimer([int seconds = 90]) {
    _restTimer?.cancel();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _totalRestSeconds = seconds;
      _restSecondsRemaining = seconds;
      _restEndTimeMs = nowMs + (seconds * 1000);
    });
    _startRestTimerCountdownFromEpoch(_restEndTimeMs!);
    _persistActiveWorkoutState();
  }

  void _startRestTimerCountdownFromEpoch(int endEpochMs) {
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final remaining = ((endEpochMs - nowMs) / 1000).ceil();
      if (remaining <= 0) {
        t.cancel();
        setState(() {
          _restSecondsRemaining = 0;
          _restEndTimeMs = null;
        });
        _persistActiveWorkoutState();
        final sets = _activeExerciseSets[_activeExerciseIndex];
        int nextSetNum = 1;
        if (sets != null) {
          final nextIncomplete = sets.indexWhere((s) => !s.isCompleted);
          nextSetNum =
              nextIncomplete != -1 ? (nextIncomplete + 1) : sets.length;
        }
        NotificationService()
            .showInWorkoutRestNotification(nextSetNumber: nextSetNum);
      } else {
        setState(() {
          _restSecondsRemaining = remaining;
        });
      }
    });
  }

  void _adjustRestTimer(int delta) {
    setState(() {
      _restSecondsRemaining = (_restSecondsRemaining + delta).clamp(0, 999);
      if (_restSecondsRemaining > _totalRestSeconds) {
        _totalRestSeconds = _restSecondsRemaining;
      }
      if (_restSecondsRemaining > 0) {
        _restEndTimeMs = DateTime.now().millisecondsSinceEpoch +
            (_restSecondsRemaining * 1000);
      } else {
        _restEndTimeMs = null;
        _restTimer?.cancel();
      }
    });
    if (_restEndTimeMs != null) {
      _startRestTimerCountdownFromEpoch(_restEndTimeMs!);
    }
    _persistActiveWorkoutState();
  }

  void _skipRestTimer() {
    _restTimer?.cancel();
    setState(() {
      _restSecondsRemaining = 0;
      _restEndTimeMs = null;
    });
    _persistActiveWorkoutState();
  }

  void _toggleSetCompleted(int exIndex, int setIndex) {
    final setsList = _activeExerciseSets[exIndex];
    if (setsList == null || setIndex < 0 || setIndex >= setsList.length) return;
    final setDraft = setsList[setIndex];

    HapticFeedback.lightImpact();

    setState(() {
      setDraft.isCompleted = !setDraft.isCompleted;
    });

    _persistActiveWorkoutState();

    if (setDraft.isCompleted) {
      final exercises = _getEffectiveExercises();
      final ex = exercises.length > exIndex ? exercises[exIndex] : null;
      final weId = setDraft.workoutExerciseId ??
          ex?.workoutExerciseId ??
          ex?.id ??
          (ex != null ? ex.name : 'exercise_$exIndex');

      context.read<WorkoutBloc>().add(LogSetEvent(
            setIndex: setDraft.setIndex,
            weightKg: setDraft.weight,
            reps: setDraft.reps,
            workoutExerciseId: weId,
          ));

      _startRestTimer(90);
    }
  }

  UnitSystem get _units => context.read<UnitCubit>().state;

  /// Where a lift starts when there is no history: 50 kg or 110 lbs.
  double get _firstTimeWeight =>
      _units == UnitSystem.imperial ? UnitConverter.lbsToKg(110) : 50.0;

  void _updateSetWeight(int exIndex, int setIndex, int steps) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      sets[setIndex].weight =
          UnitConverter.stepWeight(sets[setIndex].weight, steps, _units);
    });
    _persistActiveWorkoutState();
  }

  void _updateSetReps(int exIndex, int setIndex, int delta) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      sets[setIndex].reps = (sets[setIndex].reps + delta).clamp(1, 999);
    });
    _persistActiveWorkoutState();
  }

  void _addSet(int exIndex) {
    final setsList = _activeExerciseSets[exIndex];
    if (setsList == null) return;
    final lastSet = setsList.isNotEmpty ? setsList.last : null;
    final exercises = _getEffectiveExercises();
    final ex = exIndex < exercises.length ? exercises[exIndex] : null;
    final isBw = ex != null && _isBodyweightExercise(ex.name);
    final newIndex = setsList.length + 1;
    setState(() {
      setsList.add(_ActiveSetDraft(
        setIndex: newIndex,
        label: 'Set $newIndex',
        weight: lastSet?.weight ?? (isBw ? 0.0 : _firstTimeWeight),
        reps: lastSet?.reps ?? 10,
        workoutExerciseId: lastSet?.workoutExerciseId,
      ));
    });
    _persistActiveWorkoutState();
  }

  void _removeSet(int exIndex) {
    final setsList = _activeExerciseSets[exIndex];
    if (setsList == null || setsList.length <= 1) return;
    setState(() {
      setsList.removeLast();
    });
    _persistActiveWorkoutState();
  }

  void _saveAndNextExercise(int totalExercises) {
    // Mark any uncompleted sets for current exercise as completed & log them
    final currentSets = _activeExerciseSets[_activeExerciseIndex];
    final exercises = _getEffectiveExercises();
    final ex = exercises.length > _activeExerciseIndex
        ? exercises[_activeExerciseIndex]
        : null;

    if (currentSets != null) {
      for (final s in currentSets) {
        if (!s.isCompleted) {
          s.isCompleted = true;
          final weId = s.workoutExerciseId ??
              ex?.workoutExerciseId ??
              ex?.id ??
              (ex != null ? ex.name : 'exercise_$_activeExerciseIndex');
          context.read<WorkoutBloc>().add(LogSetEvent(
                setIndex: s.setIndex,
                weightKg: s.weight,
                reps: s.reps,
                workoutExerciseId: weId,
              ));
        }
      }
    }

    HapticFeedback.mediumImpact();

    if (_activeExerciseIndex < totalExercises - 1) {
      setState(() {
        _activeExerciseIndex++;
      });
      _persistActiveWorkoutState();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${ex?.name ?? "Exercise"} saved! Next: ${exercises[_activeExerciseIndex].name}',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: context.auraTheme.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } else {
      _finishWorkout();
    }
  }

  void _showEditWeightDialog(int exIndex, int setIndex) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    final units = _units;
    final shown = UnitConverter.editableWeight(sets[setIndex].weight, units);
    final currentVal = double.parse(shown);
    final controller = TextEditingController(text: shown);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: context.auraTheme.card,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              'Set ${setIndex + 1} — Weight',
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: context.auraTheme.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: context.auraTheme.surface,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(Icons.remove_rounded,
                          color: context.auraTheme.primary),
                      onPressed: () {
                        final val =
                            parseDecimal(controller.text) ?? currentVal;
                        setDialogState(() {
                          controller.text = UnitConverter.editableWeight(
                              UnitConverter.stepWeight(
                                  UnitConverter.toKg(val, units), -1, units),
                              units);
                        });
                      },
                    ),
                    const SizedBox(width: 6),
                    // Flexible + max width: fits "182.5 kg" / "27 reps" on small
                    // phones (dialog content can be < 200dp wide) without clipping.
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: TextField(
                          controller: controller,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          autofocus: true,
                          style: GoogleFonts.inter(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: context.auraTheme.textPrimary),
                          decoration: InputDecoration(
                            suffixText: UnitConverter.weightUnit(units),
                            suffixStyle: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.auraTheme.textSecondary),
                            isDense: true,
                            filled: true,
                            fillColor: context.auraTheme.surface,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 10),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: context.auraTheme.surface,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(Icons.add_rounded,
                          color: context.auraTheme.primary),
                      onPressed: () {
                        final val =
                            parseDecimal(controller.text) ?? currentVal;
                        setDialogState(() {
                          controller.text = UnitConverter.editableWeight(
                              UnitConverter.stepWeight(
                                  UnitConverter.toKg(val, units), 1, units),
                              units);
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel',
                    style: GoogleFonts.inter(
                        color: context.auraTheme.textSecondary,
                        fontWeight: FontWeight.w600)),
              ),
              PressScale(
                  scale: 0.97,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.auraTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      final parsed = parseDecimal(controller.text);
                      if (parsed != null &&
                          parsed >= 0 &&
                          controller.text != shown) {
                        setState(() {
                          sets[setIndex].weight =
                              UnitConverter.toKg(parsed, units);
                        });
                        _persistActiveWorkoutState();
                      }
                      Navigator.pop(ctx);
                    },
                    child: Text('Done',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
                  )),
            ],
          );
        },
      ),
    );
  }

  void _showEditRepsDialog(int exIndex, int setIndex) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    int currentVal = sets[setIndex].reps;
    final controller = TextEditingController(text: currentVal.toString());

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: context.auraTheme.card,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              'Set ${setIndex + 1} — Reps',
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: context.auraTheme.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: context.auraTheme.surface,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(Icons.remove_rounded,
                          color: context.auraTheme.primary),
                      onPressed: () {
                        final val = int.tryParse(controller.text) ?? currentVal;
                        final newVal = (val - 1).clamp(1, 999);
                        setDialogState(() {
                          controller.text = newVal.toString();
                        });
                      },
                    ),
                    const SizedBox(width: 6),
                    // Flexible + max width: fits "182.5 kg" / "27 reps" on small
                    // phones (dialog content can be < 200dp wide) without clipping.
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: TextField(
                          controller: controller,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          autofocus: true,
                          style: GoogleFonts.inter(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: context.auraTheme.textPrimary),
                          decoration: InputDecoration(
                            suffixText: 'reps',
                            suffixStyle: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.auraTheme.textSecondary),
                            isDense: true,
                            filled: true,
                            fillColor: context.auraTheme.surface,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 10),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: context.auraTheme.surface,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(Icons.add_rounded,
                          color: context.auraTheme.primary),
                      onPressed: () {
                        final val = int.tryParse(controller.text) ?? currentVal;
                        final newVal = (val + 1).clamp(1, 999);
                        setDialogState(() {
                          controller.text = newVal.toString();
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel',
                    style: GoogleFonts.inter(
                        color: context.auraTheme.textSecondary,
                        fontWeight: FontWeight.w600)),
              ),
              PressScale(
                  scale: 0.97,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.auraTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      final parsed = int.tryParse(controller.text);
                      if (parsed != null && parsed >= 0) {
                        setState(() {
                          sets[setIndex].reps = parsed;
                        });
                        _persistActiveWorkoutState();
                      }
                      Navigator.pop(ctx);
                    },
                    child: Text('Done',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
                  )),
            ],
          );
        },
      ),
    );
  }

  void _exitWorkoutConfirmation() {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final exercises = _getEffectiveExercises();
    int loggedSetsCount = 0;
    int loggedExercisesCount = 0;

    for (int eIdx = 0; eIdx < exercises.length; eIdx++) {
      final sets = _activeExerciseSets[eIdx];
      if (sets != null && sets.any((s) => s.isCompleted)) {
        loggedExercisesCount++;
        loggedSetsCount += sets.where((s) => s.isCompleted).length;
      }
    }

    final hasLoggedSets = loggedSetsCount > 0;
    final durationSeconds = _sessionElapsedSeconds > 0
        ? _sessionElapsedSeconds
        : (_sessionStartTimeMs != null
            ? ((DateTime.now().millisecondsSinceEpoch - _sessionStartTimeMs!) ~/
                    1000)
                .clamp(0, 86400 * 2)
            : 0);
    final durationText = _formatDuration(durationSeconds);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.auraTheme.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isArabic ? 'جلسة التمرين 🏋️' : 'Workout Session 🏋️',
          style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              color: context.auraTheme.textPrimary),
        ),
        content: Text(
          hasLoggedSets
              ? (isArabic
                  ? 'لقد أكملت $loggedSetsCount مجموعة في $loggedExercisesCount تمارين خلال $durationText. هل تريد حفظ الجلسة الآن، إبقاءها تعمل في الخلفية، أو إلغاءها؟'
                  : 'You completed $loggedSetsCount set(s) across $loggedExercisesCount exercise(s) in $durationText. Would you like to save & finish, keep it running in the background, or discard?')
              : (isArabic
                  ? 'مدة التمرين الحالية: $durationText. هل تريد حفظ الجلسة وإنهاءها، إبقاءها تعمل في الخلفية، أو إلغاءها؟'
                  : 'Current workout duration: $durationText. Would you like to save & finish this workout, keep it in the background, or discard?'),
          style: GoogleFonts.inter(
              fontSize: 14,
              color: context.auraTheme.textSecondary,
              height: 1.4),
        ),
        actions: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _exitWorkoutWithoutFinishing();
                },
                child: Text(
                  isArabic ? 'إلغاء الجلسة' : 'Discard',
                  style: GoogleFonts.inter(
                      color: const Color(0xFFEF4444),
                      fontWeight: FontWeight.w600,
                      fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _state = WorkoutHubState.ready;
                  });
                },
                child: Text(
                  isArabic ? 'إبقاء في الخلفية' : 'Keep Active',
                  style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  isArabic ? 'متابعة' : 'Keep Going',
                  style: GoogleFonts.inter(
                      color: context.auraTheme.textSecondary,
                      fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              PressScale(
                  scale: 0.97,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: context.auraTheme.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _finishWorkout();
                    },
                    child: Text(
                      isArabic ? 'حفظ وإنهاء' : 'Save & Finish',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                    ),
                  )),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveWorkoutSessionHeader(
      bool isArabic, List<SessionExercise> exercises) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: context.auraTheme.border, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C000000),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          // LIVE status pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: context.auraTheme.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF22C55E),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  isArabic ? 'مباشر' : 'LIVE',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: context.auraTheme.primary,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          // Digital stopwatch + exercise progress subtitle
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatDuration(_sessionElapsedSeconds),
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: context.auraTheme.textPrimary,
                  letterSpacing: 0.5,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              InkWell(
                onTap: () => _showWorkoutOverviewSheet(isArabic, exercises),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isArabic
                            ? 'تمرين ${exercises.isNotEmpty ? (_activeExerciseIndex + 1).clamp(1, exercises.length) : 0} من ${exercises.length}'
                            : 'Exercise ${exercises.isNotEmpty ? (_activeExerciseIndex + 1).clamp(1, exercises.length) : 0} of ${exercises.length}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: context.auraTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.format_list_bulleted_rounded,
                          size: 12, color: context.auraTheme.textSecondary),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          // Close / Exit button
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _exitWorkoutConfirmation,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: context.auraTheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.auraTheme.border, width: 1),
                ),
                child: Icon(Icons.close_rounded,
                    color: context.auraTheme.textSecondary, size: 18),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExerciseSwitcherPills(
      List<SessionExercise> exercises, bool isArabic) {
    if (exercises.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: List.generate(exercises.length, (idx) {
          final ex = exercises[idx];
          final isSelected = idx == _activeExerciseIndex;
          final isCompleted = (_activeExerciseSets[idx]?.isNotEmpty == true) &&
              (_activeExerciseSets[idx]!.every((s) => s.isCompleted));

          return Padding(
            padding:
                EdgeInsets.only(right: idx == exercises.length - 1 ? 0 : 8),
            child: InkWell(
              onTap: () {
                setState(() => _activeExerciseIndex = idx);
                _persistActiveWorkoutState();
              },
              borderRadius: BorderRadius.circular(20),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected
                      ? context.auraTheme.primary
                      : (isCompleted
                          ? context.auraTheme.surface
                          : context.auraTheme.card),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected
                        ? context.auraTheme.primary
                        : (isCompleted
                            ? context.auraTheme.primary.withOpacity(0.3)
                            : context.auraTheme.border),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isCompleted) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : context.auraTheme.primary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      '${idx + 1}. ${ex.name}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : (isCompleted
                                ? context.auraTheme.primary
                                : context.auraTheme.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildRestTimerBanner(bool isArabic) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.auraTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: context.auraTheme.primary.withOpacity(0.25), width: 1.2),
      ),
      child: Row(
        children: [
          Icon(Icons.hourglass_bottom_rounded,
              color: context.auraTheme.primary, size: 18),
          const SizedBox(width: 8),
          Text(
            isArabic ? 'الراحة: ' : 'Rest: ',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.auraTheme.primary,
            ),
          ),
          Text(
            _formatDuration(_restSecondsRemaining),
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: context.auraTheme.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: context.auraTheme.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: context.auraTheme.border, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('💧', style: TextStyle(fontSize: 10)),
                const SizedBox(width: 3),
                Text(
                  'Sip water',
                  style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: context.auraTheme.primary),
                ),
              ],
            ),
          ),
          const Spacer(),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: context.auraTheme.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: context.auraTheme.border),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
            ),
            onPressed: () => _adjustRestTimer(30),
            child: Text(
              '+30s',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: context.auraTheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: context.auraTheme.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
            ),
            onPressed: _skipRestTimer,
            child: Text(
              isArabic ? 'تخطي' : 'Skip',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveExerciseTrackerCard(
      bool isArabic, List<SessionExercise> exercises) {
    if (exercises.isEmpty) {
      exercises = _getEffectiveExercises();
    }
    if (exercises.isEmpty) {
      return const SizedBox.shrink();
    }
    if (_activeExerciseIndex >= exercises.length) {
      _activeExerciseIndex = exercises.length - 1;
    }
    if (_activeExerciseIndex < 0) {
      _activeExerciseIndex = 0;
    }
    final ex = exercises[_activeExerciseIndex];
    if (!_activeExerciseSets.containsKey(_activeExerciseIndex) ||
        _activeExerciseSets[_activeExerciseIndex] == null ||
        _activeExerciseSets[_activeExerciseIndex]!.isEmpty) {
      final setsCount = ex.targetSets > 0 ? ex.targetSets : 3;
      final isBw = _isBodyweightExercise(ex.name);
      final defaultWeight =
          (ex.lastWeekWeight != null && ex.lastWeekWeight! >= 0)
              ? ex.lastWeekWeight!
              : (isBw ? 0.0 : _firstTimeWeight);
      final defaultReps = (ex.lastWeekReps != null && ex.lastWeekReps! > 0)
          ? ex.lastWeekReps!
          : 10;
      _activeExerciseSets[_activeExerciseIndex] =
          List.generate(setsCount, (sIdx) {
        return _ActiveSetDraft(
          setIndex: sIdx + 1,
          label: sIdx == setsCount - 1 ? 'Top Set' : 'Working Set',
          weight: defaultWeight,
          reps: defaultReps,
          workoutExerciseId: ex.workoutExerciseId ?? ex.id,
        );
      });
    }
    final setsList = _activeExerciseSets[_activeExerciseIndex] ?? [];
    final prText = (ex.lastWeekWeight != null && ex.lastWeekWeight! > 0)
        ? 'Last: ${UnitConverter.shortWeight(ex.lastWeekWeight!, _units)} × ${ex.lastWeekReps ?? 10}'
        : null;

    final isLastExercise = _activeExerciseIndex == exercises.length - 1;

    return Container(
      decoration: BoxDecoration(
        color: context.auraTheme.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.auraTheme.border, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Muscle Tag + Guide info
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: context.auraTheme.surface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ex.muscleGroup.isNotEmpty
                      ? ex.muscleGroup.toUpperCase()
                      : (isArabic ? 'تمرين' : 'CHEST'),
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: context.auraTheme.primary,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.info_outline_rounded,
                    color: context.auraTheme.textSecondary, size: 19),
                onPressed: () => _onExerciseTileTap(
                    ex.name, '${ex.targetSets} Sets', isArabic),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Exercise Row with Media Thumbnail
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: () => _onExerciseTileTap(
                    ex.name, '${ex.targetSets} Sets', isArabic),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.auraTheme.border),
                    ),
                    child: (ExerciseMediaService.getThumbnailUrl(ex.name)
                                ?.isNotEmpty ==
                            true)
                        ? CachedNetworkImage(
                            imageUrl:
                                ExerciseMediaService.getThumbnailUrl(ex.name)!,
                            fit: BoxFit.cover,
                            placeholder: (context, url) => Center(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: context.auraTheme.primary),
                              ),
                            ),
                            errorWidget: (context, url, error) => const Center(
                              child: Icon(Icons.fitness_center_rounded,
                                  color: Color(0xFFD47147), size: 24),
                            ),
                          )
                        : const Center(
                            child: Icon(Icons.fitness_center_rounded,
                                color: Color(0xFFD47147), size: 24),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ex.name,
                      style: GoogleFonts.inter(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: context.auraTheme.textPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      prText ??
                          (ex.targetSets > 0
                              ? '${ex.targetSets} Working Sets'
                              : '3 Sets'),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: context.auraTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          Divider(height: 1, color: context.auraTheme.border),
          const SizedBox(height: 10),

          // Clean Table Headers
          Row(
            children: [
              SizedBox(
                width: 26,
                child: Center(
                  child: Text(
                    'SET',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 36,
                child: Center(
                  child: Text(
                    'PREV',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 12,
                child: Center(
                  child: Text(
                    'WEIGHT',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 10,
                child: Center(
                  child: Text(
                    'REPS',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 38,
                child: Center(
                  child: Text(
                    'DONE',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Clean, Elegant Set Rows (Zero Clutter, High Affordance)
          ...List.generate(setsList.length, (sIdx) {
            final setDraft = setsList[sIdx];
            final isDone = setDraft.isCompleted;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: isDone ? context.auraTheme.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: isDone
                    ? Border.all(
                        color: context.auraTheme.primary.withValues(alpha: 0.2),
                        width: 1.0,
                      )
                    : null,
              ),
              child: Row(
                children: [
                  // Set number badge
                  SizedBox(
                    width: 26,
                    child: Center(
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: isDone
                              ? context.auraTheme.primary
                              : context.auraTheme.surface,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '${setDraft.setIndex}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDone
                                  ? Colors.white
                                  : context.auraTheme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),

                  // Prev
                  SizedBox(
                    width: 36,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        ex.lastWeekWeight != null && ex.lastWeekWeight! > 0
                            ? UnitConverter.editableWeight(ex.lastWeekWeight!, _units)
                            : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: context.auraTheme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Weight Stepper Capsule: [- 50 kg +]
                  Expanded(
                    flex: 12,
                    child: Center(
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDone
                              ? context.auraTheme.card
                              : context.auraTheme.surface,
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: isDone
                                ? context.auraTheme.primary
                                    .withValues(alpha: 0.25)
                                : context.auraTheme.surface,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Minus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetWeight(
                                    _activeExerciseIndex, sIdx, -1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: context.auraTheme.card,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x0C000000),
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(Icons.remove_rounded,
                                      size: 14,
                                      color: context.auraTheme.primary),
                                ),
                              ),
                            ),
                            // Editable number
                            Expanded(
                              child: InkWell(
                                onTap: () => _showEditWeightDialog(
                                    _activeExerciseIndex, sIdx),
                                child: Center(
                                  // scaleDown: never clip "182.5 kg" on narrow screens
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.baseline,
                                      textBaseline: TextBaseline.alphabetic,
                                      children: [
                                        Text(
                                          UnitConverter.editableWeight(
                                              setDraft.weight, _units),
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color:
                                                context.auraTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          UnitConverter.weightUnit(_units),
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color:
                                                context.auraTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Plus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetWeight(
                                    _activeExerciseIndex, sIdx, 1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: context.auraTheme.card,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x0C000000),
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(Icons.add_rounded,
                                      size: 14,
                                      color: context.auraTheme.primary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Reps Stepper Capsule: [- 10 +]
                  Expanded(
                    flex: 10,
                    child: Center(
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDone
                              ? context.auraTheme.card
                              : context.auraTheme.surface,
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: isDone
                                ? context.auraTheme.primary
                                    .withValues(alpha: 0.25)
                                : context.auraTheme.surface,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Minus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetReps(
                                    _activeExerciseIndex, sIdx, -1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: context.auraTheme.card,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x0C000000),
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(Icons.remove_rounded,
                                      size: 14,
                                      color: context.auraTheme.primary),
                                ),
                              ),
                            ),
                            // Editable number
                            Expanded(
                              child: InkWell(
                                onTap: () => _showEditRepsDialog(
                                    _activeExerciseIndex, sIdx),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${setDraft.reps}',
                                      style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: context.auraTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Plus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetReps(
                                    _activeExerciseIndex, sIdx, 1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: context.auraTheme.card,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x0C000000),
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(Icons.add_rounded,
                                      size: 14,
                                      color: context.auraTheme.primary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Tactile Done Action Button (Clean 36x36 Circle Stamp)
                  SizedBox(
                    width: 38,
                    child: Center(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () =>
                              _toggleSetCompleted(_activeExerciseIndex, sIdx),
                          borderRadius: BorderRadius.circular(18),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDone
                                  ? context.auraTheme.primary
                                  : context.auraTheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: context.auraTheme.primary,
                                width: 1.8,
                              ),
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              size: isDone ? 20 : 18,
                              color: isDone
                                  ? Colors.white
                                  : context.auraTheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 10),

          // Add / Remove Set Row (Pill Buttons)
          Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                InkWell(
                  onTap: () => _addSet(_activeExerciseIndex),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded,
                            size: 15, color: context.auraTheme.primary),
                        const SizedBox(width: 4),
                        Text(
                          isArabic ? 'إضافة مجموعة' : 'Add Set',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.auraTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (setsList.length > 1) ...[
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: () => _removeSet(_activeExerciseIndex),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.remove_rounded,
                              size: 14, color: context.auraTheme.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            isArabic ? 'حذف مجموعة' : 'Remove Set',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.auraTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Primary "Save Exercise & Continue" Button
          SizedBox(
            width: double.infinity,
            height: 52,
            child: PressScale(
                scale: 0.97,
                child: ElevatedButton(
                  onPressed: () => _saveAndNextExercise(exercises.length),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.auraTheme.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(
                    isLastExercise
                        ? (isArabic ? 'إنهاء التمرين' : 'Finish Workout')
                        : (isArabic ? 'التمرين التالي' : 'Next Exercise'),
                    style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
                )),
          ),
          if (!isLastExercise) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: _exitWorkoutConfirmation,
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: Text(
                  isArabic ? 'إنهاء التمرين مبكرًا' : 'End Workout Early',
                  style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: context.auraTheme.textSecondary),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showWorkoutOverviewSheet(
      bool isArabic, List<SessionExercise> exercises) {
    if (exercises.isEmpty) {
      exercises = _getEffectiveExercises();
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: context.auraTheme.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: context.auraTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isArabic ? 'جدول التمارين' : 'Exercise Timeline',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: context.auraTheme.textPrimary,
                  ),
                ),
                Text(
                  '${exercises.length} ${isArabic ? "تمارين" : "exercises"}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.auraTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(exercises.length, (idx) {
              final ex = exercises[idx];
              final isCurrent = idx == _activeExerciseIndex;
              final isCompleted =
                  (_activeExerciseSets[idx]?.isNotEmpty == true) &&
                      (_activeExerciseSets[idx]!.every((s) => s.isCompleted));
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? context.auraTheme.surface
                      : context.auraTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCurrent
                        ? context.auraTheme.primary
                        : context.auraTheme.border,
                    width: isCurrent ? 1.5 : 1.0,
                  ),
                ),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  leading: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? context.auraTheme.primary
                          : (isCurrent
                              ? context.auraTheme.primary
                              : context.auraTheme.surface),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: isCompleted
                          ? const Icon(Icons.check_rounded,
                              color: Colors.white, size: 16)
                          : Text(
                              '${idx + 1}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isCurrent
                                    ? Colors.white
                                    : context.auraTheme.textSecondary,
                              ),
                            ),
                    ),
                  ),
                  title: Text(
                    ex.name,
                    style: GoogleFonts.inter(
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                      color: isCurrent
                          ? context.auraTheme.primary
                          : context.auraTheme.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${ex.targetSets} sets · ${ex.muscleGroup}',
                    style: GoogleFonts.inter(
                        fontSize: 12, color: context.auraTheme.textSecondary),
                  ),
                  trailing: isCurrent
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: context.auraTheme.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'ACTIVE',
                            style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: Colors.white),
                          ),
                        )
                      : (isCompleted
                          ? Icon(Icons.check_circle_rounded,
                              color: context.auraTheme.primary, size: 20)
                          : Icon(Icons.chevron_right_rounded,
                              color: context.auraTheme.border, size: 18)),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _activeExerciseIndex = idx);
                    _persistActiveWorkoutState();
                  },
                ),
              );
            }),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: PressScale(
                  scale: 0.97,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _exitWorkoutConfirmation();
                    },
                    icon: Icon(Icons.flag_rounded,
                        size: 18, color: context.auraTheme.primary),
                    label: Text(
                      isArabic
                          ? 'إنهاء التمرين وحفظ التقدم'
                          : 'Finish Workout & Save Progress',
                      style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: context.auraTheme.primary),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                          color: context.auraTheme.primary, width: 1.2),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  )),
            ),
          ],
        ),
      ),
    );
  }

  void _showPostWorkoutSummarySheet(String summaryNote) {
    // Light palette matching the workout hub
    const Color sheetBg = AppColors.card;
    final Color sheetSurface = context.auraTheme.surface;
    final Color sheetBorder = context.auraTheme.border;
    final Color sheetPrimary = context.auraTheme.primary;
    final Color sheetTextPri = context.auraTheme.textPrimary;
    final Color sheetTextMut = context.auraTheme.textSecondary;
    const Color sheetAmber = Color(0xFFF59E0B);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 24,
                  offset: Offset(0, -4)),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: sheetBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),

              // Title row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: sheetAmber.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.emoji_events_rounded,
                            color: sheetAmber, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Workout Complete! 🎉',
                        style: GoogleFonts.inter(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: sheetTextPri,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded,
                        color: sheetTextMut, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Coach summary card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: sheetPrimary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: sheetPrimary.withValues(alpha: 0.20), width: 1.2),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: sheetPrimary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.psychology_rounded,
                          color: sheetPrimary, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'COACH SUMMARY',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: sheetPrimary,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            summaryNote,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              height: 1.45,
                              color: sheetTextPri,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Done button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: PressScale(
                    scale: 0.97,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: sheetPrimary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        'Done',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                          color: Colors.white,
                        ),
                      ),
                    )),
              ),
            ],
          ),
        );
      },
    );
  }

  // ══════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    context.watch<UnitCubit>(); // weights are drawn in the chosen unit
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return MultiBlocListener(
      listeners: [
        BlocListener<WorkoutBloc, WorkoutState>(
          listener: (context, workoutState) {
            // An answer about a workout that is already finished or discarded.
            final isCurrent = _activeSessionId != null;
            if (workoutState is WorkoutSessionActive) {
              if (workoutState.sessionId != _activeSessionId) return;
              for (int i = 0; i < workoutState.currentLogs.length; i++) {
                final log = workoutState.currentLogs[i];
                if (_activeExerciseSets.containsKey(i) && log.sets.isNotEmpty) {
                  final dbId = log.sets.first.id;
                  if (dbId != null && dbId.isNotEmpty) {
                    for (var draft in _activeExerciseSets[i]!) {
                      draft.workoutExerciseId = dbId;
                    }
                  }
                }
              }
              _persistActiveWorkoutState();
            } else if (workoutState is WorkoutError && isCurrent) {
              // Not a problem: the whole workout is sent when it is finished.
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isArabic
                      ? 'لا يوجد اتصال. تمرينك محفوظ على هذا الهاتف وسيُرسل لاحقًا.'
                      : "Can't reach the server. Your workout is kept on this phone and sent later."),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            } else if (workoutState is WorkoutSessionFinished) {
              _loadRoutine(silent: true);
              _showPostWorkoutSummarySheet(workoutState.message);
            }
          },
        ),
      ],
      child: PopScope(
        canPop: _state != WorkoutHubState.activeWorkout,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_state == WorkoutHubState.activeWorkout) {
            _exitWorkoutConfirmation();
          }
        },
        child: Scaffold(
          backgroundColor: context.auraTheme.background,
          body: SafeArea(
            bottom: false,
            child: _buildCurrentView(isArabic),
          ),
        ),
      ),
    );
  }

  Future<void> _discardOnServer() async {
    final sessionId = _activeSessionId;
    if (sessionId == null) return;
    await _outbox.discard(sessionId);
    unawaited(_outbox.flush());
  }

  void _exitWorkoutWithoutFinishing() async {
    _sessionTimer?.cancel();
    _restTimer?.cancel();
    await _discardOnServer();
    await _clearActiveWorkoutPersistedState();
    _sessionStartTimeMs = null;
    _activeSessionId = null;
    _activeExerciseSets.clear();
    try {
      context.read<WorkoutBloc>().add(const ResetWorkoutEvent());
    } catch (_) {}
    setState(() {
      _state = WorkoutHubState.ready;
      _restSecondsRemaining = 0;
    });
  }

  Widget _buildCurrentView(bool isArabic) {
    switch (_state) {
      case WorkoutHubState.loading:
        return _buildLoadingView(isArabic);
      case WorkoutHubState.activeWorkout:
      case WorkoutHubState.unconfigured:
      case WorkoutHubState.ready:
        return _buildHubView(isArabic);
    }
  }

  // ══════════════════════════════════════════════════════════════
  // LOADING VIEW
  // ══════════════════════════════════════════════════════════════

  Widget _buildLoadingView(bool isArabic) {
    return Container(
      color: context.auraTheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: _WorkoutHeader(
              showAction: false,
              onActionTap: () {},
              streakDays: _streakDays,
            ),
          ),
          Expanded(
            child: Center(
              child: CircularProgressIndicator(
                color: context.auraTheme.primary,
                strokeWidth: 2.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _onExerciseTileTap(String title, String setsReps, bool isArabic) {
    _showAIExerciseGuideModal(context, title, setsReps, isArabic);
  }

  void _showRoutineDetailsModal(bool isArabic) {
    final weekDays = isArabic
        ? const ['إث', 'ثل', 'أر', 'خم', 'جم', 'سب', 'أح']
        : const ['M', 'Tu', 'W', 'Th', 'F', 'Sa', 'Su'];
    // Map breakdown items to theme-aligned colors
    final splitColors = {
      'Push': context.auraTheme.primary, // primary green
      'Pull': const Color(0xFFD47147), // medium green
      'Legs': context.auraTheme.textSecondary, // light green
      'Rest': context.auraTheme.border, // muted sage
      'Upper': context.auraTheme.primary,
      'Lower': context.auraTheme.textSecondary,
      'Full': const Color(0xFFD47147),
      'Cardio': const Color(0xFFCF6132),
    };

    Color _colorForLabel(String label) {
      for (final entry in splitColors.entries) {
        if (label.toLowerCase().contains(entry.key.toLowerCase())) {
          return entry.value;
        }
      }
      return context.auraTheme.border;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        decoration: BoxDecoration(
          color: context.auraTheme.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.auraTheme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            // Title
            Text(
              _activeRoutine?.name ?? 'Upper / Lower Split',
              style: GoogleFonts.inter(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Today: ${_currentSession?.todayDayName ?? "Training Day"}',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.auraTheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Weekly split grid
            Text(
              'WEEKLY SPLIT',
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textSecondary,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            if (_activeRoutine != null && _activeRoutine!.breakdown.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(
                  _activeRoutine!.breakdown.length.clamp(0, 7),
                  (i) {
                    final label = _activeRoutine!.breakdown[i];
                    final shortLabel =
                        label.length > 4 ? label.substring(0, 4) : label;
                    final isToday =
                        label == (_currentSession?.todayDayName ?? '');
                    final color = _colorForLabel(label);
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          children: [
                            Text(
                              weekDays[i],
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: context.auraTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color:
                                    isToday ? color : color.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(10),
                                border: isToday
                                    ? Border.all(color: color, width: 2)
                                    : null,
                              ),
                              child: Center(
                                child: Text(
                                  shortLabel,
                                  style: GoogleFonts.inter(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: isToday ? Colors.white : color,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 24),

            // Breakdown list
            Text(
              'SPLIT BREAKDOWN',
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: context.auraTheme.textSecondary,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            if (_activeRoutine != null)
              ..._activeRoutine!.breakdown.asMap().entries.map((entry) {
                final i = entry.key;
                final item = entry.value;
                final color = _colorForLabel(item);
                final isToday = item == (_currentSession?.todayDayName ?? '');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isToday
                          ? color.withOpacity(0.08)
                          : context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: isToday
                          ? Border.all(
                              color: color.withOpacity(0.4), width: 1.5)
                          : null,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 20,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${weekDays[i.clamp(0, 6)]}  ·  $item',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight:
                                isToday ? FontWeight.w700 : FontWeight.w500,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                        if (isToday) ...[
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: color.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'TODAY',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: color,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
            const SizedBox(height: 20),
            // Change Plan Action Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: PressScale(
                  scale: 0.97,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _showChangePlanSheet(isArabic);
                    },
                    icon: Icon(Icons.tune_rounded,
                        size: 18, color: context.auraTheme.primary),
                    label: Text(
                      isArabic
                          ? 'تغيير أو تخصيص خطة التمرين'
                          : 'Change or Customize Workout Plan',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.auraTheme.primary,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                          color: context.auraTheme.primary, width: 1.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      backgroundColor: context.auraTheme.surface,
                    ),
                  )),
            ),
          ],
        ),
      ),
    );
  }

  void _showChangePlanSheet(bool isArabic) {
    int selectedDays = _activeDays;
    bool isSwitching = false;
    String? switchingSplitType;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final routines = RoutineCatalogue.forDays(selectedDays);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              decoration: BoxDecoration(
                color: context.auraTheme.card,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.auraTheme.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),

                  // Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: context.auraTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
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
                              isArabic
                                  ? 'تغيير خطة التمرين'
                                  : 'Change Workout Plan',
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: context.auraTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isArabic
                                  ? 'اختر جدولاً جاهزاً للتبديل فوراً أو أعد بناء الخطة'
                                  : 'Switch instantly to a proven split or rebuild it',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: context.auraTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: Icon(Icons.close_rounded,
                            size: 20, color: context.auraTheme.textSecondary),
                        splashRadius: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Days per week selector tabs
                  Text(
                    isArabic
                        ? 'أيام التمرين في الأسبوع'
                        : 'TRAINING DAYS PER WEEK',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: context.auraTheme.textSecondary,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [3, 4, 5, 6].map((days) {
                      final isSelected = selectedDays == days;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            onTap: () {
                              setSheetState(() {
                                selectedDays = days;
                              });
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? context.auraTheme.primary
                                    : context.auraTheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? context.auraTheme.primary
                                      : context.auraTheme.border,
                                  width: 1.2,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  isArabic ? '$days أيام' : '$days Days',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? Colors.white
                                        : context.auraTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),

                  // Available routines list
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isArabic ? 'الجداول المتاحة' : 'AVAILABLE SPLITS',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: context.auraTheme.textSecondary,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...routines.map((routine) {
                            final isCurrent = _activeRoutine?.splitType ==
                                    routine.splitType &&
                                _activeDays == selectedDays;
                            final isThisSwitching = isSwitching &&
                                switchingSplitType == routine.splitType;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? context.auraTheme.surface
                                    : context.auraTheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isCurrent
                                      ? context.auraTheme.primary
                                      : context.auraTheme.border,
                                  width: isCurrent ? 1.8 : 1.0,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          routine.name,
                                          style: GoogleFonts.inter(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color:
                                                context.auraTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (isCurrent)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: context.auraTheme.primary,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                  Icons.check_circle_rounded,
                                                  size: 12,
                                                  color: Colors.white),
                                              const SizedBox(width: 4),
                                              Text(
                                                isArabic
                                                    ? 'الخطة الحالية'
                                                    : 'CURRENT',
                                                style: GoogleFonts.inter(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                  letterSpacing: 0.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    routine.tagline,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: context.auraTheme.textSecondary,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  // Breakdown preview chips
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children:
                                        routine.breakdown.take(7).map((day) {
                                      final isRest =
                                          day.toLowerCase().contains('rest');
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isRest
                                              ? AppColors.surface
                                              : AppColors.borderMid,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          day,
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: isRest
                                                ? context
                                                    .auraTheme.textSecondary
                                                : context.auraTheme.primary,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  if (!isCurrent) ...[
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 38,
                                      child: PressScale(
                                          scale: 0.97,
                                          child: ElevatedButton(
                                            onPressed: isSwitching
                                                ? null
                                                : () async {
                                                    setSheetState(() {
                                                      isSwitching = true;
                                                      switchingSplitType =
                                                          routine.splitType;
                                                    });
                                                    await _quickSwitchRoutine(
                                                      selectedDays,
                                                      routine,
                                                      isArabic,
                                                      sheetContext,
                                                    );
                                                  },
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  context.auraTheme.primary,
                                              elevation: 0,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                            ),
                                            child: isThisSwitching
                                                ? const SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : Text(
                                                    isArabic
                                                        ? 'تطبيق هذه الخطة فوراً'
                                                        : 'Switch to this Plan',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                          )),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }),

                          const SizedBox(height: 12),
                          // Option to re-open Wizard
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.auraTheme.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: context.auraTheme.border, width: 1.2),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: context.auraTheme.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isArabic
                                            ? 'المعالج الذكي الشامل'
                                            : 'Custom Wizard Builder',
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: context.auraTheme.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        isArabic
                                            ? 'حدد الهدف والمعدات وتخصيص التمارين خطوة بخطوة'
                                            : 'Configure goals, equipment, and full plan customization',
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color:
                                              context.auraTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(sheetContext).pop();
                                    setState(() {
                                      _state = WorkoutHubState.unconfigured;
                                    });
                                  },
                                  style: TextButton.styleFrom(
                                    backgroundColor: context.auraTheme.surface,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: Text(
                                    isArabic ? 'بدء المعالج' : 'Launch',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: context.auraTheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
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

  Future<void> _quickSwitchRoutine(
    int days,
    RoutineSuggestion routine,
    bool isArabic,
    BuildContext sheetContext,
  ) async {
    try {
      await _dio.post('/workouts/setup', data: {
        'daysPerWeek': days,
        'splitType': routine.splitType,
        'splitName': routine.name,
      });

      if (sheetContext.mounted) {
        Navigator.of(sheetContext).pop();
      }

      await _loadRoutine();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تم تغيير خطة التمرين إلى "${routine.name}" بنجاح!'
                  : 'Workout plan changed to "${routine.name}" successfully!',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600),
            ),
            backgroundColor: context.auraTheme.primary,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        String errorMsg = isArabic
            ? 'حدث خطأ أثناء تغيير الخطة'
            : 'Failed to switch workout plan';
        if (e is DioException && e.response?.data is Map) {
          errorMsg = e.response?.data['error'] as String? ?? errorMsg;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(errorMsg, style: const TextStyle(color: Colors.white)),
            backgroundColor: const Color(0xFFE53935),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ══════════════════════════════════════════════════════════════
  // HUB VIEW  (unconfigured + ready)
  // ══════════════════════════════════════════════════════════════

  Widget _buildHubView(bool isArabic) {
    final exercises = _getEffectiveExercises();

    return Container(
      color: context.auraTheme.background,
      child: SingleChildScrollView(
        key: const ValueKey('hub'),
        padding:
            const EdgeInsets.fromLTRB(AppSpace.gutter, 8, AppSpace.gutter, 130),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),

            // 1. Top Header (only when not in active workout)
            if (_state != WorkoutHubState.activeWorkout) ...[
              LargeTitleHeader(
                title: isArabic ? 'التمرين' : 'Train',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_streakDays > 0)
                    StreakPill(
                      days: _streakDays,
                      label: isArabic
                          ? 'سلسلة $_streakDays أيام'
                          : '$_streakDays-day streak',
                    ),
                  PopupMenuButton<String>(
                    tooltip: isArabic ? 'المزيد' : 'More',
                    icon: Icon(Icons.more_horiz_rounded,
                        color: context.auraTheme.textPrimary),
                    onSelected: (v) {
                      if (v == 'swap') _showSwapSessionSheet(isArabic);
                      if (v == 'plan') _showChangePlanSheet(isArabic);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'swap',
                        child: Text(_currentSession?.isSkipped == true
                            ? (isArabic ? 'استئناف اليوم' : 'Resume Today')
                            : (isArabic
                                ? 'تبديل أو تخطي اليوم'
                                : 'Swap or Skip Today')),
                      ),
                      PopupMenuItem(
                          value: 'plan',
                          child:
                              Text(isArabic ? 'تغيير الخطة' : 'Change Plan')),
                    ],
                  ),
                ]),
              ),
              const SizedBox(height: 16),
            ],

            // ── UNCONFIGURED: Step-by-Step Wizard & AI Review ──────────
            if (_state == WorkoutHubState.unconfigured)
              WorkoutPlanWizard(
                dio: _dio,
                isArabic: isArabic,
                onRoutineConfirmed: () => _loadRoutine(silent: false),
              ),

            // ── ACTIVE WORKOUT: Option A In-Place Gym Mode ──────────
            if (_state == WorkoutHubState.activeWorkout) ...[
              _buildLiveWorkoutSessionHeader(isArabic, exercises),
              const SizedBox(height: 10),
              _buildExerciseSwitcherPills(exercises, isArabic),
              if (_restSecondsRemaining > 0) _buildRestTimerBanner(isArabic),
              const SizedBox(height: 12),
              _buildActiveExerciseTrackerCard(isArabic, exercises),
              const SizedBox(height: 18),
            ],

            // ── READY (NOT in active workout): Routine Banner & Timeline ─────
            if (_state == WorkoutHubState.ready) ...[
              Builder(builder: (context) {
                final target = (_activeRoutine != null &&
                        _activeRoutine!.breakdown.isNotEmpty)
                    ? _activeRoutine!.breakdown
                        .where((d) => !d.toLowerCase().contains('rest'))
                        .length
                    : _activeDays;
                final done = _completedDaysThisWeek.where((d) => d).length;
                final skipped = _currentSession?.isSkipped == true;
                final count = exercises.length;
                return TrainPlanCard(
                  routineName: _activeRoutine?.name ?? 'Upper / Lower Split',
                  focus: skipped
                      ? (isArabic ? 'متخطى (راحة)' : 'Skipped (Rest)')
                      : (_currentSession?.todayDayName ?? 'Today'),
                  detail: isArabic
                      ? '$count تمارين'
                      : '$count ${count == 1 ? 'Exercise' : 'Exercises'}',
                  skipped: skipped,
                  completedDays: _completedDaysThisWeek,
                  targetDays: target,
                  weekLabel: isArabic
                      ? '$done من $target هذا الأسبوع'
                      : '$done of $target workouts this week',
                  changePlanLabel: isArabic ? 'تغيير الخطة' : 'Change Plan',
                  onTap: () => _showRoutineDetailsModal(isArabic),
                  onChangePlan: () => _showChangePlanSheet(isArabic),
                  primaryAction: PrimaryActionButton(
                    label: isArabic ? 'ابدأ التمرين' : 'Start Workout',
                    icon: Icons.play_arrow_rounded,
                    onPressed: _startWorkout,
                  ),
                );
              }),
              const SizedBox(height: AppSpace.xl),
              SectionTitle(isArabic ? 'تمارين اليوم' : "Today's Exercises"),
              const SizedBox(height: AppSpace.sm),
              if (exercises.isNotEmpty)
                ExerciseGroupList(
                  rows: [
                    for (var idx = 0; idx < exercises.length; idx++)
                      ExerciseRowData(
                        name: exercises[idx].name,
                        subtitle:
                            '${exercises[idx].targetSets} Sets · ${exercises[idx].muscleGroup.isNotEmpty ? exercises[idx].muscleGroup : "Target"}',
                        lastTime: (exercises[idx].lastWeekWeight != null &&
                                exercises[idx].lastWeekWeight! > 0)
                            ? UnitConverter.shortWeight(
                                exercises[idx].lastWeekWeight!,
                                _units)
                            : null,
                        onTap: () => _onExerciseTileTap(
                          exercises[idx].name,
                          '${exercises[idx].targetSets} Sets · ${exercises[idx].muscleGroup.isNotEmpty ? exercises[idx].muscleGroup : "Target"}',
                          isArabic,
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: AppSpace.lg),
              const SizedBox(height: 4),
              const SizedBox(height: AppSpace.xl),
            ],

            // 6. AI Coach Assistant Card (hidden mid-workout)
            if (_state != WorkoutHubState.activeWorkout)
              CoachChatCard(
                coachNote: _currentSession?.coachNote,
                isArabic: isArabic,
                dio: _dio,
                onSessionUpdated: (updatedSession) {
                  setState(() {
                    _currentSession = updatedSession;
                  });
                },
                onRoutineUpdated: () => _loadRoutine(silent: true),
              ),
            const SizedBox(height: 20),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Future<void> _overrideSession(String dayType,
      {BuildContext? popContext}) async {
    final ctx = popContext ?? context;
    if (ctx.mounted) Navigator.of(ctx).pop();
    setState(() => _state = WorkoutHubState.loading);
    try {
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      _lastLoadedDate = todayStr;
      _sessionTimer?.cancel();
      await _discardOnServer();
      await _clearActiveWorkoutPersistedState();
      _activeSessionId = null;
      _sessionStartTimeMs = null;
      _activeExerciseIndex = 0;
      _activeExerciseSets.clear();
      await _dio.post('/workouts/session/override', data: {
        'date': todayStr,
        'dayType': dayType,
      });
      await _loadRoutine();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(dayType == 'skip'
                ? 'Today marked as skipped'
                : 'Session updated to $dayType'),
            backgroundColor: _C.cyan,
          ),
        );
      }
    } catch (e) {
      setState(() => _state = WorkoutHubState.ready);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to update session'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showSwapSessionSheet(bool isArabic) {
    final rawBreakdown = _activeRoutine?.breakdown ?? [];
    final uniqueTypes = <String>[];
    for (final t in rawBreakdown) {
      if (!uniqueTypes.contains(t)) {
        uniqueTypes.add(t);
      }
    }

    final currentType = _currentSession?.isSkipped == true
        ? 'skip'
        : (_currentSession?.todayDayName ?? 'Rest');

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: context.auraTheme.card,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.auraTheme.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: context.auraTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.swap_horiz_rounded,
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
                          isArabic
                              ? 'تغيير أو تخطي تمرين اليوم'
                              : "Swap Today's Session",
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isArabic
                              ? 'اختر نوع التمرين لليوم بدون تغيير الجدول الأساسي'
                              : 'Override today\'s target session without modifying your overall routine split.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: context.auraTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.auraTheme.textSecondary),
                    splashRadius: 20,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_swapSuggestionNote != null &&
                  _swapSuggestionNote!.trim().isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.auraTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: context.auraTheme.primary.withOpacity(0.2),
                        width: 1),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.psychology_rounded,
                          color: context.auraTheme.primary, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _swapSuggestionNote!,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: context.auraTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              Text(
                isArabic ? 'الجلسات المتاحة' : 'AVAILABLE SESSIONS',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: context.auraTheme.textSecondary,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 8),

              ...uniqueTypes.map((type) {
                final isSelected = type == currentType;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () => _overrideSession(type),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? context.auraTheme.surface
                            : context.auraTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? context.auraTheme.primary
                              : context.auraTheme.border,
                          width: isSelected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                type == 'Rest'
                                    ? Icons.nightlight_round
                                    : Icons.fitness_center_rounded,
                                color: isSelected
                                    ? context.auraTheme.primary
                                    : context.auraTheme.textSecondary,
                                size: 18,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                type,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? context.auraTheme.primary
                                      : context.auraTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          if (isSelected)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: context.auraTheme.primary,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded,
                                      size: 12, color: Colors.white),
                                  const SizedBox(width: 4),
                                  Text(
                                    isArabic ? 'الحالي' : 'ACTIVE',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),

              const SizedBox(height: 6),
              Divider(color: context.auraTheme.border, height: 1),
              const SizedBox(height: 12),

              Builder(
                builder: (context) {
                  final isSkipped = currentType == 'skip';
                  return InkWell(
                    onTap: () => _overrideSession('skip'),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        color: isSkipped
                            ? context.auraTheme.surface
                            : context.auraTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSkipped
                              ? const Color(0xFFD97706)
                              : const Color(0xFFFFD166).withOpacity(0.5),
                          width: isSkipped ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.do_not_disturb_on_rounded,
                                color: Color(0xFFD97706),
                                size: 18,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                isArabic
                                    ? 'تخطي تمرين اليوم (راحة إضافية)'
                                    : 'Skip Today (Intentionally Rest)',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: isSkipped
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSkipped
                                      ? const Color(0xFFD97706)
                                      : context.auraTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          if (isSkipped)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded,
                                      size: 12, color: Colors.white),
                                  const SizedBox(width: 4),
                                  Text(
                                    isArabic ? 'متخطى' : 'SKIPPED',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  bool _isBodyweightExercise(String name) {
    final lower = name.toLowerCase();
    return lower.contains('pull-up') ||
        lower.contains('pull up') ||
        lower.contains('chin-up') ||
        lower.contains('chin up') ||
        lower.contains('push-up') ||
        lower.contains('push up') ||
        lower.contains('dip') ||
        lower.contains('crunch') ||
        lower.contains('plank') ||
        lower.contains('leg raise') ||
        lower.contains('bodyweight') ||
        lower.contains('calisthenic');
  }

  // ══════════════════════════════════════════════════════════════
  // ACTIVE WORKOUT VIEW
  // ══════════════════════════════════════════════════════════════
}
// ══════════════════════════════════════════════════════════════
// EXTRACTED COMPONENT 1: CoachInputCard (Isolated text field state)
// ══════════════════════════════════════════════════════════════

// ══════════════════════════════════════════════════════════════
// EXTRACTED COMPONENT 1: CoachChatCard (Isolated chat conversation state)
// ══════════════════════════════════════════════════════════════
