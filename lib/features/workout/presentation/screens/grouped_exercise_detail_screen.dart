import 'dart:async';
import 'dart:convert';

import 'package:body_calendar/core/theme/app_colors.dart';
import 'package:body_calendar/core/widgets/casual_texture.dart';
import 'package:body_calendar/core/widgets/horizontal_dial_picker.dart';
import 'package:body_calendar/core/widgets/ios_widgets.dart';
import 'package:body_calendar/features/cloud_sync/data/services/cloud_sync_service.dart';
import 'package:body_calendar/features/timer/bloc/timer_bloc.dart';
import 'package:body_calendar/features/timer/presentation/rest_timer_cue_player.dart';
import 'package:body_calendar/features/workout/domain/models/exercise.dart';
import 'package:body_calendar/features/workout/domain/models/exercise_set.dart';
import 'package:body_calendar/features/workout/domain/models/workout_group_type.dart';
import 'package:body_calendar/features/workout/domain/models/workout_record.dart';
import 'package:body_calendar/features/workout/domain/repositories/exercise_repository.dart';
import 'package:body_calendar/features/workout/presentation/screens/group_statistics_screen.dart';
import 'package:body_calendar/features/workout/presentation/widgets/exercise_statistics_popup.dart';
import 'package:body_calendar/features/workout/presentation/workout_group_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

Color _detailSuccessColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFAFC2AA)
        : const Color(0xFF3F694A);
Color _detailAccent(BuildContext context) =>
    Theme.of(context).colorScheme.primary;
Color _detailAction(BuildContext context) => context.appAction;
Color _detailOnAccent(BuildContext context) =>
    Theme.of(context).colorScheme.onPrimary;
Color _detailBorderColor(BuildContext context) =>
    Theme.of(context).colorScheme.outlineVariant;
Color _detailSurface(BuildContext context) =>
    Theme.of(context).colorScheme.surface;
Color _detailSoftSurface(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerHighest;
Color _detailDangerColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFE4A59B)
        : const Color(0xFF984E43);

class GroupedExerciseDetailScreen extends StatefulWidget {
  final List<WorkoutRecord> workouts;
  final DateTime selectedDate;
  final int recordDay;

  const GroupedExerciseDetailScreen({
    super.key,
    required this.workouts,
    required this.selectedDate,
    required this.recordDay,
  });

  static String timerOwnerId({
    required String groupId,
    required DateTime selectedDate,
    required int roundIndex,
  }) {
    final date = DateFormat('yyyy-MM-dd').format(selectedDate);
    return 'group:$groupId:$date:round:$roundIndex';
  }

  @override
  State<GroupedExerciseDetailScreen> createState() =>
      _GroupedExerciseDetailScreenState();
}

class _GroupedExerciseDetailScreenState
    extends State<GroupedExerciseDetailScreen> {
  late final ExerciseRepository _exerciseRepository;
  late SharedPreferences _prefs;
  late final List<WorkoutRecord> _workouts;
  final Map<String, Exercise?> _exerciseByName = {};
  final Map<String, List<ExerciseSet>> _setsByExerciseName = {};
  bool _isLoading = true;
  final double _weightStep = 5.0;
  final int _repStep = 1;
  final RestTimerCuePlayer _restTimerCuePlayer = RestTimerCuePlayer();
  final Set<int> _automaticExpandedRounds = {};
  final Map<int, bool> _manualRoundExpansion = {};
  int? _lastCurrentRoundIndex;
  int? _lastActiveTimerRoundIndex;

  @override
  void initState() {
    super.initState();
    _exerciseRepository = GetIt.I<ExerciseRepository>();
    unawaited(_restTimerCuePlayer.configure());
    _workouts = [...widget.workouts]
      ..sort((a, b) => (a.groupOrder ?? 0).compareTo(b.groupOrder ?? 0));
    _initialize();
  }

  @override
  void dispose() {
    unawaited(_restTimerCuePlayer.dispose());
    super.dispose();
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    await _checkAndSetFirstRecordDate();
    if (!mounted) return;
    for (final workout in _workouts) {
      _exerciseByName[workout.name] =
          await _exerciseRepository.getExerciseByName(workout.name);
      if (!mounted) return;
      await _seedSetsFromSingleHistoryIfNeeded(workout);
      if (!mounted) return;
      _setsByExerciseName[workout.name] = _loadSets(workout.name);
    }

    final maxCount = _resolvedRoundCount();
    _ensureRoundCount(maxCount == 0 ? 1 : maxCount, persist: false);

    if (mounted) {
      _syncRoundExpansion(
        context.read<TimerBloc>(),
        context.read<TimerBloc>().state,
        force: true,
        notify: false,
      );
      setState(() {
        _isLoading = false;
      });
    }
  }

  List<ExerciseSet> _loadSets(String exerciseName) {
    final setsJson = _prefs.getStringList(_storageKey(exerciseName)) ?? [];
    return setsJson
        .map((json) => ExerciseSet.fromJson(jsonDecode(json)))
        .toList();
  }

  Future<void> _seedSetsFromSingleHistoryIfNeeded(WorkoutRecord workout) async {
    final key = _storageKey(workout.name);
    final existingToday = _prefs.getStringList(key);
    if (existingToday != null && existingToday.isNotEmpty) return;

    final copied = await _loadLatestSingleSets(workout.name);
    final seededSets = copied.isNotEmpty
        ? copied
            .map(
              (set) => ExerciseSet(
                weight: set.weight,
                reps: set.reps,
                restTime: set.restTime,
                bodyWeight: set.bodyWeight,
                assistedWeight: set.assistedWeight,
                isLbs: set.isLbs,
                isCompleted: false,
              ),
            )
            .toList()
        : List.generate(
            workout.sets.clamp(1, 20),
            (_) => ExerciseSet(
              weight: workout.weight,
              reps: 12,
              restTime: const Duration(minutes: 1),
              bodyWeight: _exerciseByName[workout.name]?.isAssisted == true
                  ? 70.0
                  : null,
              assistedWeight: _exerciseByName[workout.name]?.isAssisted == true
                  ? 0.0
                  : null,
            ),
          );

    await _prefs.setStringList(
      key,
      seededSets.map((set) => jsonEncode(set.toJson())).toList(),
    );
    await _updateRecordedDates(workout.name, seededSets);
  }

  Future<List<ExerciseSet>> _loadLatestSingleSets(String exerciseName) async {
    final keys = _prefs
        .getKeys()
        .where((k) => k.startsWith('workouts_'))
        .toList()
      ..sort();
    final todayStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);

    for (final key in keys.reversed) {
      final dateStr = key.replaceFirst('workouts_', '');
      if (dateStr == todayStr) continue;

      final workoutsJson = _prefs.getStringList(key) ?? const <String>[];
      final hasSingleWorkout = workoutsJson.any((raw) {
        try {
          final workoutJson = Map<String, dynamic>.from(jsonDecode(raw));
          final sameName = workoutJson['name']?.toString() == exerciseName;
          final groupId = workoutJson['groupId']?.toString();
          return sameName && (groupId == null || groupId.isEmpty);
        } catch (_) {
          return false;
        }
      });
      if (!hasSingleWorkout) continue;

      final setsJson =
          _prefs.getStringList('exercise_sets_${exerciseName}_$dateStr') ??
              const <String>[];
      final sets = setsJson
          .map((raw) {
            try {
              return ExerciseSet.fromJson(jsonDecode(raw));
            } catch (_) {
              return null;
            }
          })
          .whereType<ExerciseSet>()
          .toList();
      if (sets.isNotEmpty) {
        return sets;
      }
    }

    return const <ExerciseSet>[];
  }

  Future<void> _checkAndSetFirstRecordDate() async {
    const key = 'first_record_date';
    if (_prefs.containsKey(key)) return;
    final todayStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    await _prefs.setString(key, todayStr);
  }

  String _storageKey(String exerciseName) {
    final dateStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    return 'exercise_sets_${exerciseName}_$dateStr';
  }

  int _resolvedRoundCount() {
    var count = 0;
    for (final workout in _workouts) {
      count = count < (_setsByExerciseName[workout.name]?.length ?? 0)
          ? (_setsByExerciseName[workout.name]?.length ?? 0)
          : count;
    }
    return count;
  }

  ExerciseSet _buildDefaultSet(WorkoutRecord workout) {
    final exercise = _exerciseByName[workout.name];
    final existing = _setsByExerciseName[workout.name];
    final last = existing != null && existing.isNotEmpty ? existing.last : null;

    return ExerciseSet(
      weight: last?.weight ?? workout.weight,
      reps: last?.reps ?? 12,
      restTime: last?.restTime ?? const Duration(minutes: 1),
      bodyWeight:
          last?.bodyWeight ?? (exercise?.isAssisted == true ? 70.0 : null),
      assistedWeight:
          last?.assistedWeight ?? (exercise?.isAssisted == true ? 0.0 : null),
      isLbs: last?.isLbs ?? false,
    );
  }

  void _ensureRoundCount(int count, {bool persist = true}) {
    var changed = false;
    for (final workout in _workouts) {
      final sets = _setsByExerciseName.putIfAbsent(workout.name, () => []);
      while (sets.length < count) {
        sets.add(_buildDefaultSet(workout));
        changed = true;
      }
    }
    if (changed && persist) {
      unawaited(_persistAllSets());
    }
  }

  Future<void> _persistAllSets({bool triggerSync = false}) async {
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name] ?? [];
      await _prefs.setStringList(
        _storageKey(workout.name),
        sets.map((set) => jsonEncode(set.toJson())).toList(),
      );
      await _updateRecordedDates(workout.name, sets);
    }
    if (triggerSync) {
      await GetIt.I<CloudSyncService>().notifyLocalChange();
    }
    if (mounted) setState(() {});
  }

  Future<void> _updateRecordedDates(
      String exerciseName, List<ExerciseSet> sets) async {
    final key = 'recorded_dates_$exerciseName';
    final todayStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    final recordedDates = _prefs.getStringList(key) ?? [];
    recordedDates.removeWhere((value) => value.isEmpty);
    if (sets.isNotEmpty) {
      if (!recordedDates.contains(todayStr)) {
        recordedDates.add(todayStr);
      }
    } else {
      recordedDates.remove(todayStr);
    }
    await _prefs.setStringList(key, recordedDates.toSet().toList()..sort());
  }

  int get _currentRoundIndex {
    return _firstIncompleteRoundIndex ??
        (_resolvedRoundCount() == 0 ? 0 : _resolvedRoundCount() - 1);
  }

  int? get _firstIncompleteRoundIndex {
    final rounds = _resolvedRoundCount();
    for (var i = 0; i < rounds; i++) {
      if (!_isRoundFullyCompleted(i)) {
        return i;
      }
    }
    return null;
  }

  int? _activeOwnedTimerRound(TimerBloc bloc, TimerState state) {
    if (state is! TimerRunInProgress && state is! TimerRunPause) return null;
    for (var i = 0; i < _resolvedRoundCount(); i++) {
      if (bloc.ownerId == _roundTimerOwnerId(i)) return i;
    }
    return null;
  }

  bool _isRoundExpanded(int roundIndex) {
    return _manualRoundExpansion[roundIndex] ??
        _automaticExpandedRounds.contains(roundIndex);
  }

  void _syncRoundExpansion(
    TimerBloc bloc,
    TimerState state, {
    bool force = false,
    bool notify = true,
    bool preserveManualExpansion = false,
  }) {
    final currentRound = _firstIncompleteRoundIndex;
    final activeTimerRound = _activeOwnedTimerRound(bloc, state);
    if (!force &&
        currentRound == _lastCurrentRoundIndex &&
        activeTimerRound == _lastActiveTimerRoundIndex) {
      return;
    }

    if (!preserveManualExpansion &&
        currentRound != _lastCurrentRoundIndex &&
        currentRound != null) {
      _manualRoundExpansion.remove(currentRound);
    }
    _automaticExpandedRounds
      ..clear()
      ..addAll({
        if (currentRound != null) currentRound,
      });
    _lastCurrentRoundIndex = currentRound;
    _lastActiveTimerRoundIndex = activeTimerRound;

    if (notify && mounted) setState(() {});
  }

  void _toggleRoundExpansion(int roundIndex) {
    setState(() {
      final shouldExpand = !_isRoundExpanded(roundIndex);
      if (shouldExpand) {
        for (var i = 0; i < _resolvedRoundCount(); i++) {
          _manualRoundExpansion[i] = i == roundIndex;
        }
      } else {
        _manualRoundExpansion[roundIndex] = false;
      }
    });
  }

  void _expandAllRounds() {
    setState(() {
      for (var i = 0; i < _resolvedRoundCount(); i++) {
        _manualRoundExpansion[i] = true;
      }
    });
  }

  void _compactRounds() {
    _manualRoundExpansion.clear();
    _syncRoundExpansion(
      context.read<TimerBloc>(),
      context.read<TimerBloc>().state,
      force: true,
    );
  }

  bool _allRoundsExpanded(int roundCount) {
    return roundCount > 0 &&
        List.generate(roundCount, _isRoundExpanded).every((value) => value);
  }

  void _remapExpansionAfterRemoval(int removedIndex) {
    int? remapIndex(int? index) {
      if (index == null || index == removedIndex) return null;
      return index > removedIndex ? index - 1 : index;
    }

    final remapped = <int, bool>{};
    for (final entry in _manualRoundExpansion.entries) {
      if (entry.key == removedIndex) continue;
      remapped[entry.key > removedIndex ? entry.key - 1 : entry.key] =
          entry.value;
    }
    _manualRoundExpansion
      ..clear()
      ..addAll(remapped);

    final remappedAutomatic =
        _automaticExpandedRounds.map(remapIndex).whereType<int>().toSet();
    _automaticExpandedRounds
      ..clear()
      ..addAll(remappedAutomatic);
    _lastCurrentRoundIndex = remapIndex(_lastCurrentRoundIndex);
    _lastActiveTimerRoundIndex = remapIndex(_lastActiveTimerRoundIndex);
  }

  bool _isRoundFullyCompleted(int roundIndex) {
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name] ?? [];
      if (roundIndex >= sets.length || !sets[roundIndex].isCompleted) {
        return false;
      }
    }
    return true;
  }

  int get _completedRoundCount {
    final rounds = _resolvedRoundCount();
    var count = 0;
    for (var i = 0; i < rounds; i++) {
      if (_isRoundFullyCompleted(i)) count++;
    }
    return count;
  }

  int get _completedSetCount {
    var count = 0;
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name] ?? const <ExerciseSet>[];
      count += sets.where((set) => set.isCompleted).length;
    }
    return count;
  }

  double get _totalCompletedVolume {
    var total = 0.0;
    for (final workout in _workouts) {
      final exercise = _exerciseByName[workout.name];
      if (exercise?.needsWeight == false) continue;
      final sets = _setsByExerciseName[workout.name] ?? const <ExerciseSet>[];
      for (final set in sets) {
        if (set.isCompleted) {
          total += set.weight * set.reps;
        }
      }
    }
    return total;
  }

  int get _completedWorkSeconds {
    var total = 0;
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name] ?? const <ExerciseSet>[];
      for (final set in sets) {
        if (!set.isCompleted) continue;
        if (set.startTime != null && set.endTime != null) {
          total += set.endTime!.difference(set.startTime!).inSeconds;
        } else {
          total += set.restTime.inSeconds;
        }
      }
    }
    return total;
  }

  Duration _roundRestTime(int roundIndex) {
    var seconds = 0;
    for (final workout in _workouts) {
      final set = (_setsByExerciseName[workout.name] ??
          const <ExerciseSet>[])[roundIndex];
      if (set.restTime.inSeconds > seconds) {
        seconds = set.restTime.inSeconds;
      }
    }
    return Duration(seconds: seconds);
  }

  Future<void> _setRoundRestTime(int roundIndex, Duration duration) async {
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name]!;
      sets[roundIndex] = sets[roundIndex].copyWith(restTime: duration);
    }
    await _persistAllSets();
  }

  Future<void> _addRound() async {
    final newRoundIndex = _resolvedRoundCount();
    _ensureRoundCount(newRoundIndex + 1, persist: false);
    _manualRoundExpansion[newRoundIndex] = true;
    await _persistAllSets();
    if (!mounted) return;
    _syncRoundExpansion(
      context.read<TimerBloc>(),
      context.read<TimerBloc>().state,
      force: true,
    );
  }

  Future<void> _removeRound(int roundIndex) async {
    if (_resolvedRoundCount() <= 1) return;
    final resetsTimer =
        _ownsRoundTimer(roundIndex) || _ownsLaterRoundTimer(roundIndex);
    if (resetsTimer) {
      context.read<TimerBloc>().add(const TimerReset());
    }
    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name]!;
      if (roundIndex < sets.length) {
        sets.removeAt(roundIndex);
      }
    }
    _remapExpansionAfterRemoval(roundIndex);
    await _persistAllSets(triggerSync: true);
    if (!mounted) return;
    if (resetsTimer) await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    _syncRoundExpansion(
      context.read<TimerBloc>(),
      context.read<TimerBloc>().state,
      force: true,
    );
  }

  Future<void> _updateSet(
    WorkoutRecord workout,
    int roundIndex,
    ExerciseSet Function(ExerciseSet current) transform,
  ) async {
    final sets = _setsByExerciseName[workout.name]!;
    sets[roundIndex] = transform(sets[roundIndex]);
    await _persistAllSets();
  }

  Future<void> _toggleRoundCompletion(int roundIndex) async {
    final shouldComplete = !_isRoundFullyCompleted(roundIndex);
    final wasRoundComplete = _isRoundFullyCompleted(roundIndex);
    final expansionBeforeCompletion = shouldComplete
        ? {
            for (var i = 0; i < _resolvedRoundCount(); i++)
              i: _isRoundExpanded(i),
          }
        : null;

    for (final workout in _workouts) {
      final sets = _setsByExerciseName[workout.name]!;
      final current = sets[roundIndex];
      sets[roundIndex] = current.copyWith(
        isCompleted: shouldComplete,
        endTime: shouldComplete ? DateTime.now() : null,
      );
    }

    if (shouldComplete) {
      _manualRoundExpansion
        ..clear()
        ..addAll(expansionBeforeCompletion!);
    } else {
      _manualRoundExpansion[roundIndex] = true;
    }

    await _persistAllSets(triggerSync: true);
    if (!mounted) return;

    _syncRoundExpansion(
      context.read<TimerBloc>(),
      context.read<TimerBloc>().state,
      force: true,
      preserveManualExpansion: shouldComplete,
    );

    if (!shouldComplete && _ownsRoundTimer(roundIndex)) {
      context.read<TimerBloc>().add(const TimerReset());
    }

    if (shouldComplete && !wasRoundComplete) {
      final duration = _roundRestTime(roundIndex).inSeconds;
      context.read<TimerBloc>().add(TimerStarted(
            duration: duration,
            exerciseName: _workouts.map((w) => w.name).join(' · '),
            selectedDate: widget.selectedDate,
            ownerId: _roundTimerOwnerId(roundIndex),
            groupNavigationContext: _timerNavigationContext,
          ));
    }
  }

  String get _groupTimerId =>
      _workouts.first.groupId ??
      _workouts.map((workout) => workout.id).join('-');

  GroupTimerNavigationContext get _timerNavigationContext =>
      GroupTimerNavigationContext(
        groupId: _groupTimerId,
        sessionIndex: _workouts.first.sessionIndex,
        recordDay: widget.recordDay,
      );

  String _roundTimerOwnerId(int roundIndex) =>
      GroupedExerciseDetailScreen.timerOwnerId(
        groupId: _groupTimerId,
        selectedDate: widget.selectedDate,
        roundIndex: roundIndex,
      );

  bool _ownsRoundTimer(int roundIndex) =>
      context.read<TimerBloc>().ownerId == _roundTimerOwnerId(roundIndex);

  bool _ownsLaterRoundTimer(int removedRoundIndex) {
    final ownerId = context.read<TimerBloc>().ownerId;
    if (ownerId == null) return false;
    for (var i = removedRoundIndex + 1; i < _resolvedRoundCount(); i++) {
      if (ownerId == _roundTimerOwnerId(i)) return true;
    }
    return false;
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String _weightText(ExerciseSet set) {
    return set.isLbs
        ? '${(set.weight * 2.20462).toStringAsFixed(1)}lb'
        : '${set.weight.toStringAsFixed(1)}kg';
  }

  double _toDisplayWeight(double kg, {required bool isLbs}) =>
      isLbs ? kg * 2.20462 : kg;

  double _toStorageWeight(double value, {required bool isLbs}) =>
      isLbs ? value / 2.20462 : value;

  Future<void> _showSetDialDialog({
    required String title,
    required double initialValue,
    required double minValue,
    required double maxValue,
    required double step,
    required String unit,
    required Future<void> Function(double value, bool isLbs) onApply,
    Future<void> Function(double value, bool isLbs)? onApplyAll,
    Future<void> Function(double value, bool isLbs)? onApplyRemaining,
    bool showUnitToggle = false,
    bool initialIsLbs = false,
  }) async {
    double tempValue = initialValue;
    bool tempIsLbs = initialIsLbs;

    Future<void> apply(
      Future<void> Function(double value, bool isLbs) action,
    ) async {
      final value = showUnitToggle
          ? _toStorageWeight(tempValue, isLbs: tempIsLbs)
          : tempValue;
      await action(value, tempIsLbs);
      if (mounted) Navigator.of(context).pop();
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) => AlertDialog(
            backgroundColor: Theme.of(context).dialogTheme.backgroundColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text(title)),
                if (showUnitToggle)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                          value: false,
                          label: Text('kg', style: TextStyle(fontSize: 12))),
                      ButtonSegment(
                          value: true,
                          label: Text('lb', style: TextStyle(fontSize: 12))),
                    ],
                    selected: {tempIsLbs},
                    onSelectionChanged: (value) {
                      setStateDialog(() {
                        final nextIsLbs = value.first;
                        if (nextIsLbs == tempIsLbs) return;
                        tempValue = nextIsLbs
                            ? tempValue * 2.20462
                            : tempValue / 2.20462;
                        tempIsLbs = nextIsLbs;
                      });
                    },
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 350,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HorizontalDialPicker(
                    minValue: minValue,
                    maxValue: maxValue,
                    initialValue: tempValue,
                    step: step,
                    unit: showUnitToggle ? (tempIsLbs ? 'lb' : 'kg') : unit,
                    onChanged: (value) {
                      tempValue = value;
                    },
                    width: 350,
                  ),
                  if (onApplyAll != null || onApplyRemaining != null) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (onApplyAll != null)
                          TextButton(
                            onPressed: () => apply(onApplyAll),
                            child: const Text('전체 라운드 적용'),
                          ),
                        if (onApplyRemaining != null)
                          TextButton(
                            onPressed: () => apply(onApplyRemaining),
                            child: const Text('이후 라운드 적용'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소'),
              ),
              TextButton(
                onPressed: () => apply(onApply),
                child: const Text('적용'),
              ),
            ],
          ),
        );
      },
    );
  }

  String _groupSignature() {
    final type = WorkoutGroupType.statisticsKey(_workouts.first.groupType);
    final names = _workouts.map((w) => w.name).join('::');
    return '$type::$names';
  }

  void _showExerciseStatistics(
    WorkoutRecord workout,
    ExerciseStatisticType type,
  ) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => ExerciseStatisticsPopup(
        exerciseName: workout.name,
        type: type,
      ),
    );
  }

  List<ExerciseStatisticType> _statisticsFor(WorkoutRecord workout) {
    if (_exerciseByName[workout.name]?.needsWeight == false) {
      return const [
        ExerciseStatisticType.maxReps,
        ExerciseStatisticType.totalReps,
      ];
    }
    return const [
      ExerciseStatisticType.maxWeight,
      ExerciseStatisticType.oneRM,
      ExerciseStatisticType.volume,
    ];
  }

  String _statisticLabel(ExerciseStatisticType type) {
    return switch (type) {
      ExerciseStatisticType.maxWeight => '최대 무게',
      ExerciseStatisticType.oneRM => '1RM',
      ExerciseStatisticType.volume => '볼륨',
      ExerciseStatisticType.maxReps => '최대 횟수',
      ExerciseStatisticType.totalReps => '총 횟수',
    };
  }

  Widget _buildExerciseStatisticsSection(Color accent) {
    return Container(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _detailBorderColor(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.query_stats_rounded, size: 18, color: accent),
              const SizedBox(width: 7),
              Text(
                '종목별 통계',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _workouts.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  PopupMenuButton<ExerciseStatisticType>(
                    key: ValueKey(
                      'exercise-statistics-${_workouts[i].id}',
                    ),
                    tooltip: '${_workouts[i].name} 통계',
                    onSelected: (type) =>
                        _showExerciseStatistics(_workouts[i], type),
                    itemBuilder: (context) => [
                      for (final type in _statisticsFor(_workouts[i]))
                        PopupMenuItem(
                          key: ValueKey(
                            'exercise-statistics-${_workouts[i].id}-${type.name}',
                          ),
                          value: type,
                          child: Text(_statisticLabel(type)),
                        ),
                    ],
                    child: Semantics(
                      button: true,
                      label: '${_workouts[i].name} 통계 보기',
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                                color: accent.withValues(alpha: 0.5)),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                _workouts[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.expand_more_rounded,
                                size: 18, color: accent),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _roundSummary(int roundIndex) {
    return _workouts.map((workout) {
      final exercise = _exerciseByName[workout.name];
      final set = _setsByExerciseName[workout.name]![roundIndex];
      if (exercise?.needsWeight == false) {
        return '${workout.name} ${set.reps}회';
      }
      return '${workout.name} ${_weightText(set)}×${set.reps}';
    }).join(' · ');
  }

  String _roundStatus({
    required bool isCurrent,
    required bool isDone,
    required bool isResting,
  }) {
    if (isResting) return '휴식 중';
    if (isDone) return '완료';
    if (isCurrent) return '현재';
    return '대기';
  }

  Future<void> _editRoundRest(int roundIndex, Duration rest) async {
    await _showSetDialDialog(
      title: '휴식 시간',
      initialValue: rest.inSeconds.toDouble(),
      minValue: 0,
      maxValue: 3600,
      step: 1,
      unit: '초',
      onApply: (value, _) => _setRoundRestTime(
        roundIndex,
        Duration(seconds: value.toInt().clamp(0, 3600)),
      ),
      onApplyAll: (value, _) async {
        final duration = Duration(seconds: value.toInt().clamp(0, 3600));
        for (final workout in _workouts) {
          final sets = _setsByExerciseName[workout.name]!;
          for (var i = 0; i < sets.length; i++) {
            sets[i] = sets[i].copyWith(restTime: duration);
          }
        }
        await _persistAllSets();
      },
      onApplyRemaining: (value, _) async {
        final duration = Duration(seconds: value.toInt().clamp(0, 3600));
        for (final workout in _workouts) {
          final sets = _setsByExerciseName[workout.name]!;
          for (var i = roundIndex; i < sets.length; i++) {
            if (!sets[i].isCompleted) {
              sets[i] = sets[i].copyWith(restTime: duration);
            }
          }
        }
        await _persistAllSets();
      },
    );
  }

  Widget _buildRoundExerciseCard(
    WorkoutRecord workout,
    int roundIndex,
    Color accent,
  ) {
    final exercise = _exerciseByName[workout.name];
    final set = _setsByExerciseName[workout.name]![roundIndex];
    return _ExerciseRoundCard(
      key: ValueKey('exercise-round-card-$roundIndex-${workout.id}'),
      accent: accent,
      workout: workout,
      exercise: exercise,
      set: set,
      weightText: _weightText(set),
      onDecreaseWeight: (exercise?.needsWeight ?? true)
          ? () => _updateSet(
                workout,
                roundIndex,
                (current) => current.copyWith(
                  weight: (current.weight - _weightStep).clamp(0, 9999),
                ),
              )
          : null,
      onIncreaseWeight: (exercise?.needsWeight ?? true)
          ? () => _updateSet(
                workout,
                roundIndex,
                (current) =>
                    current.copyWith(weight: current.weight + _weightStep),
              )
          : null,
      onTapWeight: (exercise?.needsWeight ?? true)
          ? () async {
              await _showSetDialDialog(
                title: '${workout.name} 무게',
                initialValue: _toDisplayWeight(set.weight, isLbs: set.isLbs),
                minValue: 0,
                maxValue: 1000,
                step: 0.5,
                unit: set.isLbs ? 'lb' : 'kg',
                showUnitToggle: true,
                initialIsLbs: set.isLbs,
                onApply: (value, isLbs) => _updateSet(
                  workout,
                  roundIndex,
                  (current) => current.copyWith(
                    weight: value.clamp(0, 1000),
                    isLbs: isLbs,
                  ),
                ),
                onApplyAll: (value, isLbs) async {
                  final sets = _setsByExerciseName[workout.name]!;
                  for (var i = 0; i < sets.length; i++) {
                    sets[i] = sets[i].copyWith(
                      weight: value.clamp(0, 1000),
                      isLbs: isLbs,
                    );
                  }
                  await _persistAllSets();
                },
                onApplyRemaining: (value, isLbs) async {
                  final sets = _setsByExerciseName[workout.name]!;
                  for (var i = roundIndex; i < sets.length; i++) {
                    if (!sets[i].isCompleted) {
                      sets[i] = sets[i].copyWith(
                        weight: value.clamp(0, 1000),
                        isLbs: isLbs,
                      );
                    }
                  }
                  await _persistAllSets();
                },
              );
            }
          : null,
      onDecreaseReps: () => _updateSet(
        workout,
        roundIndex,
        (current) => current.copyWith(
          reps: (current.reps - _repStep).clamp(1, 999),
        ),
      ),
      onIncreaseReps: () => _updateSet(
        workout,
        roundIndex,
        (current) => current.copyWith(reps: current.reps + _repStep),
      ),
      onTapReps: () async {
        await _showSetDialDialog(
          title: '${workout.name} 횟수',
          initialValue: set.reps.toDouble(),
          minValue: 1,
          maxValue: 100,
          step: 1,
          unit: '회',
          onApply: (value, _) => _updateSet(
            workout,
            roundIndex,
            (current) => current.copyWith(reps: value.toInt().clamp(1, 100)),
          ),
          onApplyAll: (value, _) async {
            final sets = _setsByExerciseName[workout.name]!;
            for (var i = 0; i < sets.length; i++) {
              sets[i] = sets[i].copyWith(reps: value.toInt().clamp(1, 100));
            }
            await _persistAllSets();
          },
          onApplyRemaining: (value, _) async {
            final sets = _setsByExerciseName[workout.name]!;
            for (var i = roundIndex; i < sets.length; i++) {
              if (!sets[i].isCompleted) {
                sets[i] = sets[i].copyWith(reps: value.toInt().clamp(1, 100));
              }
            }
            await _persistAllSets();
          },
        );
      },
    );
  }

  Widget _buildRoundCard({
    required int roundIndex,
    required int roundCount,
    required Color accent,
  }) {
    final isCurrent = roundIndex == _firstIncompleteRoundIndex;
    final isDone = _isRoundFullyCompleted(roundIndex);
    final isResting = roundIndex == _lastActiveTimerRoundIndex;
    final isExpanded = _isRoundExpanded(roundIndex);
    final rest = _roundRestTime(roundIndex);
    final status = _roundStatus(
      isCurrent: isCurrent,
      isDone: isDone,
      isResting: isResting,
    );
    final statusColor =
        isDone && !isResting ? _detailSuccessColor(context) : accent;

    final toggle = Semantics(
      button: true,
      expanded: isExpanded,
      label: '${roundIndex + 1}라운드, $status',
      hint: isExpanded ? '라운드 접기' : '라운드 펼치기',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('round-toggle-$roundIndex'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _toggleRoundExpansion(roundIndex),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${roundIndex + 1}',
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$status · ${_roundSummary(roundIndex)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final restButton = TextButton.icon(
      key: ValueKey('round-rest-$roundIndex'),
      onPressed: () => _editRoundRest(roundIndex, rest),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: accent,
        backgroundColor: accent.withValues(alpha: 0.09),
        side: BorderSide(color: accent.withValues(alpha: 0.24)),
        shape: const StadiumBorder(),
      ),
      icon: const Icon(Icons.timer_outlined, size: 18),
      label: Text(_formatDuration(rest)),
    );
    final deleteButton = roundCount > 1
        ? IconButton(
            key: ValueKey('delete-round-$roundIndex'),
            onPressed: () => _removeRound(roundIndex),
            tooltip: '라운드 삭제',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            color: _detailDangerColor(context),
            style: IconButton.styleFrom(
              backgroundColor:
                  _detailDangerColor(context).withValues(alpha: 0.08),
              side: BorderSide(
                color: _detailDangerColor(context).withValues(alpha: 0.28),
              ),
            ),
            icon: const Icon(Icons.delete_outline),
          )
        : null;
    final completionButton = isDone
        ? IconButton(
            key: ValueKey('undo-round-completion-$roundIndex'),
            onPressed: () => _toggleRoundCompletion(roundIndex),
            tooltip: '라운드 완료 취소',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            color: _detailSuccessColor(context),
            style: IconButton.styleFrom(
              backgroundColor:
                  _detailSuccessColor(context).withValues(alpha: 0.10),
              side: BorderSide(
                color: _detailSuccessColor(context).withValues(alpha: 0.24),
              ),
            ),
            icon: const Icon(Icons.check_circle_rounded),
          )
        : null;

    return Container(
      key: ValueKey('round-container-$roundIndex'),
      padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
      decoration: BoxDecoration(
        color: isCurrent || isResting
            ? accent.withValues(alpha: 0.06)
            : Colors.transparent,
        border: Border(
          bottom: BorderSide(color: _detailBorderColor(context)),
          left: BorderSide(
            color: isCurrent || isResting ? accent : Colors.transparent,
            width: 2,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stackActions =
                  constraints.maxWidth < 350 || textScale > 1.15;
              if (stackActions) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    toggle,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (completionButton != null) completionButton,
                        restButton,
                        if (deleteButton != null) deleteButton,
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: toggle),
                  if (completionButton != null) completionButton,
                  restButton,
                  if (deleteButton != null) deleteButton,
                ],
              );
            },
          ),
          if (isExpanded)
            Padding(
              key: ValueKey('round-body-$roundIndex'),
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                children: [
                  for (final workout in _workouts)
                    _buildRoundExerciseCard(workout, roundIndex, accent),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _formatVolume(double kg) {
    if (kg >= 1000) {
      return '${(kg / 1000).toStringAsFixed(1)}톤';
    }
    return '${kg.toStringAsFixed(0)}kg';
  }

  @override
  Widget build(BuildContext context) {
    final accent = _detailAccent(context);
    final groupLabel = workoutGroupDisplayLabel(_workouts.first.groupType);
    final badge = _workouts.first.groupLabel == null
        ? ''
        : ' ${_workouts.first.groupLabel}';
    final roundCount = _resolvedRoundCount();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final useCompactLayout = screenWidth < 420 || textScale > 1.05;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          '$groupLabel$badge',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '그룹 통계',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => GroupStatisticsScreen(
                    groupSignature: _groupSignature(),
                    title: '$groupLabel$badge 통계',
                    exerciseNames: _workouts.map((w) => w.name).toList(),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.bar_chart_rounded),
          ),
        ],
      ),
      floatingActionButton: BlocListener<TimerBloc, TimerState>(
        listener: (context, state) {
          final timerBloc = context.read<TimerBloc>();
          _syncRoundExpansion(timerBloc, state);
          if (restTimerBelongsToGroup(
            bloc: timerBloc,
            groupId: _groupTimerId,
            sessionIndex: _workouts.first.sessionIndex,
            recordDay: widget.recordDay,
            selectedDate: widget.selectedDate,
          )) {
            _restTimerCuePlayer.handleState(state);
          }
        },
        child: Tooltip(
          message: '라운드 추가',
          child: CasualTextureButton(
            key: const ValueKey('add-round'),
            onPressed: _isLoading ? null : _addRound,
            backgroundColor: _detailAction(context),
            foregroundColor: Colors.white,
            minimumSize: Size(useCompactLayout ? 56 : 120, 56),
            padding: EdgeInsets.symmetric(
              horizontal: useCompactLayout ? 0 : 18,
            ),
            borderRadius: useCompactLayout ? 18 : 20,
            textureOpacity: 0.40,
            child: useCompactLayout
                ? const Icon(Icons.add)
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add),
                      SizedBox(width: 8),
                      Text('라운드 추가'),
                    ],
                  ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
                  decoration: BoxDecoration(
                    border: Border(
                        bottom: BorderSide(color: _detailBorderColor(context))),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compactHeader =
                          constraints.maxWidth < 430 || textScale > 1.05;
                      final roundStatusCard = Container(
                        key: const ValueKey('header-round-status'),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${_currentRoundIndex + 1}/$roundCount',
                                maxLines: 1,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '현재/전체 라운드',
                                maxLines: 1,
                                style: TextStyle(
                                  color: accent.withValues(alpha: 0.9),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );

                      final summaryText = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _workouts.map((w) => w.name).join(' · '),
                            maxLines: compactHeader ? 3 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:
                                  Theme.of(context).textTheme.titleLarge?.color,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '상단의 완료 버튼으로 현재 라운드를 한 번에 기록해요.',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.color
                                  ?.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _InfoPill(
                                label:
                                    '운동 ${widget.recordDay > 0 ? '${widget.recordDay}번째 기록' : '기록'}',
                                color: accent,
                              ),
                              _InfoPill(
                                label:
                                    '완료 라운드 $_completedRoundCount/$roundCount',
                                color: _detailSuccessColor(context),
                              ),
                            ],
                          ),
                        ],
                      );

                      final roundAction = BlocBuilder<TimerBloc, TimerState>(
                        builder: (context, timerState) {
                          final timerBloc = context.read<TimerBloc>();
                          int? timerRoundIndex;
                          for (var i = 0; i < roundCount; i++) {
                            if (timerBloc.ownerId == _roundTimerOwnerId(i)) {
                              timerRoundIndex = i;
                              break;
                            }
                          }
                          final timerIsActive = timerRoundIndex != null &&
                              (timerState is TimerRunInProgress ||
                                  timerState is TimerRunPause);

                          Widget child;
                          if (timerIsActive) {
                            final isPaused = timerState is TimerRunPause;
                            final initialDuration = isPaused
                                ? timerState.initialDuration
                                : (timerState as TimerRunInProgress)
                                    .initialDuration;
                            child = _InlineRoundRestTimer(
                              key: ValueKey(
                                  'header-round-rest-timer-$timerRoundIndex'),
                              accent: accent,
                              remainingText: _formatDuration(
                                Duration(seconds: timerState.duration),
                              ),
                              progress: initialDuration == 0
                                  ? 0
                                  : timerState.duration / initialDuration,
                              isPaused: isPaused,
                              onPauseResume: () => timerBloc.add(
                                isPaused
                                    ? const TimerResumed()
                                    : const TimerPaused(),
                              ),
                              onReset: () => timerBloc.add(const TimerReset()),
                            );
                          } else if (_completedRoundCount == roundCount) {
                            child = _RoundCompletedIndicator(
                              key: const ValueKey('header-round-completed'),
                            );
                          } else {
                            final currentRoundIndex = _currentRoundIndex;
                            child = _GroupGradientAction(
                              key: ValueKey(
                                  'complete-current-round-$currentRoundIndex'),
                              onPressed: () => _toggleRoundCompletion(
                                currentRoundIndex,
                              ),
                              icon: Icons.done_all_rounded,
                              label: '${currentRoundIndex + 1}라운드 완료',
                            );
                          }

                          return SizedBox(
                            key: const ValueKey('header-round-action'),
                            height: 48,
                            child: child,
                          );
                        },
                      );

                      final actionAndStatus = Row(
                        key: const ValueKey('header-action-status-row'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: roundAction),
                          const SizedBox(width: 10),
                          SizedBox(width: 92, child: roundStatusCard),
                        ],
                      );

                      if (compactHeader) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            summaryText,
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 58,
                              child: actionAndStatus,
                            ),
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: summaryText),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 58,
                              child: actionAndStatus,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 142,
                              child: _SummaryCard(
                                title: '완료 세트',
                                value: '$_completedSetCount개',
                                subtitle: '${_workouts.length}개 운동',
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 142,
                              child: _SummaryCard(
                                title: '볼륨',
                                value: _formatVolume(_totalCompletedVolume),
                                subtitle: '완료 세트 기준',
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 142,
                              child: _SummaryCard(
                                title: '진행 시간',
                                value: _formatDuration(
                                    Duration(seconds: _completedWorkSeconds)),
                                subtitle: '대략치',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildExerciseStatisticsSection(accent),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '라운드',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (_allRoundsExpanded(roundCount))
                            TextButton.icon(
                              key: const ValueKey('compact-rounds'),
                              onPressed: _compactRounds,
                              icon: const Icon(Icons.unfold_less_rounded),
                              label: const Text('간단히 보기'),
                            )
                          else
                            TextButton.icon(
                              key: const ValueKey('expand-all-rounds'),
                              onPressed: _expandAllRounds,
                              icon: const Icon(Icons.unfold_more_rounded),
                              label: const Text('모두 펼치기'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ...List.generate(
                        roundCount,
                        (roundIndex) => _buildRoundCard(
                          roundIndex: roundIndex,
                          roundCount: roundCount,
                          accent: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _ExerciseRoundCard extends StatelessWidget {
  final Color accent;
  final WorkoutRecord workout;
  final Exercise? exercise;
  final ExerciseSet set;
  final String weightText;
  final VoidCallback? onDecreaseWeight;
  final VoidCallback? onIncreaseWeight;
  final VoidCallback? onTapWeight;
  final VoidCallback onDecreaseReps;
  final VoidCallback onIncreaseReps;
  final VoidCallback onTapReps;

  const _ExerciseRoundCard({
    super.key,
    required this.accent,
    required this.workout,
    required this.exercise,
    required this.set,
    required this.weightText,
    required this.onDecreaseWeight,
    required this.onIncreaseWeight,
    required this.onTapWeight,
    required this.onDecreaseReps,
    required this.onIncreaseReps,
    required this.onTapReps,
  });

  @override
  Widget build(BuildContext context) {
    final needsWeight = exercise?.needsWeight ?? true;
    return SizedBox(
      width: double.infinity,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: _detailBorderColor(context))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final compactHeader =
                    constraints.maxWidth < 340 || textScale > 1.05;
                final titleSection = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workout.name,
                      maxLines: compactHeader ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).textTheme.titleMedium?.color,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      workout.equipment.isNotEmpty
                          ? workout.equipment
                          : (workout.bodyPart ?? '세트 기록'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                );

                return titleSection;
              },
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final weightControl = _AdjustChip(
                  label: '무게',
                  value: weightText,
                  onTapValue: onTapWeight,
                  onMinus: onDecreaseWeight,
                  onPlus: onIncreaseWeight,
                );
                final repsControl = _AdjustChip(
                  label: '횟수',
                  value: '${set.reps}회',
                  onTapValue: onTapReps,
                  onMinus: onDecreaseReps,
                  onPlus: onIncreaseReps,
                );

                if (!needsWeight) return repsControl;
                if (constraints.maxWidth < 460) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      weightControl,
                      const SizedBox(height: 10),
                      repsControl,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: weightControl),
                    const SizedBox(width: 12),
                    Expanded(child: repsControl),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupGradientAction extends StatelessWidget {
  const _GroupGradientAction({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
  });

  final VoidCallback onPressed;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return CasualTexture(
      color: _detailAction(context),
      tint: _detailAction(context),
      opacity: 0.40,
      borderRadius: BorderRadius.circular(18),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: _detailOnAccent(context).withValues(alpha: 0.14),
            ),
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        icon: Icon(icon, size: 20),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _AdjustChip extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTapValue;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  const _AdjustChip({
    required this.label,
    required this.value,
    this.onTapValue,
    this.onMinus,
    this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: _detailSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _detailBorderColor(context)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 4),
          _AdjustIconButton(
            tooltip: '$label 감소',
            onPressed: onMinus,
            icon: Icons.remove_circle_outline,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Material(
              color: _detailAccent(context).withValues(alpha: 0.09),
              shape: StadiumBorder(
                side: BorderSide(
                  color: _detailAccent(context).withValues(alpha: 0.28),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTapValue,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 42),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _detailAccent(context),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _AdjustIconButton(
            tooltip: '$label 증가',
            onPressed: onPlus,
            icon: Icons.add_circle_outline,
          ),
        ],
      ),
    );
  }
}

class _AdjustIconButton extends StatelessWidget {
  const _AdjustIconButton({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: _detailAccent(context),
        disabledForegroundColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
        backgroundColor: _detailAccent(context).withValues(alpha: 0.09),
        disabledBackgroundColor:
            scheme.onSurfaceVariant.withValues(alpha: 0.06),
        side: BorderSide(
          color: _detailAccent(context).withValues(alpha: 0.28),
        ),
      ),
      icon: Icon(icon, size: 21),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final Color color;

  const _InfoPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;

  const _SummaryCard({
    required this.title,
    required this.value,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: _detailBorderColor(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).textTheme.titleLarge?.color,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineRoundRestTimer extends StatelessWidget {
  final Color accent;
  final String remainingText;
  final double progress;
  final bool isPaused;
  final VoidCallback onPauseResume;
  final VoidCallback onReset;

  const _InlineRoundRestTimer({
    super.key,
    required this.accent,
    required this.remainingText,
    required this.progress,
    required this.isPaused,
    required this.onPauseResume,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: radius,
      child: CasualTexture(
        color: _detailSoftSurface(context),
        tint: _detailSoftSurface(context),
        opacity: 0.30,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: accent.withValues(alpha: 0.52)),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  key: const ValueKey('round-timer-gauge'),
                  widthFactor: progress.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final showTimerIcon = constraints.maxWidth >= 150;
                  return Padding(
                    padding: const EdgeInsets.only(left: 8, right: 2),
                    child: Row(
                      children: [
                        if (showTimerIcon) ...[
                          Icon(
                            isPaused
                                ? Icons.timer_off_outlined
                                : Icons.timer_outlined,
                            color: scheme.onSurface,
                            size: 18,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              remainingText,
                              maxLines: 1,
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('round-timer-pause-resume'),
                          tooltip: isPaused ? '재개' : '일시정지',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 32, height: 44),
                          padding: EdgeInsets.zero,
                          onPressed: onPauseResume,
                          style: IconButton.styleFrom(
                            backgroundColor: accent.withValues(alpha: 0.12),
                            side: BorderSide(
                              color: accent.withValues(alpha: 0.24),
                            ),
                          ),
                          icon: Icon(
                            isPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            color: scheme.onSurface,
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('round-timer-reset'),
                          tooltip: '휴식 종료',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 32, height: 44),
                          padding: EdgeInsets.zero,
                          onPressed: onReset,
                          style: IconButton.styleFrom(
                            foregroundColor: scheme.onSurface,
                            backgroundColor:
                                scheme.surface.withValues(alpha: 0.72),
                            side: BorderSide(
                              color: scheme.outlineVariant,
                            ),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundCompletedIndicator extends StatelessWidget {
  const _RoundCompletedIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final success = _detailSuccessColor(context);
    return CasualTexture(
      color: _detailSoftSurface(context),
      tint: success,
      opacity: 0.28,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: success.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_rounded, color: success, size: 20),
            const SizedBox(width: 8),
            Text(
              '라운드 완료',
              style: TextStyle(
                color: success,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
