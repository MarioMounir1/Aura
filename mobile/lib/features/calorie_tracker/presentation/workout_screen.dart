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
import '../../../core/services/analytics_service.dart';
import '../../../core/widgets/ad_banner.dart';
import '../../../core/widgets/app_button.dart';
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
import 'package:cached_network_image/cached_network_image.dart';
import '../data/services/exercise_media_service.dart';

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

  factory _ActiveSetDraft.fromJson(Map<String, dynamic> json) => _ActiveSetDraft(
    setIndex: json['setIndex'] as int? ?? 1,
    label: json['label'] as String? ?? 'Working Set',
    weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
    reps: json['reps'] as int? ?? 10,
    isCompleted: json['isCompleted'] as bool? ?? false,
    workoutExerciseId: json['workoutExerciseId'] as String?,
  );
}

class _ParsedSet {
  final double weight;
  final int reps;
  const _ParsedSet(this.weight, this.reps);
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
      final currentTodayStr = DateTime.now().toIso8601String().split('T')[0];
      if (_lastLoadedDate != currentTodayStr) {
        _lastLoadedDate = currentTodayStr;
        _loadRoutine(silent: true);
      }
      if (_state == WorkoutHubState.activeWorkout && _sessionStartTimeMs != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        setState(() {
          _sessionElapsedSeconds = ((nowMs - _sessionStartTimeMs!) / 1000).floor().clamp(0, 86400 * 2);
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
  static const String _activeWorkoutStartTimeKey = 'active_workout_start_epoch_ms';
  static const String _activeWorkoutExerciseIndexKey = 'active_workout_exercise_index';
  static const String _activeWorkoutSetsDataKey = 'active_workout_sets_data_json';
  static const String _activeWorkoutSessionIdKey = 'active_workout_session_id';
  static const String _activeWorkoutRestEndKey = 'active_workout_rest_end_epoch_ms';
  static const String _activeWorkoutRestTotalKey = 'active_workout_rest_total_seconds';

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
      _sessionElapsedSeconds = ((nowMs - startMs) / 1000).floor().clamp(0, 86400 * 2);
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
      final completedDates = prefs.getStringList(_completedDatesKey) ?? <String>[];
      for (final dateStr in completedDates) {
        final summaryStr = prefs.getString('$_workoutSummaryPrefix$dateStr');
        if (summaryStr != null && summaryStr.isNotEmpty) {
          try {
            _savedSessionSummaries[dateStr] = jsonDecode(summaryStr) as Map<String, dynamic>;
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

  Future<void> _persistWorkoutSummary(String dateStr, Map<String, dynamic> summaryData) async {
    try {
      _savedSessionSummaries[dateStr] = summaryData;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_workoutSummaryPrefix$dateStr', jsonEncode(summaryData));
      final completedDates = prefs.getStringList(_completedDatesKey) ?? <String>[];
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

  void _applyRoutineData(Map<String, dynamic> rootData, {bool preserveActiveState = false}) {
    final data = rootData['routine'] as Map<String, dynamic>?;
    final sessionData = rootData['currentSession'] as Map<String, dynamic>?;
    final swapNote = rootData['swapSuggestionNote'] as String?;
    if (data == null) return;

    final splitType = data['splitType'] as String;
    final splitName = data['splitName'] as String? ?? data['splitType'] as String;
    final days      = data['daysPerWeek'] as int? ?? 4;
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

    final todaySessionObj = sessionData != null ? CurrentSession.fromJson(sessionData) : null;
    final List<WeekDayDetail> weekDetails = (rawWeekDetails != null && rawWeekDetails.isNotEmpty)
        ? List.generate(7, (i) {
            final dayDate = monday.add(Duration(days: i));
            final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
            final base = i < rawWeekDetails.length
                ? WeekDayDetail.fromJson(rawWeekDetails[i] as Map<String, dynamic>)
                : null;
            final isToday = i == todayIndex;
            final isPast = i < todayIndex;
            final isCompleted = _savedSessionSummaries.containsKey(dayDateStr) ||
                (i < completedList.length && completedList[i]) ||
                (base?.isCompleted ?? false);
            final isRest = base?.isRest ?? false;
            final dayType = (isToday && todaySessionObj?.todayDayName != null && todaySessionObj!.todayDayName.isNotEmpty)
                ? todaySessionObj.todayDayName
                : (base?.dayType ?? (i < scheduleDays.length ? scheduleDays[i] : 'Rest'));

            return (base ?? WeekDayDetail(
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
            )).copyWith(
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
            final dType = (i == todayIndex && todaySessionObj?.todayDayName != null && todaySessionObj!.todayDayName.isNotEmpty)
                ? todaySessionObj.todayDayName
                : (i < scheduleDays.length ? scheduleDays[i] : 'Rest');
            final isRest = dType.toLowerCase().contains('rest');
            final isToday = i == todayIndex;
            final isPast = i < todayIndex;
            final isCompleted = _savedSessionSummaries.containsKey(dayDateStr) ||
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
      _activeDays   = days;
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
      _currentSession = sessionData != null
          ? CurrentSession.fromJson(sessionData)
          : null;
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
      final resp = await _dio.get('/workouts/routine?date=$todayStr');
      if (!mounted) return;
      final rootData = resp.data is Map ? resp.data['data'] as Map<String, dynamic>? : null;
      final data = rootData?['routine'] as Map<String, dynamic>?;
      if (data != null && rootData != null) {
        // Backend returned a saved routine
        _applyRoutineData(rootData, preserveActiveState: _state == WorkoutHubState.activeWorkout);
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
    final exercises = _getEffectiveExercises();

    _activeExerciseSets.clear();
    for (int i = 0; i < exercises.length; i++) {
      final ex = exercises[i];
      final setsCount = ex.targetSets > 0 ? ex.targetSets : 3;
      final isBw = _isBodyweightExercise(ex.name);
      final defaultWeight = (ex.lastWeekWeight != null && ex.lastWeekWeight! >= 0)
          ? ex.lastWeekWeight!
          : (isBw ? 0.0 : 50.0);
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

    final workoutState = context.read<WorkoutBloc>().state;
    if (workoutState is! WorkoutSessionActive) {
      context.read<WorkoutBloc>().add(StartWorkoutSession(
        _currentSession != null ? _currentSession!.routineName : 'Live Workout',
        initialExercises: exercises,
      ));
    }

    setState(() {
      _state = WorkoutHubState.activeWorkout;
    });

    _persistActiveWorkoutState();
  }

  void _startSessionTimer() {
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_sessionStartTimeMs != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final elapsed = ((nowMs - _sessionStartTimeMs!) / 1000).floor().clamp(0, 86400 * 2);
        if (elapsed != _sessionElapsedSeconds) {
          setState(() => _sessionElapsedSeconds = elapsed);
        }
      } else {
        setState(() => _sessionElapsedSeconds++);
      }
    });
  }

  Future<void> _finishWorkout() async {
    final currentSessionId = _activeSessionId;
    final durationSeconds = _sessionElapsedSeconds > 0
        ? _sessionElapsedSeconds
        : (_sessionStartTimeMs != null
            ? ((DateTime.now().millisecondsSinceEpoch - _sessionStartTimeMs!) ~/ 1000).clamp(0, 86400 * 2)
            : 0);

    _sessionTimer?.cancel();
    _restTimer?.cancel();
    await _clearActiveWorkoutPersistedState();
    _sessionStartTimeMs = null;
    _activeSessionId = null;

    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    final todayDayName = DateFormat('EEEE').format(now);

    final exercises = _getEffectiveExercises();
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
            setDetails.add('${s.weight % 1 == 0 ? s.weight.toInt() : s.weight} kg × ${s.reps}');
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

    final routineTitle = _currentSession?.todayDayName ?? _activeRoutine?.name ?? 'Training Session';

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

    if (currentSessionId != null && currentSessionId.isNotEmpty) {
      try {
        await _dio.post('/workouts/session/$currentSessionId/finish', data: {'notes': 'Great workout!'});
      } catch (_) {}
    }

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
          routine['weekScheduleDetails'] = _weekScheduleDetails.map((w) => w.toJson()).toList();
        }
        await prefs.setString(_cachedRoutineKey, jsonEncode(decoded));
      }
    } catch (_) {}

    try {
      context.read<WorkoutBloc>().add(const FinishWorkoutSession());
    } catch (_) {}

    if (mounted) {
      setState(() {
        _state = WorkoutHubState.ready;
        _restSecondsRemaining = 0;
      });
      final completionMsg = totalSets > 0
          ? 'Workout successfully completed! Logged $totalSets sets across ${loggedSummary.length} exercise${loggedSummary.length == 1 ? "" : "s"}.'
          : 'Workout session completed! Duration: ${_formatDuration(durationSeconds)} ($estCal kcal burned).';
      _showPostWorkoutSummarySheet(completionMsg);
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
          nextSetNum = nextIncomplete != -1 ? (nextIncomplete + 1) : sets.length;
        }
        NotificationService().showInWorkoutRestNotification(nextSetNumber: nextSetNum);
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
        _restEndTimeMs = DateTime.now().millisecondsSinceEpoch + (_restSecondsRemaining * 1000);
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
      final weId = setDraft.workoutExerciseId ?? ex?.workoutExerciseId ?? ex?.id ?? (ex != null ? ex.name : 'exercise_$exIndex');

      context.read<WorkoutBloc>().add(LogSetEvent(
        setIndex: setDraft.setIndex,
        weightKg: setDraft.weight,
        reps: setDraft.reps,
        workoutExerciseId: weId,
      ));

      _startRestTimer(90);
    }
  }

  void _updateSetWeight(int exIndex, int setIndex, double delta) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      sets[setIndex].weight = (sets[setIndex].weight + delta).clamp(0.0, 999.0);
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
        weight: lastSet?.weight ?? (isBw ? 0.0 : 50.0),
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
    final ex = exercises.length > _activeExerciseIndex ? exercises[_activeExerciseIndex] : null;

    if (currentSets != null) {
      for (final s in currentSets) {
        if (!s.isCompleted) {
          s.isCompleted = true;
          final weId = s.workoutExerciseId ?? ex?.workoutExerciseId ?? ex?.id ?? (ex != null ? ex.name : 'exercise_$_activeExerciseIndex');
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
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${ex?.name ?? "Exercise"} saved! Next: ${exercises[_activeExerciseIndex].name}',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF235A42),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } else {
      _finishWorkout();
    }
  }

  void _showEditWeightDialog(int exIndex, int setIndex) {
    final sets = _activeExerciseSets[exIndex];
    if (sets == null || setIndex >= sets.length) return;
    double currentVal = sets[setIndex].weight;
    final controller = TextEditingController(
      text: currentVal % 1 == 0 ? currentVal.toInt().toString() : currentVal.toString(),
    );

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              'Set ${setIndex + 1} — Weight',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16, color: const Color(0xFF1C2B1E)),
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
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.remove_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = double.tryParse(controller.text) ?? currentVal;
                        final newVal = (val - 2.5).clamp(0.0, 999.0);
                        setDialogState(() {
                          controller.text = newVal % 1 == 0 ? newVal.toInt().toString() : newVal.toString();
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
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          autofocus: true,
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                          decoration: InputDecoration(
                            suffixText: 'kg',
                            suffixStyle: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFF7A8B7B)),
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFFF1F6F2),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = double.tryParse(controller.text) ?? currentVal;
                        final newVal = (val + 2.5).clamp(0.0, 999.0);
                        setDialogState(() {
                          controller.text = newVal % 1 == 0 ? newVal.toInt().toString() : newVal.toString();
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
                child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF7A8B7B), fontWeight: FontWeight.w600)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF235A42),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  final parsed = double.tryParse(controller.text);
                  if (parsed != null && parsed >= 0) {
                    setState(() {
                      sets[setIndex].weight = parsed;
                    });
                    _persistActiveWorkoutState();
                  }
                  Navigator.pop(ctx);
                },
                child: Text('Done', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
              ),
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
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              'Set ${setIndex + 1} — Reps',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16, color: const Color(0xFF1C2B1E)),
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
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.remove_rounded, color: Color(0xFF235A42)),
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
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                          decoration: InputDecoration(
                            suffixText: 'reps',
                            suffixStyle: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFF7A8B7B)),
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFFF1F6F2),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, color: Color(0xFF235A42)),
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
                child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF7A8B7B), fontWeight: FontWeight.w600)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF235A42),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                child: Text('Done', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
              ),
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
            ? ((DateTime.now().millisecondsSinceEpoch - _sessionStartTimeMs!) ~/ 1000).clamp(0, 86400 * 2)
            : 0);
    final durationText = _formatDuration(durationSeconds);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isArabic ? 'جلسة التمرين 🏋️' : 'Workout Session 🏋️',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: const Color(0xFF1C2B1E)),
        ),
        content: Text(
          hasLoggedSets
              ? (isArabic
                  ? 'لقد أكملت $loggedSetsCount مجموعة في $loggedExercisesCount تمارين خلال $durationText. هل تريد حفظ الجلسة الآن، إبقاءها تعمل في الخلفية، أو إلغاءها؟'
                  : 'You completed $loggedSetsCount set(s) across $loggedExercisesCount exercise(s) in $durationText. Would you like to save & finish, keep it running in the background, or discard?')
              : (isArabic
                  ? 'مدة التمرين الحالية: $durationText. هل تريد حفظ الجلسة وإنهاءها، إبقاءها تعمل في الخلفية، أو إلغاءها؟'
                  : 'Current workout duration: $durationText. Would you like to save & finish this workout, keep it in the background, or discard?'),
          style: GoogleFonts.inter(fontSize: 14, color: const Color(0xFF5A6E5D), height: 1.4),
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
                  style: GoogleFonts.inter(color: const Color(0xFFEF4444), fontWeight: FontWeight.w600, fontSize: 13),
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
                  style: GoogleFonts.inter(color: const Color(0xFF0284C7), fontWeight: FontWeight.w600, fontSize: 13),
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
                  style: GoogleFonts.inter(color: const Color(0xFF5A6E5D), fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF235A42),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _finishWorkout();
                },
                child: Text(
                  isArabic ? 'حفظ وإنهاء' : 'Save & Finish',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveWorkoutSessionHeader(bool isArabic, List<SessionExercise> exercises) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFE2EBE4), width: 1.2),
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
              color: const Color(0xFFEAF5EE),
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
                    color: const Color(0xFF235A42),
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
                  color: const Color(0xFF1C2B1E),
                  letterSpacing: 0.5,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              InkWell(
                onTap: () => _showWorkoutOverviewSheet(isArabic, exercises),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                          color: const Color(0xFF7A8B7B),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.format_list_bulleted_rounded, size: 12, color: Color(0xFF7A8B7B)),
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
                  color: const Color(0xFFF1F6F2),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFD3E4D7), width: 1),
                ),
                child: const Icon(Icons.close_rounded, color: Color(0xFF5A6E5D), size: 18),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExerciseSwitcherPills(List<SessionExercise> exercises, bool isArabic) {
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
            padding: EdgeInsets.only(right: idx == exercises.length - 1 ? 0 : 8),
            child: InkWell(
              onTap: () {
                setState(() => _activeExerciseIndex = idx);
                _persistActiveWorkoutState();
              },
              borderRadius: BorderRadius.circular(20),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF235A42)
                      : (isCompleted ? const Color(0xFFEAF5EE) : Colors.white),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFF235A42)
                        : (isCompleted
                            ? const Color(0xFF235A42).withOpacity(0.3)
                            : const Color(0xFFD3E4D7)),
                    width: 1.2,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: const Color(0xFF235A42).withOpacity(0.2),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          )
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isCompleted) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: isSelected ? Colors.white : const Color(0xFF235A42),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      '${idx + 1}. ${ex.name}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : (isCompleted ? const Color(0xFF235A42) : const Color(0xFF5A6E5D)),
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
        color: const Color(0xFFEAF5EE),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF235A42).withOpacity(0.25), width: 1.2),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_bottom_rounded, color: Color(0xFF235A42), size: 18),
          const SizedBox(width: 8),
          Text(
            isArabic ? 'الراحة: ' : 'Rest: ',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF235A42),
            ),
          ),
          Text(
            _formatDuration(_restSecondsRemaining),
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1C2B1E),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFD3E4D7), width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('💧', style: TextStyle(fontSize: 10)),
                const SizedBox(width: 3),
                Text(
                  'Sip water',
                  style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF235A42)),
                ),
              ],
            ),
          ),
          const Spacer(),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFD3E4D7)),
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
                color: const Color(0xFF235A42),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xFF235A42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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

  Widget _buildActiveExerciseTrackerCard(bool isArabic, List<SessionExercise> exercises) {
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
      final defaultWeight = (ex.lastWeekWeight != null && ex.lastWeekWeight! >= 0)
          ? ex.lastWeekWeight!
          : (isBw ? 0.0 : 50.0);
      final defaultReps = (ex.lastWeekReps != null && ex.lastWeekReps! > 0)
          ? ex.lastWeekReps!
          : 10;
      _activeExerciseSets[_activeExerciseIndex] = List.generate(setsCount, (sIdx) {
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
        ? 'Last: ${ex.lastWeekWeight!.toStringAsFixed(0)} kg × ${ex.lastWeekReps ?? 10}'
        : null;

    final isLastExercise = _activeExerciseIndex == exercises.length - 1;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE2EBE4), width: 1.2),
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
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF5EE),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ex.muscleGroup.isNotEmpty ? ex.muscleGroup.toUpperCase() : (isArabic ? 'تمرين' : 'CHEST'),
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF235A42),
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.info_outline_rounded, color: Color(0xFF7A8B7B), size: 19),
                onPressed: () => _onExerciseTileTap(ex.name, '${ex.targetSets} Sets', isArabic),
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
                onTap: () => _onExerciseTileTap(ex.name, '${ex.targetSets} Sets', isArabic),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F6F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFDDE6DF)),
                    ),
                    child: (ExerciseMediaService.getThumbnailUrl(ex.name)?.isNotEmpty == true)
                        ? CachedNetworkImage(
                            imageUrl: ExerciseMediaService.getThumbnailUrl(ex.name)!,
                            fit: BoxFit.cover,
                            placeholder: (context, url) => const Center(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF235A42)),
                              ),
                            ),
                            errorWidget: (context, url, error) => const Center(
                              child: Icon(Icons.fitness_center_rounded, color: Color(0xFF3B7A5E), size: 24),
                            ),
                          )
                        : const Center(
                            child: Icon(Icons.fitness_center_rounded, color: Color(0xFF3B7A5E), size: 24),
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
                        color: const Color(0xFF1C2B1E),
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      prText ?? (ex.targetSets > 0 ? '${ex.targetSets} Working Sets' : '3 Sets'),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF5A6E5D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFE2EBE4)),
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
                      color: const Color(0xFF8A9C8D),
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
                      color: const Color(0xFF8A9C8D),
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
                      color: const Color(0xFF8A9C8D),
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
                      color: const Color(0xFF8A9C8D),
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
                      color: const Color(0xFF8A9C8D),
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
                color: isDone ? const Color(0xFFF1F8F4) : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: isDone
                    ? Border.all(
                        color: const Color(0xFF235A42).withValues(alpha: 0.2),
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
                          color: isDone ? const Color(0xFF235A42) : const Color(0xFFEDF3EE),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            '${setDraft.setIndex}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDone ? Colors.white : const Color(0xFF4A5D4D),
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
                    child: Center(
                      child: Text(
                        ex.lastWeekWeight != null && ex.lastWeekWeight! > 0
                            ? '${ex.lastWeekWeight!.toStringAsFixed(0)}'
                            : '—',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF7A8B7B),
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
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDone ? Colors.white : const Color(0xFFF3F6F4),
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: isDone
                                ? const Color(0xFF235A42).withValues(alpha: 0.25)
                                : const Color(0xFFE4EDE6),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Minus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetWeight(_activeExerciseIndex, sIdx, -2.5),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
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
                                  child: const Icon(Icons.remove_rounded, size: 14, color: Color(0xFF235A42)),
                                ),
                              ),
                            ),
                            // Editable number
                            Expanded(
                              child: InkWell(
                                onTap: () => _showEditWeightDialog(_activeExerciseIndex, sIdx),
                                child: Center(
                                  // scaleDown: never clip "182.5 kg" on narrow screens
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        '${setDraft.weight % 1 == 0 ? setDraft.weight.toInt() : setDraft.weight}',
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF1C2B1E),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        'kg',
                                        style: GoogleFonts.inter(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF7A8B7B),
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
                                onTap: () => _updateSetWeight(_activeExerciseIndex, sIdx, 2.5),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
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
                                  child: const Icon(Icons.add_rounded, size: 14, color: Color(0xFF235A42)),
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
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDone ? Colors.white : const Color(0xFFF3F6F4),
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color: isDone
                                ? const Color(0xFF235A42).withValues(alpha: 0.25)
                                : const Color(0xFFE4EDE6),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Minus circular button
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _updateSetReps(_activeExerciseIndex, sIdx, -1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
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
                                  child: const Icon(Icons.remove_rounded, size: 14, color: Color(0xFF235A42)),
                                ),
                              ),
                            ),
                            // Editable number
                            Expanded(
                              child: InkWell(
                                onTap: () => _showEditRepsDialog(_activeExerciseIndex, sIdx),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                    '${setDraft.reps}',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF1C2B1E),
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
                                onTap: () => _updateSetReps(_activeExerciseIndex, sIdx, 1),
                                borderRadius: BorderRadius.circular(15),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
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
                                  child: const Icon(Icons.add_rounded, size: 14, color: Color(0xFF235A42)),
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
                          onTap: () => _toggleSetCompleted(_activeExerciseIndex, sIdx),
                          borderRadius: BorderRadius.circular(18),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDone ? const Color(0xFF235A42) : const Color(0xFFF2F6F3),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFF235A42),
                                width: 1.8,
                              ),
                              boxShadow: isDone
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFF235A42).withValues(alpha: 0.32),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ]
                                  : [
                                      const BoxShadow(
                                        color: Color(0x08000000),
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              size: isDone ? 20 : 18,
                              color: isDone ? Colors.white : const Color(0xFF235A42),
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
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF5EE),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFD4E6D8), width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add_rounded, size: 15, color: Color(0xFF235A42)),
                        const SizedBox(width: 4),
                        Text(
                          isArabic ? 'إضافة مجموعة' : 'Add Set',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF235A42),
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
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDF2F2),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFF2D3D3), width: 1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.remove_rounded, size: 14, color: Color(0xFFB91C1C)),
                          const SizedBox(width: 4),
                          Text(
                            isArabic ? 'حذف مجموعة' : 'Remove Set',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFB91C1C),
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
            child: ElevatedButton(
              onPressed: () => _saveAndNextExercise(exercises.length),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF235A42),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isLastExercise) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.emoji_events_rounded, color: Color(0xFFFBBF24), size: 18),
                        const SizedBox(width: 6),
                        Text(
                          isArabic ? 'حفظ وإنهاء التمرين 🏆' : 'Save & Finish Workout 🏆',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      isArabic ? 'اكتملت جميع التمارين' : 'All exercises completed',
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        color: Colors.white.withOpacity(0.8),
                      ),
                    ),
                  ] else ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isArabic ? 'حفظ التمرين والمتابعة ➔' : 'Save Exercise & Continue ➔',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      isArabic
                          ? 'التالي: ${(_activeExerciseIndex + 1 < exercises.length) ? exercises[_activeExerciseIndex + 1].name : ""}'
                          : 'Next: ${(_activeExerciseIndex + 1 < exercises.length) ? exercises[_activeExerciseIndex + 1].name : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        color: Colors.white.withOpacity(0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isLastExercise) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _exitWorkoutConfirmation,
                icon: const Icon(
                  Icons.check_circle_rounded,
                  size: 17,
                  color: Color(0xFF235A42),
                ),
                label: Text(
                  isArabic ? 'إنهاء التمرين وحفظ التقدم' : 'Finish Workout & Save Progress',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF235A42),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFFEAF5EE),
                  foregroundColor: const Color(0xFF235A42),
                  side: BorderSide(
                    color: const Color(0xFF235A42).withValues(alpha: 0.3),
                    width: 1.2,
                  ),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showWorkoutOverviewSheet(bool isArabic, List<SessionExercise> exercises) {
    if (exercises.isEmpty) {
      exercises = _getEffectiveExercises();
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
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
                  color: const Color(0xFFD3E4D7),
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
                    color: const Color(0xFF1C2B1E),
                  ),
                ),
                Text(
                  '${exercises.length} ${isArabic ? "تمارين" : "exercises"}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF7A8B7B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(exercises.length, (idx) {
              final ex = exercises[idx];
              final isCurrent = idx == _activeExerciseIndex;
              final isCompleted = (_activeExerciseSets[idx]?.isNotEmpty == true) &&
                  (_activeExerciseSets[idx]!.every((s) => s.isCompleted));
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isCurrent ? const Color(0xFFF1F8F4) : const Color(0xFFFBFDFB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCurrent ? const Color(0xFF235A42) : const Color(0xFFE8EFEA),
                    width: isCurrent ? 1.5 : 1.0,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  leading: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? const Color(0xFF235A42)
                          : (isCurrent ? const Color(0xFF235A42) : const Color(0xFFEDF3EE)),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: isCompleted
                          ? const Icon(Icons.check_rounded, color: Colors.white, size: 16)
                          : Text(
                              '${idx + 1}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isCurrent ? Colors.white : const Color(0xFF4A5D4D),
                              ),
                            ),
                    ),
                  ),
                  title: Text(
                    ex.name,
                    style: GoogleFonts.inter(
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                      color: isCurrent ? const Color(0xFF235A42) : const Color(0xFF1C2B1E),
                    ),
                  ),
                  subtitle: Text(
                    '${ex.targetSets} sets · ${ex.muscleGroup}',
                    style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF7A8B7B)),
                  ),
                  trailing: isCurrent
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF235A42),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'ACTIVE',
                            style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        )
                      : (isCompleted
                          ? const Icon(Icons.check_circle_rounded, color: Color(0xFF235A42), size: 20)
                          : const Icon(Icons.chevron_right_rounded, color: Color(0xFFB0C0B4), size: 18)),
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
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _exitWorkoutConfirmation();
                },
                icon: const Icon(Icons.flag_rounded, size: 18, color: Color(0xFF235A42)),
                label: Text(
                  isArabic ? 'إنهاء التمرين وحفظ التقدم' : 'Finish Workout & Save Progress',
                  style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: const Color(0xFF235A42)),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF235A42), width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPostWorkoutSummarySheet(String summaryNote) {
    // Light palette matching the workout hub
    const Color sheetBg      = Color(0xFFFFFFFF);
    const Color sheetSurface = Color(0xFFF1F6F2);
    const Color sheetBorder  = Color(0xFFD3E4D7);
    const Color sheetPrimary = Color(0xFF235A42);
    const Color sheetTextPri = Color(0xFF1C2B1E);
    const Color sheetTextMut = Color(0xFF7A8B7B);
    const Color sheetAmber   = Color(0xFFF59E0B);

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
              BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, -4)),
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
                        child: const Icon(Icons.emoji_events_rounded, color: sheetAmber, size: 22),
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
                    icon: const Icon(Icons.close_rounded, color: sheetTextMut, size: 20),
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
                  border: Border.all(color: sheetPrimary.withValues(alpha: 0.20), width: 1.2),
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
                      child: const Icon(Icons.psychology_rounded, color: sheetPrimary, size: 20),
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
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: sheetPrimary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                ),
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
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return MultiBlocListener(
      listeners: [
        BlocListener<WorkoutBloc, WorkoutState>(
          listener: (context, workoutState) {
            if (workoutState is WorkoutSessionActive) {
              _activeSessionId = workoutState.sessionId;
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
            } else if (workoutState is WorkoutError) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(workoutState.message, style: const TextStyle(color: Colors.white)),
                  backgroundColor: _C.error,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            } else if (workoutState is WorkoutSessionFinished) {
              _loadRoutine();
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
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: _buildCurrentView(isArabic),
            ),
          ),
        ),
      ),
    );
  }

  void _exitWorkoutWithoutFinishing() async {
    _sessionTimer?.cancel();
    _restTimer?.cancel();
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
      color: const Color(0xFFF6F8F5),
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
          const Expanded(
            child: Center(
              child: CircularProgressIndicator(
                color: Color(0xFF235A42),
                strokeWidth: 2.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool get _isPremium {
    final profileState = context.read<ProfileBloc>().state;
    return profileState is ProfileLoaded && profileState.isPremium;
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
      'Push': const Color(0xFF235A42),   // primary green
      'Pull': const Color(0xFF3B7A5E),   // medium green
      'Legs': const Color(0xFF5A9E80),   // light green
      'Rest': const Color(0xFFB0C4B8),   // muted sage
      'Upper': const Color(0xFF235A42),
      'Lower': const Color(0xFF5A9E80),
      'Full': const Color(0xFF3B7A5E),
      'Cardio': const Color(0xFF059669),
    };

    Color _colorForLabel(String label) {
      for (final entry in splitColors.entries) {
        if (label.toLowerCase().contains(entry.key.toLowerCase())) {
          return entry.value;
        }
      }
      return const Color(0xFFB0C4B8);
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        decoration: const BoxDecoration(
          color: Colors.white,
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
                    color: const Color(0xFFD3E4D7),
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
                color: const Color(0xFF1E3A2B),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFDCF4E8),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Today: ${_currentSession?.todayDayName ?? "Training Day"}',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF235A42),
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
                color: const Color(0xFF8A9E8E),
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
                    final shortLabel = label.length > 4 ? label.substring(0, 4) : label;
                    final isToday = label == (_currentSession?.todayDayName ?? '');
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
                                color: const Color(0xFF8A9E8E),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: isToday ? color : color.withOpacity(0.15),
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
                color: const Color(0xFF8A9E8E),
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
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isToday ? color.withOpacity(0.08) : const Color(0xFFF7FAF8),
                      borderRadius: BorderRadius.circular(12),
                      border: isToday
                          ? Border.all(color: color.withOpacity(0.4), width: 1.5)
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
                            fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                            color: const Color(0xFF1C2B1E),
                          ),
                        ),
                        if (isToday) ...[
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showChangePlanSheet(isArabic);
                },
                icon: const Icon(Icons.tune_rounded, size: 18, color: Color(0xFF235A42)),
                label: Text(
                  isArabic ? 'تغيير أو تخصيص خطة التمرين' : 'Change or Customize Workout Plan',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF235A42),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF235A42), width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  backgroundColor: const Color(0xFFEAF5EE),
                ),
              ),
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
              decoration: const BoxDecoration(
                color: Colors.white,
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
                          color: const Color(0xFFD3E4D7),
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
                          color: const Color(0xFFEAF5EE),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.tune_rounded,
                          color: Color(0xFF235A42),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isArabic ? 'تغيير خطة التمرين' : 'Change Workout Plan',
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF1E3A2B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isArabic
                                  ? 'اختر جدولاً جاهزاً للتبديل فوراً أو أعد بناء الخطة'
                                  : 'Switch instantly to a proven split or rebuild it',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF6B7C6E),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF8A9E8E)),
                        splashRadius: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Days per week selector tabs
                  Text(
                    isArabic ? 'أيام التمرين في الأسبوع' : 'TRAINING DAYS PER WEEK',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF8A9E8E),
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
                                color: isSelected ? const Color(0xFF235A42) : const Color(0xFFF1F5F2),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected ? const Color(0xFF235A42) : const Color(0xFFD3E4D7),
                                  width: 1.2,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  isArabic ? '$days أيام' : '$days Days',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                    color: isSelected ? Colors.white : const Color(0xFF4A6B56),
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
                              color: const Color(0xFF8A9E8E),
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...routines.map((routine) {
                            final isCurrent = _activeRoutine?.splitType == routine.splitType &&
                                _activeDays == selectedDays;
                            final isThisSwitching = isSwitching && switchingSplitType == routine.splitType;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isCurrent ? const Color(0xFFEAF5EE) : const Color(0xFFF9FAF9),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isCurrent ? const Color(0xFF235A42) : const Color(0xFFDCE5DF),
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
                                            color: const Color(0xFF1E3A2B),
                                          ),
                                        ),
                                      ),
                                      if (isCurrent)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF235A42),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.check_circle_rounded, size: 12, color: Colors.white),
                                              const SizedBox(width: 4),
                                              Text(
                                                isArabic ? 'الخطة الحالية' : 'CURRENT',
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
                                      color: const Color(0xFF5A6E5D),
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  // Breakdown preview chips
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children: routine.breakdown.take(7).map((day) {
                                      final isRest = day.toLowerCase().contains('rest');
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isRest ? const Color(0xFFE8EDE9) : const Color(0xFFD4E9DC),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          day,
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: isRest ? const Color(0xFF7A8B7B) : const Color(0xFF235A42),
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
                                      child: ElevatedButton(
                                        onPressed: isSwitching
                                            ? null
                                            : () async {
                                                setSheetState(() {
                                                  isSwitching = true;
                                                  switchingSplitType = routine.splitType;
                                                });
                                                await _quickSwitchRoutine(
                                                  selectedDays,
                                                  routine,
                                                  isArabic,
                                                  sheetContext,
                                                );
                                              },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF235A42),
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                        ),
                                        child: isThisSwitching
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : Text(
                                                isArabic ? 'تطبيق هذه الخطة فوراً' : 'Switch to this Plan',
                                                style: GoogleFonts.inter(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                      ),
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
                              color: const Color(0xFFF1F6F2),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFD3E4D7), width: 1.2),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF235A42),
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
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isArabic ? 'المعالج الذكي الشامل' : 'Custom Wizard Builder',
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF1E3A2B),
                                        ),
                                      ),
                                      Text(
                                        isArabic
                                            ? 'حدد الهدف والمعدات وتخصيص التمارين خطوة بخطوة'
                                            : 'Configure goals, equipment, and full plan customization',
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          color: const Color(0xFF6B7C6E),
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
                                    backgroundColor: const Color(0xFFEAF5EE),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: Text(
                                    isArabic ? 'بدء المعالج' : 'Launch',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF235A42),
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
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFF235A42),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        String errorMsg = isArabic ? 'حدث خطأ أثناء تغيير الخطة' : 'Failed to switch workout plan';
        if (e is DioException && e.response?.data is Map) {
          errorMsg = e.response?.data['error'] as String? ?? errorMsg;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMsg, style: const TextStyle(color: Colors.white)),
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
      color: const Color(0xFFF6F8F5),
      child: SingleChildScrollView(
        key: const ValueKey('hub'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 130),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),

            // 1. Top Header (only when not in active workout)
            if (_state != WorkoutHubState.activeWorkout) ...[
              _WorkoutHeader(
                showAction: false,
                onActionTap: () {},
                streakDays: _streakDays,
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
              if (_restSecondsRemaining > 0)
                _buildRestTimerBanner(isArabic),
              const SizedBox(height: 12),
              _buildActiveExerciseTrackerCard(isArabic, exercises),
              const SizedBox(height: 18),
            ],

            // ── READY (NOT in active workout): Routine Banner & Timeline ─────
            if (_state == WorkoutHubState.ready) ...[
              // 2. Active Routine Banner
              _WorkoutActiveSummaryBanner(
                routineName: _activeRoutine?.name ?? 'Upper / Lower Split',
                focusArea: _currentSession?.isSkipped == true
                    ? (isArabic ? 'متخطى (راحة)' : 'Skipped (Rest)')
                    : (_currentSession?.todayDayName ?? 'Lower (Volume)'),
                exerciseCount: exercises.isNotEmpty ? exercises.length : 4,
                completedDays: _completedDaysThisWeek,
                targetDays: (_activeRoutine != null && _activeRoutine!.breakdown.isNotEmpty)
                    ? _activeRoutine!.breakdown.where((d) => !d.toLowerCase().contains('rest')).length
                    : _activeDays,
                isArabic: isArabic,
                onChangePlan: () => _showChangePlanSheet(isArabic),
                onTap: () => _showRoutineDetailsModal(isArabic),
              ),
              const SizedBox(height: 22),

              // 3. Exercise Timeline Section Header (Collapsible)
              GestureDetector(
                onTap: () {
                  setState(() => _showAllExercises = !_showAllExercises);
                },
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'EXERCISE TIMELINE',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF5A6E5D),
                        letterSpacing: 0.6,
                      ),
                    ),
                    Icon(
                      _showAllExercises ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: const Color(0xFF235A42),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Exercise Timeline Items (Foldable)
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child: Builder(
                  builder: (context) {
                    final List<Widget> tiles = exercises.isNotEmpty
                        ? List.generate(exercises.length, (idx) {
                            final ex = exercises[idx];
                            final prText = (ex.lastWeekWeight != null && ex.lastWeekWeight! > 0)
                                ? 'Last: ${ex.lastWeekWeight!.toStringAsFixed(0)} kg x ${ex.lastWeekReps ?? 10}'
                                : null;
                            final setsRepsStr = '${ex.targetSets} Sets · ${ex.muscleGroup.isNotEmpty ? ex.muscleGroup : "Target"}';

                            return _ExerciseTimelineTile(
                              key: ValueKey('${ex.name}_$idx'),
                              index: idx,
                              title: ex.name,
                              targetSetsReps: setsRepsStr,
                              prBadgeText: prText,
                              restTime: null,
                              isLast: idx == exercises.length - 1,
                              isCurrent: false,
                              isCompleted: false,
                              onTap: () => _onExerciseTileTap(ex.name, setsRepsStr, isArabic),
                            );
                          })
                        : [];

                    final visibleTiles = _showAllExercises ? tiles : tiles.take(2).toList();
                    final remainingCount = tiles.length - visibleTiles.length;

                    return Column(
                      children: [
                        ...visibleTiles,
                        if (remainingCount > 0) ...[
                          const SizedBox(height: 6),
                          Center(
                            child: InkWell(
                              onTap: () {
                                setState(() => _showAllExercises = !_showAllExercises);
                              },
                              borderRadius: BorderRadius.circular(20),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF5EE),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFFD3E4D7), width: 1.2),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _showAllExercises
                                          ? (isArabic ? 'طّي الجدول' : 'Fold timeline')
                                          : (isArabic ? 'عرض كل التمارين (+$remainingCount)' : 'Show all exercises (+$remainingCount)'),
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF235A42),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      _showAllExercises ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: const Color(0xFF235A42),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 4),

              // 5. Quick Action Card
              _WorkoutQuickActionCard(
                onTap: _startWorkout,
              ),
              const SizedBox(height: 10),

              // 5b. Swap or Skip Session button
              Center(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _showSwapSessionSheet(isArabic),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: _currentSession?.isSkipped == true
                            ? const Color(0xFFFFF8EE)
                            : const Color(0xFFEAF5EE),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _currentSession?.isSkipped == true
                              ? const Color(0xFFD97706).withOpacity(0.5)
                              : const Color(0xFF235A42).withOpacity(0.18),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _currentSession?.isSkipped == true
                                ? Icons.do_not_disturb_on_rounded
                                : Icons.swap_horiz_rounded,
                            size: 15,
                            color: _currentSession?.isSkipped == true
                                ? const Color(0xFFD97706)
                                : const Color(0xFF235A42),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _currentSession?.isSkipped == true
                                ? (isArabic ? 'اليوم متخطى · تغيير أو استئناف' : 'Today skipped · Change or resume')
                                : (isArabic ? 'تبديل أو تخطي جلسة اليوم' : 'Swap or skip today\'s session'),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _currentSession?.isSkipped == true
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF235A42),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],

            // 6. AI Coach Assistant Card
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

              // 7. Weekly Progress Card
              Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isArabic ? 'تقدمك' : 'Your Progress',
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1C2B1E),
                            ),
                          ),
                          Text(
                            isArabic ? '$_activeDays أيام/أسبوع' : '$_activeDays days/wk',
                            style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF6B7C6E)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      WeeklyCalendarRow(
                        weekScheduleDetails: _weekScheduleDetails,
                        completedDaysThisWeek: _completedDaysThisWeek,
                        isArabic: isArabic,
                        todaySessionName: _currentSession?.todayDayName,
                        isTodaySkipped: _currentSession?.isSkipped == true,
                        onDayTap: (detail) {
                          _showDayDetailSheet(detail, isArabic);
                        },
                      ),
                    ],
                  ),
              ),
                            const SizedBox(height: 32),
            ],
        ),
      ),
    );
  }

  Widget _buildStreakBadge() {
    if (_streakDays <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _C.amber.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _C.amber.withOpacity(0.35), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🔥', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 5),
          Text(
            '$_streakDays-Day Streak',
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: _C.amber),
          ),
        ],
      ),
    );
  }





  Widget _buildLocalAiBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _C.cyan.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _C.cyan.withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.memory_rounded, color: _C.cyan, size: 11),
          const SizedBox(width: 4),
          Text(
            'Local AI · offline',
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: _C.cyan,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _overrideSession(String dayType, {BuildContext? popContext}) async {
    final ctx = popContext ?? context;
    if (ctx.mounted) Navigator.of(ctx).pop();
    setState(() => _state = WorkoutHubState.loading);
    try {
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      _lastLoadedDate = todayStr;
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
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
            20, 0, 20,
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
                      color: const Color(0xFFD3E4D7),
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
                      color: const Color(0xFFEAF5EE),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      color: Color(0xFF235A42),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArabic ? 'تغيير أو تخطي تمرين اليوم' : "Swap Today's Session",
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF1E3A2B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isArabic
                              ? 'اختر نوع التمرين لليوم بدون تغيير الجدول الأساسي'
                              : 'Override today\'s target session without modifying your overall routine split.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7C6E),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF8A9E8E)),
                    splashRadius: 20,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_swapSuggestionNote != null && _swapSuggestionNote!.trim().isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF5EE),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF235A42).withOpacity(0.2), width: 1),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.psychology_rounded, color: Color(0xFF235A42), size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _swapSuggestionNote!,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E3A2B),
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
                  color: const Color(0xFF8A9E8E),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFFEAF5EE) : const Color(0xFFF9FAF9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected ? const Color(0xFF235A42) : const Color(0xFFDCE5DF),
                          width: isSelected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                type == 'Rest' ? Icons.nightlight_round : Icons.fitness_center_rounded,
                                color: isSelected ? const Color(0xFF235A42) : const Color(0xFF6B7C6E),
                                size: 18,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                type,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                  color: isSelected ? const Color(0xFF235A42) : const Color(0xFF1E3A2B),
                                ),
                              ),
                            ],
                          ),
                          if (isSelected)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF235A42),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded, size: 12, color: Colors.white),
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
              const Divider(color: Color(0xFFE2EBE4), height: 1),
              const SizedBox(height: 12),

              Builder(
                builder: (context) {
                  final isSkipped = currentType == 'skip';
                  return InkWell(
                    onTap: () => _overrideSession('skip'),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        color: isSkipped ? const Color(0xFFFFF8EE) : const Color(0xFFFFFBF2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSkipped ? const Color(0xFFD97706) : const Color(0xFFFFD166).withOpacity(0.5),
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
                                isArabic ? 'تخطي تمرين اليوم (راحة إضافية)' : 'Skip Today (Intentionally Rest)',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: isSkipped ? FontWeight.w800 : FontWeight.w600,
                                  color: isSkipped ? const Color(0xFFD97706) : const Color(0xFF1E3A2B),
                                ),
                              ),
                            ],
                          ),
                          if (isSkipped)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check_circle_rounded, size: 12, color: Colors.white),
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

  _ParsedSet _parseSetDetail(String setStr) {
    try {
      final isBw = setStr.toUpperCase().contains('BW');
      final regex = RegExp(r'(\d+(?:\.\d+)?)\s*(?:kg)?\s*[×x*]\s*(\d+)', caseSensitive: false);
      final match = regex.firstMatch(setStr);
      if (match != null) {
        final w = double.tryParse(match.group(1)!) ?? 0.0;
        final r = int.tryParse(match.group(2)!) ?? 10;
        return _ParsedSet(isBw ? 0.0 : w, r);
      }
      final repsOnly = RegExp(r'(\d+)\s*(?:reps)?', caseSensitive: false).firstMatch(setStr);
      if (repsOnly != null) {
        return _ParsedSet(0.0, int.tryParse(repsOnly.group(1)!) ?? 10);
      }
    } catch (_) {}
    return const _ParsedSet(0.0, 10);
  }

  String _formatSetDetail(double weight, int reps) {
    if (weight <= 0) {
      return '0 kg × $reps';
    }
    return '${weight % 1 == 0 ? weight.toInt() : weight} kg × $reps';
  }

  void _showEditCompletedSetDialog({
    required BuildContext modalContext,
    required StateSetter setModalState,
    required String dateStr,
    required String exerciseName,
    required int setIndex,
    required String currentSetStr,
    required List<Map<String, dynamic>> loggedExercisesSummary,
    required int exIdx,
    required VoidCallback onSaved,
  }) {
    final parsed = _parseSetDetail(currentSetStr);
    final isBw = _isBodyweightExercise(exerciseName);
    double initialWeight = (isBw && parsed.weight == 50.0) ? 0.0 : parsed.weight;
    int initialReps = parsed.reps;

    final weightController = TextEditingController(
      text: initialWeight <= 0 ? '0' : (initialWeight % 1 == 0 ? initialWeight.toInt().toString() : initialWeight.toString()),
    );
    final repsController = TextEditingController(text: initialReps.toString());

    showDialog(
      context: modalContext,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF5EE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.edit_note_rounded, color: Color(0xFF235A42), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Set ${setIndex + 1} — $exerciseName',
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                      ),
                      Text(
                        'Update logged reps & weight',
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500, color: const Color(0xFF5A6E5D)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 10),
                Text(
                  'REPS PERFORMED',
                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF7A8B7B), letterSpacing: 0.5),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.remove_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = int.tryParse(repsController.text) ?? initialReps;
                        final newVal = (val - 1).clamp(1, 999);
                        setDialogState(() => repsController.text = newVal.toString());
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: repsController,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                        decoration: InputDecoration(
                          suffixText: 'reps',
                          filled: true,
                          fillColor: const Color(0xFFF1F6F2),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = int.tryParse(repsController.text) ?? initialReps;
                        final newVal = (val + 1).clamp(1, 999);
                        setDialogState(() => repsController.text = newVal.toString());
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'WEIGHT',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF7A8B7B), letterSpacing: 0.5),
                    ),
                    InkWell(
                      onTap: () {
                        setDialogState(() => weightController.text = '0');
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF5EE),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Bodyweight (0 kg)',
                          style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w700, color: const Color(0xFF235A42)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.remove_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = double.tryParse(weightController.text) ?? initialWeight;
                        final newVal = (val - 2.5).clamp(0.0, 999.0);
                        setDialogState(() {
                          weightController.text = newVal % 1 == 0 ? newVal.toInt().toString() : newVal.toString();
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: weightController,
                        textAlign: TextAlign.center,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                        decoration: InputDecoration(
                          suffixText: 'kg',
                          filled: true,
                          fillColor: const Color(0xFFF1F6F2),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEAF5EE),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, color: Color(0xFF235A42)),
                      onPressed: () {
                        final val = double.tryParse(weightController.text) ?? initialWeight;
                        final newVal = (val + 2.5).clamp(0.0, 999.0);
                        setDialogState(() {
                          weightController.text = newVal % 1 == 0 ? newVal.toInt().toString() : newVal.toString();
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
                child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF7A8B7B), fontWeight: FontWeight.w600)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF235A42),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
                onPressed: () {
                  final newReps = int.tryParse(repsController.text) ?? initialReps;
                  final newW = double.tryParse(weightController.text) ?? initialWeight;
                  final updatedSetStr = _formatSetDetail(newW, newReps);

                  final rawSets = loggedExercisesSummary[exIdx]['sets'];
                  if (rawSets is List && setIndex < rawSets.length) {
                    rawSets[setIndex] = updatedSetStr;
                  }

                  Navigator.pop(ctx);
                  onSaved();
                },
                child: Text('Save Changes', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditExerciseAllSetsDialog({
    required BuildContext modalContext,
    required StateSetter setModalState,
    required String dateStr,
    required String exerciseName,
    required List<Map<String, dynamic>> loggedExercisesSummary,
    required int exIdx,
    required VoidCallback onSaved,
  }) {
    final rawSets = loggedExercisesSummary[exIdx]['sets'];
    if (rawSets is! List) return;
    final List<String> currentSets = rawSets.map((s) => s.toString()).toList();
    final isBw = _isBodyweightExercise(exerciseName);

    final List<TextEditingController> weightControllers = [];
    final List<TextEditingController> repsControllers = [];

    for (final s in currentSets) {
      final parsed = _parseSetDetail(s);
      final w = (isBw && parsed.weight == 50.0) ? 0.0 : parsed.weight;
      weightControllers.add(TextEditingController(
        text: w <= 0 ? '0' : (w % 1 == 0 ? w.toInt().toString() : w.toString()),
      ));
      repsControllers.add(TextEditingController(text: parsed.reps.toString()));
    }

    final bulkRepsController = TextEditingController();

    showDialog(
      context: modalContext,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF5EE),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.fitness_center_rounded, color: Color(0xFF235A42), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exerciseName,
                        style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800, color: const Color(0xFF1C2B1E)),
                      ),
                      Text(
                        'Edit reps & weight for all sets',
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500, color: const Color(0xFF5A6E5D)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2EBE4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'QUICK APPLY REPS TO ALL SETS',
                            style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: const Color(0xFF7A8B7B), letterSpacing: 0.5),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 40,
                                  child: TextField(
                                    controller: bulkRepsController,
                                    keyboardType: TextInputType.number,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
                                    decoration: InputDecoration(
                                      hintText: 'e.g. 15 or 20',
                                      hintStyle: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF9AA89C)),
                                      filled: true,
                                      fillColor: Colors.white,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFD3E4D7))),
                                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFD3E4D7))),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF235A42),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                ),
                                onPressed: () {
                                  final val = int.tryParse(bulkRepsController.text);
                                  if (val != null && val > 0) {
                                    setDialogState(() {
                                      for (final c in repsControllers) {
                                        c.text = val.toString();
                                      }
                                    });
                                  }
                                },
                                child: Text('Apply All', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          if (isBw) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () {
                                setDialogState(() {
                                  for (final c in weightControllers) {
                                    c.text = '0';
                                  }
                                });
                              },
                              child: Text(
                                'Set all to Bodyweight (0 kg)',
                                style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0xFF235A42)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'SETS BREAKDOWN',
                      style: GoogleFonts.inter(fontSize: 10.5, fontWeight: FontWeight.w800, color: const Color(0xFF7A8B7B), letterSpacing: 0.5),
                    ),
                    const SizedBox(height: 8),
                    ...List.generate(repsControllers.length, (sIdx) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F6F2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2EBE4)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: const BoxDecoration(
                                color: Color(0xFF235A42),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'S${sIdx + 1}',
                                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Weight (kg)', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF7A8B7B))),
                                  const SizedBox(height: 2),
                                  SizedBox(
                                    height: 36,
                                    child: TextField(
                                      controller: weightControllers[sIdx],
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Reps', style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: const Color(0xFF7A8B7B))),
                                  const SizedBox(height: 2),
                                  SizedBox(
                                    height: 36,
                                    child: TextField(
                                      controller: repsControllers[sIdx],
                                      keyboardType: TextInputType.number,
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: Colors.white,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (repsControllers.length > 1) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline_rounded, color: Color(0xFFB91C1C), size: 20),
                                onPressed: () {
                                  setDialogState(() {
                                    weightControllers.removeAt(sIdx);
                                    repsControllers.removeAt(sIdx);
                                  });
                                },
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                    Center(
                      child: TextButton.icon(
                        onPressed: () {
                          setDialogState(() {
                            final lastW = weightControllers.isNotEmpty ? weightControllers.last.text : '0';
                            final lastR = repsControllers.isNotEmpty ? repsControllers.last.text : '10';
                            weightControllers.add(TextEditingController(text: lastW));
                            repsControllers.add(TextEditingController(text: lastR));
                          });
                        },
                        icon: const Icon(Icons.add_rounded, size: 16, color: Color(0xFF235A42)),
                        label: Text('Add Another Set', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF235A42))),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel', style: GoogleFonts.inter(color: const Color(0xFF7A8B7B), fontWeight: FontWeight.w600)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF235A42),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
                onPressed: () {
                  final List<String> updatedSetStrings = [];
                  for (int i = 0; i < repsControllers.length; i++) {
                    final r = int.tryParse(repsControllers[i].text) ?? 10;
                    final w = double.tryParse(weightControllers[i].text) ?? 0.0;
                    updatedSetStrings.add(_formatSetDetail(w, r));
                  }
                  loggedExercisesSummary[exIdx]['sets'] = updatedSetStrings;
                  Navigator.pop(ctx);
                  onSaved();
                },
                child: Text('Save All Sets', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showDayDetailSheet(WeekDayDetail detail, bool isArabic) {
    final bool isCompleted = detail.isCompleted;
    final bool isSkipped = detail.isSkipped || (detail.isToday && _currentSession?.isSkipped == true);
    final bool isRest = !isCompleted && !isSkipped && (detail.isRest || detail.dayType.toLowerCase().contains('rest'));

    final String statusText = isCompleted
        ? (isArabic ? 'مكتمل بنجاح' : 'Workout Completed')
        : (isSkipped
            ? (isArabic ? 'جلسة متخطاة' : 'Session Skipped')
            : (isRest
                ? (isArabic ? 'يوم راحة' : 'Rest & Recovery')
                : (detail.isToday ? (isArabic ? 'اليوم' : 'Today\'s Session') : (isArabic ? 'مجدول' : 'Scheduled'))));

    final Color statusColor = isCompleted
        ? const Color(0xFF235A42)
        : (isSkipped
            ? const Color(0xFFD97706)
            : (isRest ? const Color(0xFF5A6E5D) : const Color(0xFF2563EB)));

    final IconData statusIcon = isCompleted
        ? Icons.check_circle_rounded
        : (isSkipped
            ? Icons.do_not_disturb_on_rounded
            : (isRest ? Icons.nightlight_round : Icons.fitness_center_rounded));

    int totalSetsCompleted = 0;
    int totalRepsCompleted = 0;
    double totalVolumeKg = 0;
    int estCalories = 0;
    List<Map<String, dynamic>> loggedExercisesSummary = [];
    String sessionTitle;
    final savedSummary = _savedSessionSummaries[detail.dateStr];
    if (savedSummary != null && (savedSummary['routineName'] as String?)?.isNotEmpty == true) {
      sessionTitle = savedSummary['routineName'] as String;
    } else if (isSkipped) {
      sessionTitle = isArabic ? 'راحة إضافية (متخطى)' : 'Skipped (Extra Rest)';
    } else if (detail.isToday && _currentSession?.todayDayName != null && _currentSession!.todayDayName.isNotEmpty) {
      sessionTitle = _currentSession!.todayDayName;
    } else if (detail.dayType.isNotEmpty &&
        detail.dayType != 'Completed' &&
        detail.dayType != 'Scheduled' &&
        detail.dayType != 'Today') {
      sessionTitle = detail.dayType;
    } else {
      final idx = DateTime.tryParse(detail.dateStr) != null
          ? (DateTime.parse(detail.dateStr).weekday - 1)
          : -1;
      final sched = _activeRoutine?.breakdown ?? [];
      if (idx >= 0 && idx < sched.length) {
        sessionTitle = sched[idx];
      } else {
        sessionTitle = _activeRoutine?.name ?? 'Training Session';
      }
    }

    // 1. Check if we have a persisted summary for this exact date
    if (savedSummary != null) {
      totalSetsCompleted = (savedSummary['totalSetsCompleted'] as num?)?.toInt() ?? 0;
      totalRepsCompleted = (savedSummary['totalRepsCompleted'] as num?)?.toInt() ?? 0;
      totalVolumeKg = (savedSummary['totalVolumeKg'] as num?)?.toDouble() ?? 0.0;
      estCalories = (savedSummary['estCalories'] as num?)?.toInt() ?? (totalVolumeKg * 0.14).clamp(120, 650).round();
      final rawExs = savedSummary['exercises'] as List<dynamic>?;
      if (rawExs != null) {
        loggedExercisesSummary = rawExs.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } else if (detail.isToday) {
      // 2. Active sets for today's workout if user is in-session
      final exercises = _getEffectiveExercises();
      for (int eIdx = 0; eIdx < exercises.length; eIdx++) {
        final ex = exercises[eIdx];
        final sets = _activeExerciseSets[eIdx];
        final List<String> setDetails = [];

        if (sets != null && sets.isNotEmpty) {
          for (final s in sets) {
            if (s.isCompleted) {
              totalSetsCompleted++;
              totalRepsCompleted += s.reps;
              totalVolumeKg += (s.weight * s.reps);
              setDetails.add('${s.weight % 1 == 0 ? s.weight.toInt() : s.weight} kg × ${s.reps}');
            }
          }
        }

        if (setDetails.isNotEmpty) {
          loggedExercisesSummary.add({
            'name': ex.name,
            'muscle': ex.muscleGroup,
            'sets': setDetails,
          });
        }
      }
      estCalories = (totalVolumeKg * 0.14).clamp(120, 650).round();
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            void recalculateAndPersist() {
              int newTotalSets = 0;
              int newTotalReps = 0;
              double newTotalVol = 0.0;
              for (final ex in loggedExercisesSummary) {
                final sList = ex['sets'];
                if (sList is List) {
                  for (final s in sList) {
                    newTotalSets++;
                    final p = _parseSetDetail(s.toString());
                    newTotalReps += p.reps;
                    newTotalVol += (p.weight * p.reps);
                  }
                }
              }
              final newEstCal = (newTotalVol * 0.14).clamp(30, 650).round();

              totalSetsCompleted = newTotalSets;
              totalRepsCompleted = newTotalReps;
              totalVolumeKg = newTotalVol;
              estCalories = newEstCal;

              final updatedMap = {
                if (savedSummary != null) ...savedSummary,
                'totalSetsCompleted': totalSetsCompleted,
                'totalRepsCompleted': totalRepsCompleted,
                'totalVolumeKg': totalVolumeKg,
                'estCalories': estCalories,
                'exercises': loggedExercisesSummary,
              };

              _persistWorkoutSummary(detail.dateStr, updatedMap);
              setModalState(() {});
              setState(() {});
            }

            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, -4)),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle Bar
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD3E4D7),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Title Row: Day & Date + Status Badge
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              detail.isToday
                                  ? DateFormat('EEE, MMM d').format(DateTime.now())
                                  : '${detail.dayName}, ${DateTime.tryParse(detail.dateStr) != null ? DateFormat('MMM d').format(DateTime.parse(detail.dateStr)) : detail.dateStr}',
                              style: GoogleFonts.inter(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF1C2B1E),
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              sessionTitle,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF5A6E5D),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isCompleted ? const Color(0xFFEAF5EE) : statusColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCompleted
                                ? const Color(0xFF235A42).withValues(alpha: 0.3)
                                : statusColor.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(statusIcon, color: statusColor, size: 14),
                            const SizedBox(width: 5),
                            Text(
                              statusText,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // If Completed: Show 3 Metric Summary Cards
                  if (isCompleted) ...[
                    Row(
                      children: [
                        _buildSummaryStatCard(
                          icon: Icons.repeat_rounded,
                          label: isArabic ? 'إجمالي العدّات' : 'Total Reps',
                          value: '$totalRepsCompleted Reps',
                        ),
                        const SizedBox(width: 8),
                        _buildSummaryStatCard(
                          icon: Icons.checklist_rounded,
                          label: isArabic ? 'المجموعات' : 'Sets Completed',
                          value: '$totalSetsCompleted Sets',
                        ),
                        const SizedBox(width: 8),
                        _buildSummaryStatCard(
                          icon: Icons.local_fire_department_rounded,
                          label: isArabic ? 'السعرات' : 'Est. Burn',
                          value: '~$estCalories kcal',
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Exercises Logged Breakdown
                    if (loggedExercisesSummary.isNotEmpty) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isArabic ? 'التمارين المنجزة' : 'EXERCISES TRAINED',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF7A8B7B),
                              letterSpacing: 0.6,
                            ),
                          ),
                          Text(
                            isArabic ? 'اضغط لتعديل العدّات ✏️' : 'Tap set to edit reps ✏️',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF235A42),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: loggedExercisesSummary.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final exData = loggedExercisesSummary[idx];
                            final name = exData['name']?.toString() ?? 'Exercise';
                            final muscle = exData['muscle']?.toString() ?? '';
                            final rawSets = exData['sets'];
                            final List<String> sets = rawSets is List
                                ? rawSets.map((s) => s.toString()).toList()
                                : <String>[];

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7FAF8),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE2EBE4), width: 1),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          width: 36,
                                          height: 36,
                                          margin: const EdgeInsets.only(right: 10),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F6F2),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFFDDE6DF)),
                                          ),
                                          child: CachedNetworkImage(
                                            imageUrl: ExerciseMediaService.getThumbnailUrl(name) ?? '',
                                            fit: BoxFit.cover,
                                            placeholder: (c, u) => const Center(
                                              child: SizedBox(
                                                width: 12,
                                                height: 12,
                                                child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF235A42)),
                                              ),
                                            ),
                                            errorWidget: (c, u, e) => const Center(
                                              child: Icon(Icons.fitness_center_rounded, color: Color(0xFF3B7A5E), size: 18),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          name,
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF1C2B1E),
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () {
                                          _showEditExerciseAllSetsDialog(
                                            modalContext: modalCtx,
                                            setModalState: setModalState,
                                            dateStr: detail.dateStr,
                                            exerciseName: name,
                                            loggedExercisesSummary: loggedExercisesSummary,
                                            exIdx: idx,
                                            onSaved: recalculateAndPersist,
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                          margin: const EdgeInsets.only(right: 6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEAF5EE),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: const Color(0xFFD3E4D7)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.edit_outlined, size: 12, color: Color(0xFF235A42)),
                                              const SizedBox(width: 3),
                                              Text(
                                                isArabic ? 'تعديل' : 'Edit Reps',
                                                style: GoogleFonts.inter(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: const Color(0xFF235A42),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEAF5EE),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          muscle.toUpperCase(),
                                          style: GoogleFonts.inter(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: const Color(0xFF235A42),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: List.generate(sets.length, (sIdx) {
                                      return Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () {
                                            _showEditCompletedSetDialog(
                                              modalContext: modalCtx,
                                              setModalState: setModalState,
                                              dateStr: detail.dateStr,
                                              exerciseName: name,
                                              setIndex: sIdx,
                                              currentSetStr: sets[sIdx],
                                              loggedExercisesSummary: loggedExercisesSummary,
                                              exIdx: idx,
                                              onSaved: recalculateAndPersist,
                                            );
                                          },
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: const Color(0xFF235A42).withValues(alpha: 0.3), width: 1),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'S${sIdx + 1}: ${sets[sIdx]}',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: const Color(0xFF235A42),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                const Icon(Icons.edit_rounded, size: 10, color: Color(0xFF7A8B7B)),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // AI Coach Insight Card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF5EE),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF235A42).withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.auto_awesome_rounded, color: Color(0xFF235A42), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isArabic
                                  ? 'أداء ممتاز! حققت جميع مجموعات التدريب المخططة بنجاح.'
                                  : 'Outstanding performance! Full workout logged with excellent volume consistency.',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF235A42),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (isRest) ...[
                    // Rest Day UI
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2EBE4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.nightlight_round, color: Color(0xFF235A42), size: 20),
                              const SizedBox(width: 8),
                              Text(
                                isArabic ? 'بروتوكول الاستشفاء' : 'Recovery Protocol',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1C2B1E),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isArabic
                                ? 'أيام الراحة أساسية لبناء الألياف العضلية. ركز على النوم 8 ساعات وترطيب الجسم وشرب الماء.'
                                : 'Rest days are when muscles repair and grow stronger. Focus on 8 hours of sleep, drinking 2.5L+ water, and meeting your protein target.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              height: 1.45,
                              color: const Color(0xFF5A6E5D),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (detail.isToday && isSkipped) ...[
                    // Today's Skipped Session Banner
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF8EE),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFFD166).withOpacity(0.5)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.do_not_disturb_on_rounded, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isArabic ? 'جلسة اليوم متخطاة' : "Today's Session is Skipped",
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1E3A2B),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isArabic
                                      ? 'تم تحديد هذا اليوم كراحة مقصودة. يمكنك استئناف الجلسة أو استبدالها في أي وقت.'
                                      : 'Marked as an intentional rest day for recovery. You can resume or swap anytime.',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFF5A6E5D),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ] else if (detail.isToday) ...[
                    // Today's Ready Session UI
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF5EE),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF235A42).withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: const Color(0xFF235A42),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.fitness_center_rounded, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isArabic ? 'جلسة اليوم جاهزة للانطلاق' : "Today's Session is Ready",
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1C2B1E),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isArabic
                                      ? 'تم إعداد خطة التمارين ومجموعات التدريب. ابدأ تمرينك الآن!'
                                      : 'Target exercises and progression goals are loaded. Let\'s get to work!',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFF5A6E5D),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Planned Exercises List
                    if (_getEffectiveExercises().isNotEmpty) ...[
                      Text(
                        isArabic ? 'التمارين المخططة لليوم' : 'PLANNED EXERCISES',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF7A8B7B),
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _getEffectiveExercises().length.clamp(0, 5),
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final ex = _getEffectiveExercises()[idx];
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7FAF8),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE2EBE4), width: 1),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      margin: const EdgeInsets.only(right: 10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F6F2),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: const Color(0xFFDDE6DF)),
                                      ),
                                      child: CachedNetworkImage(
                                        imageUrl: ExerciseMediaService.getThumbnailUrl(ex.name) ?? '',
                                        fit: BoxFit.cover,
                                        placeholder: (c, u) => const Center(
                                          child: SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF235A42)),
                                          ),
                                        ),
                                        errorWidget: (c, u, e) => const Center(
                                          child: Icon(Icons.fitness_center_rounded, color: Color(0xFF3B7A5E), size: 18),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          ex.name,
                                          style: GoogleFonts.inter(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF1C2B1E),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isArabic ? '${ex.targetSets} مجموعات مستهدفة' : '${ex.targetSets} target sets',
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: const Color(0xFF5A6E5D),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEAF5EE),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      ex.muscleGroup.toUpperCase(),
                                      style: GoogleFonts.inter(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF235A42),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ] else ...[
                    // Scheduled Upcoming Day UI
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7FAF8),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2EBE4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.calendar_today_rounded, color: Color(0xFF235A42), size: 18),
                              const SizedBox(width: 8),
                              Text(
                                isArabic ? 'خطة هذا اليوم' : 'Scheduled Plan',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1C2B1E),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isArabic
                                ? 'جلسة تدريب مجدولة بحسب خطتك الأسبوعية. حافظ على استعدادك وطاقتك!'
                                : 'Training session scheduled according to your weekly routine split. Prepare your fuel and mindset!',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              height: 1.45,
                              color: const Color(0xFF5A6E5D),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Action Buttons
                  if (detail.isToday && isSkipped) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showSwapSessionSheet(isArabic);
                        },
                        icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                        label: Text(
                          isArabic ? 'تغيير أو استئناف الجلسة' : 'Change or Resume Session',
                          style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF235A42),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 40,
                      child: TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          isArabic ? 'إغلاق' : 'Close',
                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: const Color(0xFF5A6E5D)),
                        ),
                      ),
                    ),
                  ] else if (detail.isToday && !isCompleted && !isRest) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _startWorkout();
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 22),
                        label: Text(
                          isArabic ? 'ابدأ جلسة التمرين الآن' : 'Start Workout Session',
                          style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF235A42),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 40,
                      child: TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          isArabic ? 'إغلاق' : 'Close',
                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: const Color(0xFF5A6E5D)),
                        ),
                      ),
                    ),
                  ] else ...[
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF235A42),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(
                          isCompleted ? (isArabic ? 'إغلاق' : 'Close Summary') : (isArabic ? 'إغلاق' : 'Close'),
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSummaryStatCard({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF7FAF8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2EBE4), width: 1),
        ),
        child: Column(
          children: [
            Icon(icon, color: const Color(0xFF235A42), size: 18),
            const SizedBox(height: 4),
            Text(
              value,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1C2B1E),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF7A8B7B),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayCard(bool isArabic) {
    final routine = _activeRoutine!;
    final session = _currentSession;
    final workoutBlocState = context.watch<WorkoutBloc>().state;
    final hasActiveSession = workoutBlocState is WorkoutSessionActive;

    final todayLabel = session?.todayDayName
        ?? (() {
          final idx = DateTime.now().weekday - 1;
          final sched = routine.breakdown;
          return sched.isNotEmpty ? sched[idx % sched.length] : 'Training Day';
        })();

    final exercises = session?.exercises ?? [];
    final isRestDay = session?.isRestDay ?? exercises.isEmpty;
    final isSkipped = session?.isSkipped ?? false;
    final visibleCount = _showAllExercises ? exercises.length : (exercises.length > 2 ? 2 : exercises.length);
    final remainingCount = exercises.length - 2;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeIn,
      switchOutCurve: Curves.easeOut,
      child: KeyedSubtree(
        key: ValueKey('${routine.splitType}_${todayLabel}_${exercises.length}_${isSkipped}_$hasActiveSession'),
        child: Stack(
          children: [
            Column(
              children: [
                if (hasActiveSession)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(() => _state = WorkoutHubState.activeWorkout),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: _C.cyan.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _C.cyan.withValues(alpha: 0.4), width: 1.2),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _C.cyan.withValues(alpha: 0.18),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.fitness_center_rounded, color: _C.cyan, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isArabic ? 'تمرين قيد التقدّم 🏋️‍♂️' : 'ACTIVE WORKOUT IN PROGRESS 🏋️‍♂️',
                                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: _C.cyan, letterSpacing: 0.5),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isArabic
                                          ? 'اضغط هنا لمتابعة الجلسة أو إنهائها وحفظها.'
                                          : 'Tap here to resume or finish & save your workout.',
                                      style: GoogleFonts.inter(fontSize: 12, color: _C.textPri, fontWeight: FontWeight.w500),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _C.cyan,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  isArabic ? 'متابعة' : 'Resume',
                                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (isSkipped)
                  Container(
                    decoration: BoxDecoration(
                      color: _C.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: _C.amber.withValues(alpha: 0.4), width: 1.2),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: _C.amber.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: _C.amber.withValues(alpha: 0.3), width: 1),
                              ),
                              child: Text(
                                isArabic ? 'تمرين متخطى' : 'SESSION SKIPPED',
                                style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: _C.amber),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _showSwapSessionSheet(isArabic),
                              icon: const Icon(Icons.swap_horiz_rounded, size: 16, color: _C.cyan),
                              label: Text(
                                isArabic ? 'تغيير' : 'Swap Session',
                                style: GoogleFonts.inter(fontSize: 12, color: _C.cyan, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const Icon(Icons.do_not_disturb_on_rounded, color: _C.amber, size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isArabic
                                    ? 'تمت إضافة هذا اليوم كراحة إضافية. سيتواصل جدول تمرينك كالمعتاد غداً.'
                                    : 'You marked today as skipped for extra recovery. Regular split resumes tomorrow.',
                                style: GoogleFonts.inter(fontSize: 13, color: _C.textSec, height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: context.auraTheme.card,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000), // 0 4px 14px rgba(0,0,0,0.2)
                          blurRadius: 14,
                          offset: Offset(0, 4),
                        ),
                      ],
                      border: Border.all(color: context.auraTheme.border, width: 1.2),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Badge + Swap Button Header
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: (session?.isTodayCompleted == true && !hasActiveSession)
                                    ? _C.success.withValues(alpha: 0.15)
                                    : _C.cyan.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: (session?.isTodayCompleted == true && !hasActiveSession)
                                      ? _C.success.withValues(alpha: 0.4)
                                      : _C.cyan.withValues(alpha: 0.3),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                (session?.isTodayCompleted == true && !hasActiveSession)
                                    ? (isArabic ? 'تمرين اليوم مكتمل 🎉' : 'TODAY COMPLETED 🎉')
                                    : (isArabic ? 'جلسة اليوم' : "TODAY'S SESSION"),
                                style: GoogleFonts.inter(
                                    fontSize: 10, fontWeight: FontWeight.w800,
                                    color: (session?.isTodayCompleted == true && !hasActiveSession) ? _C.success : _C.cyan,
                                    letterSpacing: 0.8),
                              ),
                            ),
                            _AnimatedPressable(
                              onTap: () => _showSwapSessionSheet(isArabic),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _C.cyan.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: _C.cyan.withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.swap_horiz_rounded, size: 14, color: _C.cyan),
                                    const SizedBox(width: 4),
                                    Text(
                                      isArabic ? 'تغيير' : 'Swap Session',
                                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: _C.cyan),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                      // Routine name + today label
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.bolt_rounded, color: context.auraTheme.primary, size: 18),
                              const SizedBox(width: 6),
                              Text(
                                routine.name,
                                style: GoogleFonts.inter(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: context.auraTheme.textPrimary,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (session?.isTodayCompleted == true && !hasActiveSession)
                                ? '$todayLabel (${isArabic ? "التمرين القادم" : "Next Session"})'
                                : todayLabel,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: context.auraTheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Divider(color: context.auraTheme.border, height: 1),
                      const SizedBox(height: 14),

                      // ── Exercise List ──────────────────────────────
                      if (isRestDay)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(children: [
                            const Icon(Icons.hotel_rounded, color: _C.textMut, size: 16),
                            const SizedBox(width: 8),
                            Text(
                              isArabic ? 'يوم راحة — استرح واستعد' : 'Rest Day — Recover & recharge',
                              style: GoogleFonts.inter(fontSize: 13, color: _C.textMut),
                            ),
                          ]),
                        )
                      else
                        ...[
                          ...List.generate(visibleCount, (i) {
                            return WorkoutExerciseRow(
                              key: ValueKey(exercises[i].id ?? exercises[i].name),
                              exercise: exercises[i],
                              index: i,
                              isFirst: i == 0,
                              dio: _dio,
                              isArabic: isArabic,
                              onSessionUpdated: (updatedSession) {
                                setState(() {
                                  _currentSession = updatedSession;
                                });
                              },
                            );
                          }),
                          if (exercises.length > 2) ...[
                            const SizedBox(height: 4),
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _showAllExercises = !_showAllExercises;
                                });
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      _showAllExercises
                                          ? (isArabic ? 'إخفاء التمارين' : 'Show less')
                                          : (isArabic ? '+ $remainingCount تمارين إضافية' : '+ $remainingCount more exercises'),
                                      style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: _C.cyan),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      _showAllExercises ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                      color: _C.cyan,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],

                        const SizedBox(height: 16),
                        Divider(color: _C.border, height: 1),
                        const SizedBox(height: 14),

                        // Start / Finish Workout CTA
                        _AnimatedPressable(
                          onTap: isRestDay
                              ? null
                              : (hasActiveSession
                                  ? () => setState(() => _state = WorkoutHubState.activeWorkout)
                                  : _startWorkout),
                          child: AppButton.primary(
                            onPressed: isRestDay
                                ? null
                                : (hasActiveSession
                                    ? () => setState(() => _state = WorkoutHubState.activeWorkout)
                                    : _startWorkout),
                            icon: isRestDay
                                ? Icons.hotel_rounded
                                : (hasActiveSession ? Icons.play_arrow_rounded : Icons.play_arrow_rounded),
                            label: isRestDay
                                ? (isArabic ? 'يوم راحة' : 'Rest Day')
                                : (hasActiveSession
                                    ? (isArabic ? 'متابعة التمرين الجاري ⚡' : 'Resume Workout ⚡')
                                    : (isArabic ? 'ابدأ التمرين الآن' : 'Start Workout')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_isRefreshingInPlace)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: const LinearProgressIndicator(
                      minHeight: 2.5,
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(_C.cyan),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

  Widget _buildPerformanceBadge(bool isArabic) {
    final theme = context.auraTheme;
    // Contextually reads from the FIRST exercise in today's session
    final top = _currentSession?.topHistoricalSet;
    final label = top?.displayLabel ?? '— No data yet';
    final delta = top?.progressionDelta ?? '';
    final hasData = top != null && top.weight > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: theme.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.border, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 30, height: 30,
            decoration: BoxDecoration(
              color: theme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.bolt_rounded, color: theme.primary, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                isArabic ? 'أفضل أداء الأسبوع الماضي' : 'Last week top performance',
                style: GoogleFonts.inter(fontSize: 11, color: theme.textSecondary),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: GoogleFonts.inter(
                    fontSize: 13, fontWeight: FontWeight.w700, color: theme.textPrimary),
              ),
            ]),
          ),
          if (hasData && delta.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _C.success.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '↑ $delta',
                style: GoogleFonts.inter(
                    fontSize: 11, fontWeight: FontWeight.w700, color: _C.success),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWeeklyCalendar(bool isArabic) {
    final theme = context.auraTheme;
    final weekDayLabels = isArabic
        ? const ['إث', 'ثل', 'أر', 'خم', 'جم', 'سب', 'أح']
        : const ['M', 'Tu', 'W', 'Th', 'F', 'Sa', 'Su'];
    final todayIndex = DateTime.now().weekday - 1;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (i) {
        final detail = i < _weekScheduleDetails.length ? _weekScheduleDetails[i] : null;
        final label = weekDayLabels[i];

        final isCompleted = detail?.isCompleted ?? (i < _completedDaysThisWeek.length ? _completedDaysThisWeek[i] : false);
        final isRest      = !isCompleted && (detail?.isRest ?? detail?.isSkipped ?? false);
        final isToday     = detail?.isToday ?? (i == todayIndex);

        return GestureDetector(
          onTap: () {
            if (detail != null) {
              final effectiveDetail = isToday
                  ? detail.copyWith(
                      isCompleted: isCompleted,
                      isToday: true,
                      dateStr: DateFormat('yyyy-MM-dd').format(DateTime.now()),
                      dayType: _currentSession?.todayDayName ?? detail.dayType,
                    )
                  : detail.copyWith(isCompleted: isCompleted, isToday: false);
              _showDayDetailSheet(effectiveDetail, isArabic);
            }
          },
          behavior: HitTestBehavior.opaque,
          child: Column(children: [
            Text(label,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                  color: isToday ? theme.primary : theme.textSecondary,
                )),
            const SizedBox(height: 6),
            _buildDayCircleWidget(
              isCompleted: isCompleted,
              isToday: isToday,
              isRest: isRest,
            ),
          ]),
        );
      }),
    );
  }



  Future<void> _showWeeklyRecapSheet(bool isArabic) async {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: _C.bg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.all(24),
          child: FutureBuilder(
            future: _dio.get('/workouts/weekly-recap'),
            builder: (context, AsyncSnapshot<Response> snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 200,
                  child: Center(
                    child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation<Color>(_C.cyan)),
                  ),
                );
              }

              if (snapshot.hasError || !snapshot.hasData) {
                return SizedBox(
                  height: 180,
                  child: Center(
                    child: Text(
                      isArabic ? 'فشل تحميل الملخص الأسبوعي' : 'Failed to load weekly recap',
                      style: GoogleFonts.inter(color: _C.textMut),
                    ),
                  ),
                );
              }

              final data = snapshot.data!.data['data'];
              final recapNote = data['recapNote'] as String? ?? '';
              final completed = data['completedDaysCount'] as int? ?? 0;
              final streak = data['streakDays'] as int? ?? 0;
              final prs = (data['prsAchieved'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [];

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: _C.cyan.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.auto_awesome_rounded, color: _C.cyan, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            isArabic ? 'الملخص الأسبوعي بالذكاء الاصطناعي' : 'Weekly AI Recap',
                            style: GoogleFonts.inter(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: _C.textPri,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, color: _C.textMut, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _buildRecapStatBadge(
                        label: isArabic ? 'مكتمل' : 'Completed',
                        value: '$completed days',
                        color: _C.cyan,
                      ),
                      const SizedBox(width: 10),
                      _buildRecapStatBadge(
                        label: isArabic ? 'سلسلة' : 'Streak',
                        value: '$streak days',
                        color: Colors.orangeAccent,
                      ),
                      const SizedBox(width: 10),
                      _buildRecapStatBadge(
                        label: isArabic ? 'أرقام قياسية' : 'PRs',
                        value: '${prs.length}',
                        color: Colors.greenAccent,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _C.cardElev,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _C.border, width: 1),
                    ),
                    child: Text(
                      recapNote,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: _C.textPri,
                        height: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _C.cyan,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(
                        isArabic ? 'حسناً' : 'Got it',
                        style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildRecapStatBadge({required String label, required String value, required Color color}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: _C.textMut),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
      ),
    );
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
  final VoidCallback onRoutineUpdated; // called after a change_plan or setup_routine is confirmed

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
                  : "Hi! I'm your AI Coach 💪 Let's set up your personalized workout plan. How many days a week do you want to train — 3, 4, 5, or 6?",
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
      _messages.add(const CoachChatMessage(text: '', isUser: false, isTyping: true));
      _isInterpreting = true;
    });
    _scrollToBottom();

    try {
      final resp = await widget.dio.post('/workouts/session/interpret', data: {'message': msg});
      AnalyticsService.instance.coachMessageSent();
      final remaining = int.tryParse(resp.headers.value('x-coach-remaining') ?? '');
      if (mounted) setState(() => _coachRemaining = remaining);
      final data = resp.data['data'];
      final intent = data?['intent'] as String? ?? 'unrecognized';
      final actionExecuted = data?['actionExecuted'] as bool? ?? false;
      final confirmationMsg = data?['confirmationMessage'] as String? ?? 'Session updated.';
      final updatedSessionJson = data?['currentSession'];

      if (updatedSessionJson != null) {
        final session = CurrentSession.fromJson(updatedSessionJson as Map<String, dynamic>);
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
      if (mounted) {
        final isPremiumRequired = e is DioException &&
            (e.response?.statusCode == 403 ||
                (e.response?.data is Map &&
                    (e.response?.data['code'] == 'PREMIUM_REQUIRED' ||
                        (e.response?.data['error'] as String? ?? '').contains('Premium'))));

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
                    : (serverMsg ?? "You've used today's free AI Coach messages. Upgrade to Premium for an unlimited AI coach!"))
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
          PurchaseService.instance.presentPaywall(context, trigger: 'coach_limit');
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
          border: Border.all(color: const Color(0xFFE2EBE4), width: 1.2),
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
                    decoration: const BoxDecoration(
                      color: Color(0xFFDCEEE3),
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Icon(Icons.auto_awesome_rounded, color: Color(0xFF235A42), size: 18),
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
                            color: const Color(0xFF235A42),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          coachNote,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFF1C2B1E),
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
                color: const Color(0xFFF1F6F2),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFD3E4D7), width: 1.2),
              ),
              child: Row(
                children: [
                  const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF6B7C6E), size: 16),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      readOnly: !isPremium && _coachRemaining == 0,
                      onTap: !isPremium && _coachRemaining == 0
                          ? () {
                              AnalyticsService.instance.coachLimitHit();
                              PurchaseService.instance.presentPaywall(context, trigger: 'coach_limit');
                            }
                          : null,
                      enabled: !_isInterpreting,
                      style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF1C2B1E)),
                      decoration: InputDecoration(
                        hintText: isArabic
                            ? 'اسأل مدربك أي شيء...'
                            : (!isPremium && _coachRemaining != null
                                ? (_coachRemaining == 0
                                    ? 'Free messages used today. Tap to upgrade'
                                    : 'Ask your coach ($_coachRemaining free left today)')
                                : 'Ask your coach anything'),
                        hintStyle: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF6B7C6E)),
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
                      decoration: const BoxDecoration(
                        color: Color(0xFF235A42),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: _isInterpreting
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 18),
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
            color: const Color(0xFF235A42),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(14),
              bottomLeft: Radius.circular(14),
              bottomRight: Radius.circular(2),
            ),
          ),
          child: Text(
            message.text,
            style: GoogleFonts.inter(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w500),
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
          color: message.isError ? const Color(0xFFFFF3F3) : const Color(0xFFEAF5EE),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomRight: Radius.circular(14),
            bottomLeft: Radius.circular(2),
          ),
          border: Border.all(
            color: message.isError ? const Color(0xFFEF9A9A) : const Color(0xFFD3E4D7),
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
                  message.isError ? Icons.error_outline_rounded : Icons.auto_awesome_rounded,
                  color: message.isError ? const Color(0xFFD32F2F) : const Color(0xFF235A42),
                  size: 13,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: message.isTyping
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isArabic ? 'المدرب يفكر...' : 'Coach is thinking...',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: const Color(0xFF6B7C6E),
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const SizedBox(
                              width: 10,
                              height: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF235A42)),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          message.text,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: message.isError ? const Color(0xFFC62828) : const Color(0xFF1E3A2B),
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
                    const Icon(Icons.refresh_rounded, size: 12, color: Color(0xFFD32F2F)),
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
        final resp = await widget.dio.get('/workouts/exercises/$exId/alternatives');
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
        final session = CurrentSession.fromJson(updatedSessionJson as Map<String, dynamic>);
        widget.onSessionUpdated(session);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.isArabic ? 'فشل تبديل التمرين' : 'Failed to swap exercise'),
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
                  width: 26, height: 26,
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
                        fontSize: 11, fontWeight: FontWeight.w800,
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
                                fontWeight: isFirst ? FontWeight.w700 : FontWeight.w600,
                                color: theme.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (ex.isPlateaued) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _C.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _C.amber.withValues(alpha: 0.4), width: 0.8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.show_chart_rounded, color: _C.amber, size: 10),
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
                        style: GoogleFonts.inter(fontSize: 10, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),

                // Sets badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.surfaceVariant,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '${ex.targetSets} sets',
                    style: GoogleFonts.inter(
                        fontSize: 10, fontWeight: FontWeight.w600, color: theme.textSecondary),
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
                      color: _C.cyan.withValues(alpha: _showAlternatives ? 0.25 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x4000BCD4), // 0 0 8px rgba(0,188,212,0.25)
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
                      const Icon(Icons.swap_horiz_rounded, color: _C.cyan, size: 14),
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
                        final altName = (alt is Map ? alt['name'] : alt.toString()) as String? ?? 'Alternative';
                        return InkWell(
                          onTap: _isSwapping ? null : () => _performSwap(altName),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _C.cyan.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _C.cyan.withValues(alpha: 0.3)),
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
                  const Icon(Icons.lightbulb_outline_rounded, color: _C.amber, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ex.coachNote ??
                          (ex.lastWeekWeight != null
                              ? 'Target matching ${ex.lastWeekWeight}kg × ${ex.lastWeekReps} reps.'
                              : 'First time on this exercise — start conservative and focus on form.'),
                      style: GoogleFonts.inter(fontSize: 12, color: _C.textSec, height: 1.4),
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
        boxShadow: [
          BoxShadow(color: Color(0x804CAF50), blurRadius: 10), // 0 0 10px rgba(76,175,80,0.5)
        ],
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
        color: const Color(0xFFFFF8EE),
        shape: BoxShape.circle,
        border: Border.all(
          color: const Color(0xFFD97706),
          width: isToday ? 2.5 : 1.2,
        ),
        boxShadow: isToday ? const [
          BoxShadow(color: Color(0x25D97706), blurRadius: 8),
        ] : null,
      ),
      child: const Center(
        child: Icon(Icons.do_not_disturb_on_rounded, color: Color(0xFFD97706), size: 13),
      ),
    );
  } else if (isToday) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: const Color(0xFFDCEEE3),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF235A42), width: 2.5),
        boxShadow: const [
          BoxShadow(color: Color(0x20235A42), blurRadius: 10),
        ],
      ),
    );
  } else if (isRest) {
    return CustomPaint(
      size: const Size(28, 28),
      painter: _DashedCirclePainter(color: const Color(0xFFD3E4D7), strokeWidth: 1.0),
    );
  } else {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFD3E4D7), width: 1.0),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// EXTRACTED COMPONENT 3: WeeklyCalendarRow (Isolated status dots)
// ══════════════════════════════════════════════════════════════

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
    const weekDayFullNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final todayIndex = DateTime.now().weekday - 1;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (i) {
        final label = weekDayLabels[i];
        final bool isCompleted = (i < completedDaysThisWeek.length && completedDaysThisWeek[i]) ||
            (i < weekScheduleDetails.length && weekScheduleDetails[i].isCompleted);
        final bool isToday = (i == todayIndex);
        final bool isDaySkipped = (isToday && isTodaySkipped) ||
            (i < weekScheduleDetails.length && weekScheduleDetails[i].isSkipped);

        final bool isFallbackRest = (i == 5 || i == 6);
        final dayDate = DateTime.now().subtract(Duration(days: todayIndex)).add(Duration(days: i));
        final dayDateStr = DateFormat('yyyy-MM-dd').format(dayDate);
        final detail = (i < weekScheduleDetails.length && weekScheduleDetails[i].dayName.isNotEmpty)
            ? weekScheduleDetails[i].copyWith(
                isCompleted: isCompleted,
                isToday: isToday,
                isSkipped: isDaySkipped,
                dateStr: dayDateStr,
                dayType: (isToday && todaySessionName != null && todaySessionName!.isNotEmpty)
                    ? todaySessionName!
                    : null,
              )
            : WeekDayDetail(
                dayName: weekDayFullNames[i],
                dateStr: dayDateStr,
                dayType: isCompleted ? 'Completed' : (isDaySkipped ? 'Skipped' : (isFallbackRest ? 'Rest' : (isToday ? (todaySessionName ?? 'Today') : 'Scheduled'))),
                isRest: isFallbackRest,
                isSkipped: isDaySkipped,
                isOverridden: false,
                isCompleted: isCompleted,
                isMissed: false,
                isFuture: i > todayIndex,
                isToday: isToday,
              );

        final isRest = !isCompleted && !isDaySkipped && (detail.isRest || detail.isSkipped);

        return GestureDetector(
          onTap: () => onDayTap(detail),
          behavior: HitTestBehavior.opaque,
          child: Column(children: [
            Text(label,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                  color: isToday
                      ? (isDaySkipped ? const Color(0xFFD97706) : const Color(0xFF235A42))
                      : const Color(0xFF7A8B7B),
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
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF7A8B7B),
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Workout Hub',
              style: GoogleFonts.inter(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1C2B1E),
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        if (streakDays > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3DC),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFFFD166).withOpacity(0.6), width: 1.2),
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
                    color: const Color(0xFFB07200),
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
              decoration: const BoxDecoration(
                color: Color(0xFF235A42),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x20235A42),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(
                  Icons.bolt_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WorkoutActiveSummaryBanner extends StatelessWidget {
  final String routineName;
  final String focusArea;
  final int exerciseCount;
  final List<bool> completedDays;
  final int targetDays;
  final VoidCallback onTap;
  final VoidCallback? onChangePlan;
  final bool isArabic;

  const _WorkoutActiveSummaryBanner({
    required this.routineName,
    required this.focusArea,
    required this.exerciseCount,
    required this.completedDays,
    this.targetDays = 5,
    required this.onTap,
    this.onChangePlan,
    this.isArabic = false,
  });

  @override
  Widget build(BuildContext context) {
    final doneCount = completedDays.where((d) => d).length;
    final totalCount = targetDays > 0 ? targetDays : 5;
    final progress = totalCount > 0 ? (doneCount / totalCount).clamp(0.0, 1.0) : 0.0;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFFDCEEE3),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Stack(
          children: [
            // Subtle decorative ring
            Positioned(
              right: -18,
              top: -18,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.5),
                    width: 16,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ACTIVE SUMMARY',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF4A6B56),
                                letterSpacing: 1.0,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(Icons.bolt_rounded, color: Color(0xFF235A42), size: 22),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    routineName,
                                    style: GoogleFonts.inter(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF1E3A2B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Today: $focusArea',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF235A42),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '$exerciseCount Exercises · 60 mins · Est. 450 kcal',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF3B5745),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Weekly progress arc
                      SizedBox(
                        width: 60,
                        height: 60,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 60,
                              height: 60,
                              child: CircularProgressIndicator(
                                value: progress,
                                strokeWidth: 5.5,
                                backgroundColor: Colors.white.withOpacity(0.5),
                                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF235A42)),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$doneCount/$totalCount',
                                  style: GoogleFonts.inter(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF1E3A2B),
                                  ),
                                ),
                                Text(
                                  'days',
                                  style: GoogleFonts.inter(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF4A6B56),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (onChangePlan != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      height: 1,
                      color: const Color(0xFF235A42).withOpacity(0.12),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: onChangePlan,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                        child: Row(
                          children: [
                            const Icon(Icons.tune_rounded, size: 14, color: Color(0xFF235A42)),
                            const SizedBox(width: 8),
                            Text(
                              isArabic ? 'تغيير أو تخصيص جدول التمرين' : 'Change or customize workout plan',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF235A42),
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              isArabic ? Icons.arrow_back_ios_new_rounded : Icons.arrow_forward_ios_rounded,
                              size: 12,
                              color: const Color(0xFF235A42),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showAIExerciseGuideModal(BuildContext context, String title, String targetSetsReps, bool isArabic) {
  final lower = title.toLowerCase();
  String muscleGroup = 'Chest & Triceps';
  String setupGuide = 'Lie flat on the bench, grip the bar slightly wider than shoulder-width, and retract your shoulder blades.';
  String executionGuide = 'Unrack the weight, lower it steadily to mid-chest while keeping elbows at a 45° angle, then explode upward.';
  String proTip = 'Maintain a solid arch with feet planted firmly. Focus on squeezing your chest at peak contraction.';

  if (lower.contains('pulldown') || lower.contains('lat pull')) {
    muscleGroup = 'Lats & Upper Back';
    setupGuide = 'Sit upright with thighs locked under the pad, grip the wide bar slightly wider than shoulder-width, and keep your chest lifted.';
    executionGuide = 'Pull the bar smoothly down toward your upper chest by driving your elbows down and back. Pause and squeeze your lats, then return slowly with full control.';
    proTip = 'Avoid swinging your torso backward. Focus on pulling through your elbows rather than your hands to maximize lat engagement.';
  } else if (lower.contains('pull up') || lower.contains('pullup') || lower.contains('chin up')) {
    muscleGroup = 'Lats, Upper Back & Biceps';
    setupGuide = 'Hang from the bar with an overhand grip slightly wider than shoulder-width, depress your shoulder blades, and brace your core.';
    executionGuide = 'Pull your chest toward the bar by driving elbows down toward your ribs, then lower yourself steadily to a full dead hang.';
    proTip = 'Avoid kipping or swinging your legs. Control the eccentric lowering phase for maximum back growth.';
  } else if (lower.contains('face pull') || lower.contains('rear delt')) {
    muscleGroup = 'Rear Delts & Upper Back';
    setupGuide = 'Set the cable pulley at upper-chest to eye level with a rope attachment, step back into a staggered stance, and grip with thumbs pointing back.';
    executionGuide = 'Pull the rope toward your forehead while flaring your elbows high and externally rotating your shoulders at peak contraction.';
    proTip = 'Keep the weight light and controlled—focus on squeezing your rear delts and upper back rather than leaning back.';
  } else if (lower.contains('row')) {
    muscleGroup = 'Mid-Back, Lats & Rhomboids';
    setupGuide = 'Maintain a neutral spine with chest proud and core braced. Grip the handle or bar firmly with shoulders pulled down away from your ears.';
    executionGuide = 'Drive your elbows straight back toward your hips, squeezing your shoulder blades together firmly before extending smoothly.';
    proTip = 'Avoid rounding your lower back or jerking the weight with momentum. Hold the peak squeeze for a full second.';
  } else if (lower.contains('incline')) {
    muscleGroup = 'Upper Chest & Front Delts';
    setupGuide = 'Set the bench angle to 30°, press your back firmly against the pad, and position dumbbells at upper chest level.';
    executionGuide = 'Drive dumbbells straight up toward the ceiling, keeping wrists neutral. Lower smoothly under full tension.';
    proTip = 'Do not set bench angle higher than 30° to prevent shifting load away from upper chest onto front shoulders.';
  } else if (lower.contains('overhead') || lower.contains('military')) {
    muscleGroup = 'Shoulders (Front & Side Delts)';
    setupGuide = 'Stand tall with core braced, hold dumbbells/barbell at collarbone height with elbows stacked under wrists.';
    executionGuide = 'Press vertically overhead until arms are fully extended. Lower with control back to shoulder level.';
    proTip = 'Brace glutes and abs tight to avoid arching lower back during heavy overhead pressing.';
  } else if (lower.contains('lateral') || lower.contains('delt')) {
    muscleGroup = 'Side Deltoids';
    setupGuide = 'Stand with slight forward lean, hold handles with neutral grip, lead slightly with your elbows.';
    executionGuide = 'Raise arms outward in a broad arc until parallel to floor. Pause briefly before lowering smoothly.';
    proTip = 'Avoid using momentum or shrugging shoulders. Treat it as a controlled lateral sweep.';
  } else if (lower.contains('fly') || lower.contains('crossover')) {
    muscleGroup = 'Inner Chest & Pectoralis Major';
    setupGuide = 'Set pulleys at chest height, step forward into a staggered stance, and keep a subtle bend in elbows.';
    executionGuide = 'Hug the handles together in front of your chest, squeezing hard at peak contraction.';
    proTip = 'Think about hugging a big tree trunk to maintain optimal elbow angle throughout the entire range.';
  } else if (lower.contains('squat') || lower.contains('leg press')) {
    muscleGroup = 'Quadriceps & Glutes';
    setupGuide = 'Position feet shoulder-width apart, keep chest lifted, and brace your core deeply.';
    executionGuide = 'Sit back and down between your hips until thighs are parallel. Press through full foot to drive up.';
    proTip = 'Ensure knees track in line with your toes throughout the entire movement.';
  } else if (lower.contains('deadlift') || lower.contains('rdl')) {
    muscleGroup = 'Hamstrings, Glutes & Lower Back';
    setupGuide = 'Stand hip-width apart, hinge at your hips while keeping spine flat and chest upright.';
    executionGuide = 'Lower bar down along your shins until feeling a stretch in hamstrings, then drive hips forward to stand.';
    proTip = 'Keep the bar close to your body at all times to protect lower back and maximize hamstring tension.';
  } else if (lower.contains('leg curl') || lower.contains('hamstring')) {
    muscleGroup = 'Hamstrings';
    setupGuide = 'Adjust the pad just above your heels and press your hips firmly into the bench throughout the set.';
    executionGuide = 'Curl the pad smoothly toward your glutes, pause at peak contraction, and lower slowly without letting the stack slam.';
    proTip = 'Keep your hips glued to the pad—lifting your hips shifts tension away from the hamstrings.';
  } else if (lower.contains('calf')) {
    muscleGroup = 'Calves (Gastrocnemius & Soleus)';
    setupGuide = 'Place the balls of your feet firmly on the platform edge with knees straight (or slightly bent) and core braced.';
    executionGuide = 'Lower heels into a full stretch at the bottom, then press high onto your toes and squeeze hard at the top.';
    proTip = 'Pause for 1–2 seconds at both the bottom stretch and top peak to eliminate Achilles tendon bounce.';
  } else if (lower.contains('pushdown') || lower.contains('tricep') || lower.contains('skull') || lower.contains('crusher')) {
    muscleGroup = 'Triceps';
    setupGuide = 'Pin your elbows tightly against your sides (or stacked over shoulders for skull crushers) with wrists neutral.';
    executionGuide = 'Extend your elbows smoothly to full lockout, squeezing the triceps hard before returning with control.';
    proTip = 'Do not let your elbows flare out or drift forward—pure elbow hinge keeps 100% tension on the triceps.';
  } else if (lower.contains('curl') || lower.contains('bicep')) {
    muscleGroup = 'Biceps & Forearms';
    setupGuide = 'Stand tall with elbows pinned at your sides, shoulders pulled back, and grip the bar or dumbbells firmly.';
    executionGuide = 'Curl the weight smoothly up toward your shoulders, squeeze the biceps at the top, and lower slowly under control.';
    proTip = 'Avoid swinging your torso or letting elbows travel forward. Control the lowering phase for 2–3 seconds.';
  } else if (lower.contains('crunch') || lower.contains('leg raise') || lower.contains('ab') || lower.contains('core')) {
    muscleGroup = 'Core & Abdominals';
    setupGuide = 'Brace your midsection, keep your lower back controlled, and avoid pulling on your neck.';
    executionGuide = 'Curl your ribcage toward your pelvis (or raise your legs with pelvic tilt), exhaling firmly at peak contraction.';
    proTip = 'Focus on spinal flexion rather than hip-flexor swinging to keep maximum tension on your abs.';
  }

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
      decoration: const BoxDecoration(
        color: Colors.white,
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
                color: const Color(0xFFD3E4D7),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFF235A42),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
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
                        color: const Color(0xFF1C2B1E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      targetSetsReps,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF235A42),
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
                      color: const Color(0xFFF7FAF8),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2EBE4)),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CachedNetworkImage(
                          imageUrl: gifUrl,
                          fit: BoxFit.contain,
                          placeholder: (c, u) => const Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Color(0xFF235A42),
                              ),
                            ),
                          ),
                          errorWidget: (c, u, e) => Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.fitness_center_rounded, color: Color(0xFF8A9C8D), size: 36),
                                const SizedBox(height: 6),
                                Text(
                                  isArabic ? 'عرض الحركة' : 'Demonstration',
                                  style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF8A9C8D)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C2B1E).withOpacity(0.7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.play_circle_filled_rounded, color: Colors.white, size: 12),
                                const SizedBox(width: 4),
                                Text(
                                  'FORM DEMO',
                                  style: GoogleFonts.inter(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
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
              color: const Color(0xFFEAF5EE),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFD3E4D7), width: 1),
            ),
            child: Row(
              children: [
                const Icon(Icons.track_changes_rounded, color: Color(0xFF235A42), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isArabic ? 'العضلة المستهدفة: $muscleGroup' : 'Primary Target: $muscleGroup',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1C2B1E),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isArabic ? '💡 دليل الأداء الفني' : '💡 Execution & Technique Guide',
            style: GoogleFonts.inter(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1C2B1E),
            ),
          ),
          const SizedBox(height: 10),
          _buildGuideStep('1', isArabic ? 'الإعداد والوضعية' : 'Setup & Position', setupGuide),
          const SizedBox(height: 10),
          _buildGuideStep('2', isArabic ? 'طريقة الحركة' : 'Movement Drive', executionGuide),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F8F5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2EBE4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.tips_and_updates_rounded, color: Color(0xFFFBBF24), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    proTip,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF2C4A36),
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF235A42),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 0,
              ),
              child: Text(
                isArabic ? 'تم، شكراً كوتش!' : 'Got it, Coach!',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildGuideStep(String step, String title, String body) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(
          color: Color(0xFF235A42),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            step,
            style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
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
              style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: const Color(0xFF1C2B1E)),
            ),
            const SizedBox(height: 3),
            Text(
              body,
              style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF5A6E5D), height: 1.4),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ExerciseTimelineTile extends StatelessWidget {
  final int index;
  final String title;
  final String targetSetsReps;
  final String? prBadgeText;
  final String? restTime;
  final String? emoji;
  final bool isLast;
  final bool isCurrent;
  final bool isCompleted;
  final VoidCallback onTap;

  const _ExerciseTimelineTile({
    super.key,
    required this.index,
    required this.title,
    required this.targetSetsReps,
    this.prBadgeText,
    this.restTime,
    this.emoji,
    required this.isLast,
    this.isCurrent = false,
    this.isCompleted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!isLast)
                  Positioned(
                    top: 24,
                    bottom: 0,
                    left: 15,
                    child: Container(
                      width: 2,
                      color: const Color(0xFFE2EBE4),
                    ),
                  ),
                Positioned(
                  top: 20,
                  left: 6,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? const Color(0xFF235A42)
                          : (isCurrent ? const Color(0xFF235A42) : const Color(0xFFF1F6F2)),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (isCompleted || isCurrent)
                            ? const Color(0xFF235A42)
                            : const Color(0xFFD3E4D7),
                        width: 2,
                      ),
                      boxShadow: isCurrent
                          ? [
                              BoxShadow(
                                color: const Color(0xFF235A42).withOpacity(0.35),
                                blurRadius: 6,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Center(
                      child: isCompleted
                          ? const Icon(Icons.check_rounded, color: Colors.white, size: 12)
                          : Text(
                              '${index + 1}',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: isCurrent ? Colors.white : const Color(0xFF5A6E5D),
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? const Color(0xFFF4FAF6)
                          : (isCurrent ? Colors.white : Colors.white),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isCurrent
                            ? const Color(0xFF235A42)
                            : (isCompleted
                                ? const Color(0xFF235A42).withOpacity(0.35)
                                : const Color(0xFFE2EBE4)),
                        width: isCurrent ? 1.6 : 1.0,
                      ),
                      boxShadow: isCurrent
                          ? [
                              BoxShadow(
                                color: const Color(0xFF235A42).withOpacity(0.12),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : const [
                              BoxShadow(
                                color: Color(0x0A000000),
                                blurRadius: 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            width: 44,
                            height: 44,
                            margin: const EdgeInsets.only(right: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F6F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFE2EBE4)),
                            ),
                            child: CachedNetworkImage(
                              imageUrl: ExerciseMediaService.getThumbnailUrl(title) ?? '',
                              fit: BoxFit.cover,
                              placeholder: (ctx, url) => const Center(
                                child: SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 1.8, color: Color(0xFF235A42)),
                                ),
                              ),
                              errorWidget: (ctx, url, err) => const Center(
                                child: Icon(Icons.fitness_center_rounded, color: Color(0xFF3B7A5E), size: 20),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF1C2B1E),
                                      ),
                                    ),
                                  ),
                                  if (isCurrent) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF235A42),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'ACTIVE',
                                        style: GoogleFonts.inter(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ] else if (isCompleted) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEAF5EE),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '✓ DONE',
                                        style: GoogleFonts.inter(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF235A42),
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  if (restTime != null) ...[
                                    const Icon(Icons.timer_outlined, size: 12, color: Color(0xFF7A8B7B)),
                                    const SizedBox(width: 3),
                                    Text(
                                      restTime!,
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF7A8B7B),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                targetSetsReps,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF6B7C6E),
                                ),
                              ),
                              if (prBadgeText != null) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEAF5EE),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    prBadgeText!,
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF1E3A2B),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          isCurrent ? Icons.fitness_center_rounded : Icons.chevron_right_rounded,
                          color: isCurrent ? const Color(0xFF235A42) : const Color(0xFFB0C0B4),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutQuickActionCard extends StatelessWidget {
  final VoidCallback onTap;
  const _WorkoutQuickActionCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    const Color brandPrimary = Color(0xFF235A42);
    const Color titleColor = Color(0xFF1E3A2B);
    const Color subtitleColor = Color(0xFF5A6E5D);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: brandPrimary.withOpacity(0.08),
        highlightColor: brandPrimary.withOpacity(0.04),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF5EE).withOpacity(0.65),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: brandPrimary.withOpacity(0.18),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: brandPrimary.withOpacity(0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: brandPrimary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: brandPrimary.withOpacity(0.24),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start Workout Session',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap to begin live tracking & set logging',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: subtitleColor,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: brandPrimary.withOpacity(0.08),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    color: brandPrimary,
                    size: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
