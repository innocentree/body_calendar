import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:body_calendar/features/cloud_sync/data/services/cloud_sync_service.dart';
import 'package:body_calendar/core/navigation/app_navigator.dart';
import 'package:get_it/get_it.dart';
import '../../domain/models/exercise.dart';
import '../../domain/models/exercise_set.dart';
import '../../domain/models/workout_group_type.dart';
import '../../domain/models/workout_record.dart';
import '../../domain/models/workout_routine.dart';
import '../../domain/repositories/workout_routine_repository.dart';
import '../navigation/workout_detail_navigation.dart';
import '../workout_group_presentation.dart';
import '../widgets/exercise_art.dart';
import 'select_exercise_screen.dart';
import 'package:body_calendar/features/calendar/presentation/widgets/rest_fab_overlay.dart';
import 'package:body_calendar/features/profile/profile_feature.dart';
import 'package:body_calendar/features/workout/presentation/screens/load_routine_screen.dart';
import 'package:body_calendar/core/widgets/ios_widgets.dart';
import 'package:body_calendar/core/widgets/casual_texture.dart';
import 'package:body_calendar/core/theme/app_colors.dart';

Color _workoutSoftSurface(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerHighest;

Color _editorialAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFF1B29C)
        : const Color(0xFFA1422B);

Color _editorialOnAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF2B1710)
        : Colors.white;

Color _editorialInk(BuildContext context) => context.appPrimaryText;

class WorkoutListEntry {
  final WorkoutRecord? workout;
  final List<WorkoutRecord>? groupWorkouts;

  const WorkoutListEntry.single(this.workout) : groupWorkouts = null;
  const WorkoutListEntry.group(this.groupWorkouts) : workout = null;

  bool get isGroup => groupWorkouts != null;
  String get key => isGroup
      ? 'group_${groupWorkouts!.first.groupId ?? groupWorkouts!.first.id}'
      : 'single_${workout!.id}';
}

enum _WorkoutAddMode { single, setWorkout }

class WorkoutScreen extends StatefulWidget {
  final DateTime selectedDate;
  final int sessionIndex; // 1회차, 2회차, 3회차 등

  const WorkoutScreen({
    super.key,
    required this.selectedDate,
    this.sessionIndex = 1,
  });

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen>
    with SingleTickerProviderStateMixin, RouteAware {
  List<WorkoutRecord> _workouts = [];
  late TabController _tabController;
  late SharedPreferences _prefs;
  bool _prefsReady = false;
  int _recordDay = 0;
  late final WorkoutRoutineRepository _workoutRoutineRepository;
  int _groupSequence = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) {
      appNavigatorObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    if (_prefsReady) _loadWorkouts();
  }

  @override
  void initState() {
    super.initState();
    _workoutRoutineRepository = GetIt.I<WorkoutRoutineRepository>();
    _initData();
    try {
      _tabController = TabController(
          length: 3, vsync: this, initialIndex: widget.sessionIndex - 1);
      _tabController.addListener(_handleTabSelection);

      _calculateRecordDay();
    } catch (e) {
      debugPrint('Error initializing WorkoutScreen: $e');
      // 에러 발생 시 기본값으로 초기화
      _tabController = TabController(length: 3, vsync: this, initialIndex: 0);
    }
  }

  Future<void> _initData() async {
    await _initializePrefs();
    if (!mounted) return;
    await _checkAndRecommendPreviousWorkout();
  }

  Future<void> _initializePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _prefs = prefs;
    _prefsReady = true;
    _loadWorkouts();
  }

  void _loadWorkouts() {
    if (!mounted || !_prefsReady) return;
    try {
      final dateKey = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
      final workoutsJson = _prefs.getStringList('workouts_$dateKey') ?? [];

      setState(() {
        _workouts = workoutsJson
            .map((json) => WorkoutRecord.fromJson(jsonDecode(json)))
            .where(
                (workout) => workout.sessionIndex == _tabController.index + 1)
            .toList();
      });
      _calculateRecordDay();
    } catch (e) {
      debugPrint('Error loading workouts: $e');
    }
  }

  Future<void> _saveWorkouts({bool triggerSync = false}) async {
    try {
      final dateKey = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
      final allWorkouts = _prefs.getStringList('workouts_$dateKey') ?? [];

      // 현재 세션의 운동들을 제외
      final otherSessionWorkouts = allWorkouts
          .map((json) => WorkoutRecord.fromJson(jsonDecode(json)))
          .where((workout) => workout.sessionIndex != _tabController.index + 1)
          .toList();

      // 현재 세션의 운동들과 다른 세션의 운동들을 합침
      final updatedWorkouts = [
        ...otherSessionWorkouts,
        ..._workouts,
      ];

      // JSON으로 변환하여 저장
      await _prefs.setStringList(
        'workouts_$dateKey',
        updatedWorkouts.map((workout) => jsonEncode(workout.toJson())).toList(),
      );
      if (triggerSync) {
        await GetIt.I<CloudSyncService>().notifyLocalChange();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      debugPrint('Error saving workouts: $e');
    }
  }

  String _nextGroupLabel() {
    _groupSequence += 1;
    return String.fromCharCode(64 + ((_groupSequence - 1) % 26) + 1);
  }

  List<WorkoutListEntry> _buildWorkoutEntries(List<WorkoutRecord> workouts) {
    final List<WorkoutListEntry> entries = [];
    for (int i = 0; i < workouts.length; i++) {
      final workout = workouts[i];
      if (!workout.isGrouped) {
        entries.add(WorkoutListEntry.single(workout));
        continue;
      }

      final groupId = workout.groupId;
      final groupItems = workouts.where((w) => w.groupId == groupId).toList()
        ..sort((a, b) => (a.groupOrder ?? 0).compareTo(b.groupOrder ?? 0));

      final alreadyAdded = entries.any(
        (entry) =>
            entry.isGroup && entry.groupWorkouts!.first.groupId == groupId,
      );

      if (!alreadyAdded) {
        entries.add(WorkoutListEntry.group(groupItems));
      }
    }
    return entries;
  }

  @override
  void dispose() {
    appNavigatorObserver.unsubscribe(this);
    _tabController.removeListener(_handleTabSelection);
    _tabController.dispose();
    super.dispose();
  }

  void _handleTabSelection() {
    if (_tabController.indexIsChanging) {
      _loadWorkouts();
    }
  }

  String _getFormattedDate() {
    final now = DateTime.now();
    final isToday = widget.selectedDate.year == now.year &&
        widget.selectedDate.month == now.month &&
        widget.selectedDate.day == now.day;

    final formatter = DateFormat('yyyy-MM-dd');
    return '${formatter.format(widget.selectedDate)} ${isToday ? '오늘' : ''}';
  }

  Future<void> _calculateRecordDay() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('workouts_'));
    final Set<String> recordedDates = {};
    for (final key in keys) {
      final dateStr = key.replaceFirst('workouts_', '');
      final workoutsJson = prefs.getStringList(key) ?? [];
      if (workoutsJson.isNotEmpty) {
        recordedDates.add(dateStr);
      }
    }
    final todayStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    final sortedDates = recordedDates.toList()..sort();
    final idx = sortedDates.indexOf(todayStr);
    if (!mounted) return;
    setState(() {
      _recordDay = idx != -1 ? idx + 1 : 0;
    });
  }

  Future<void> _checkAndRecommendPreviousWorkout() async {
    // 설정에서 추천 기능이 꺼져 있으면 중단
    final bool enableRecommendation =
        _prefs.getBool('enable_workout_recommendation') ?? true;
    if (!enableRecommendation) return;

    // 현재 세션에 이미 운동이 있으면 추천하지 않음
    if (_workouts.isNotEmpty) return;

    final today = widget.selectedDate;
    // 현재 주차의 월요일 찾기
    final firstDayOfWeek = today.subtract(Duration(days: today.weekday - 1));

    // 현재 날짜가 이번 주에서 몇 번째 운동일인지 계산 (Weekly Session Index)
    final keys = _prefs
        .getKeys()
        .where((k) => k.startsWith('workouts_'))
        .toList()
      ..sort();
    int currentWeeklySessionIndex = 0;

    for (final key in keys) {
      final dateStr = key.replaceFirst('workouts_', '');
      final date = DateFormat('yyyy-MM-dd').parse(dateStr);

      // 이번 주 기록들 중 오늘 이전 것들 카운트
      if (date.isAfter(firstDayOfWeek.subtract(const Duration(seconds: 1))) &&
          date.isBefore(today)) {
        final workoutsJson = _prefs.getStringList(key) ?? [];
        if (workoutsJson.isNotEmpty) {
          currentWeeklySessionIndex++;
        }
      }
    }

    // 지난 주의 동일한 세션 인덱스 찾기
    final lastWeekStart = firstDayOfWeek.subtract(const Duration(days: 7));
    final lastWeekEnd = firstDayOfWeek.subtract(const Duration(seconds: 1));

    List<WorkoutRecord> recommendedWorkouts = [];
    DateTime? recommendedDate;
    int sessionCounter = 0;

    for (final key in keys) {
      final dateStr = key.replaceFirst('workouts_', '');
      final date = DateFormat('yyyy-MM-dd').parse(dateStr);

      if (date.isAfter(lastWeekStart.subtract(const Duration(seconds: 1))) &&
          date.isBefore(lastWeekEnd.add(const Duration(days: 1)))) {
        final workoutsJson = _prefs.getStringList(key) ?? [];
        if (workoutsJson.isNotEmpty) {
          if (sessionCounter == currentWeeklySessionIndex) {
            // 해당 날짜의 전체 운동 (모든 회차 포함 여부는 고민 필요하지만, 보통 하루 전체를 추천하는 것이 직관적)
            // 사용자 요청: "지난 주 월요일에 했던 운동 종목들을 보여주고"
            // 여기서는 해당 날짜의 1회차 세션을 우선 추천하거나 전체를 합칠 수 있음.
            // 일단은 현재 탭(sessionIndex)에 맞춰서 가져오는 것이 자연스러울 수 있으나,
            // 지난주에 해당 회차가 없었을 수도 있으므로 1회차를 기본으로 하거나 전체를 보여줌.
            recommendedWorkouts = workoutsJson
                .map((json) => WorkoutRecord.fromJson(jsonDecode(json)))
                .where((w) => w.sessionIndex == 1) // 기본적으로 1회차 추천
                .toList();
            recommendedDate = date;
            break;
          }
          sessionCounter++;
        }
      }
    }

    if (recommendedWorkouts.isNotEmpty && mounted) {
      final dateStr = DateFormat('MM월 dd일').format(recommendedDate!);
      final exerciseNames = recommendedWorkouts.map((e) => e.name).join(', ');

      final bool? accept = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('지난주 운동 추천'),
          content:
              Text('지난주 $dateStr에 진행했던 운동들을 추가하시겠습니까?\n\n목록: $exerciseNames'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('불러오기'),
            ),
          ],
        ),
      );

      if (accept == true && mounted) {
        final copiedWorkouts = copyWorkoutRecordsToSession(
          records: recommendedWorkouts,
          sessionIndex: _tabController.index + 1,
          timestamp: DateTime.now(),
        );
        setState(() {
          _workouts.addAll(copiedWorkouts);
        });
        await _saveWorkouts();
      }
    }
  }

  Future<void> _saveRoutine() async {
    if (_workouts.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('저장할 운동이 아직 없어요.')),
        );
      }
      return;
    }

    final TextEditingController routineNameController = TextEditingController();
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('루틴 이름 정하기'),
        content: TextField(
          controller: routineNameController,
          decoration: const InputDecoration(hintText: '루틴 이름을 입력해보세요'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              if (routineNameController.text.isNotEmpty) {
                Navigator.pop(context, true);
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('루틴 이름을 입력해 주세요.')),
                );
              }
            },
            child: const Text('루틴 저장'),
          ),
        ],
      ),
    );

    if (confirm == true && routineNameController.text.isNotEmpty) {
      final List<Exercise> exercisesInRoutine = _workouts
          .map((record) => Exercise(
                name: record.name,
                imagePath: record.imagePath,
                sets: record.sets,
                weight: record.weight,
                description:
                    '', // WorkoutRecord doesn't have description, so leave empty or fetch from Exercise
                equipment: record.equipment,
                // isCustom and bodyPart are not directly available from WorkoutRecord, might need to fetch or default
                isCustom:
                    false, // Default to false, as it's from a workout session
                bodyPart:
                    null, // Not directly available, might need to fetch or default
              ))
          .toList();

      final newRoutine = WorkoutRoutine(
        name: routineNameController.text,
        exercises: exercisesInRoutine,
      );

      try {
        await _workoutRoutineRepository.addWorkoutRoutine(newRoutine);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('루틴을 저장했어요.')),
          );
        }
      } catch (e) {
        debugPrint('Error saving routine: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('루틴 저장 중 문제가 생겼어요.')),
          );
        }
      }
    }
  }

  Future<void> _loadRoutine() async {
    final WorkoutRoutine? selectedRoutine =
        await Navigator.push<WorkoutRoutine?>(
      context,
      MaterialPageRoute(builder: (context) => const LoadRoutineScreen()),
    );

    if (selectedRoutine != null) {
      setState(() {
        // Clear current workouts and add exercises from the loaded routine
        _workouts.clear();
        for (var exercise in selectedRoutine.exercises) {
          _workouts.add(WorkoutRecord(
            id: DateTime.now()
                .millisecondsSinceEpoch, // Generate new ID for each record
            name: exercise.name,
            imagePath: exercise.imagePath,
            sets: exercise.sets,
            weight: exercise.weight,
            timestamp: DateTime.now(),
            sessionIndex: _tabController.index + 1,
            equipment: exercise.equipment,
          ));
        }
      });
      await _saveWorkouts();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${selectedRoutine.name} 루틴을 불러왔어요.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TRAINING LOG',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: _editorialAccent(context),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                      ),
                ),
                Text(
                  _getFormattedDate(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: _editorialInk(context),
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                      ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.save_outlined),
                onPressed: _saveRoutine,
                tooltip: '현재 운동을 루틴으로 저장하기',
              ),
              IconButton(
                icon: const Icon(Icons.folder_open_outlined),
                onPressed: _loadRoutine,
                tooltip: '루틴 불러오기',
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(76),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: IosSegmentedTabBar(
                  controller: _tabController,
                  height: 40,
                  tabs: const [
                    Tab(text: '1회차'),
                    Tab(text: '2회차'),
                    Tab(text: '3회차'),
                  ],
                ),
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: TabBarView(
              controller: _tabController,
              children: List.generate(3, (index) {
                final sessionWorkouts = _workouts
                    .where((workout) => workout.sessionIndex == index + 1)
                    .toList();

                return Column(
                  children: [
                    if (_recordDay > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '$_recordDay번째 운동 기록',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          16, _recordDay > 0 ? 8 : 16, 16, 12),
                      child: CasualTextureSurface(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                        color: context.appGroupedSurface,
                        borderRadius: 4,
                        borderColor: context.appSeparator,
                        child: sessionWorkouts.isEmpty
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SESSION ${index + 1}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: _editorialAccent(context),
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.5,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${index + 1}회차 준비',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          color: _editorialInk(context),
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.7,
                                        ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '운동을 추가하면 세트와 기록이 여기에 정리돼요.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.color
                                              ?.withValues(alpha: 0.66),
                                        ),
                                  ),
                                ],
                              )
                            : FutureBuilder<List<dynamic>>(
                                future: _getCompletedSetStats(sessionWorkouts),
                                builder: (context, snapshot) {
                                  final totalMinutes =
                                      snapshot.data?[0] as int? ?? 0;
                                  final completedSets =
                                      snapshot.data?[1] as int? ?? 0;
                                  final totalWeight =
                                      snapshot.data?[2] as double? ?? 0;

                                  Widget statChip(String label, String value) {
                                    return Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 12),
                                        decoration: BoxDecoration(
                                          color: _workoutSoftSurface(context),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                              color: context.appSeparator),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              label,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall
                                                        ?.color
                                                        ?.withValues(
                                                            alpha: 0.76),
                                                  ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              value,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }

                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'SESSION ${index + 1}',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: _editorialAccent(
                                                            context),
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        letterSpacing: 1.5,
                                                      ),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  '오늘의 라인업',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .headlineSmall
                                                      ?.copyWith(
                                                        color: _editorialInk(
                                                            context),
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        letterSpacing: -1,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '${sessionWorkouts.length.toString().padLeft(2, '0')} EXERCISES',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color:
                                                      context.appSecondaryText,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.8,
                                                ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                      Row(
                                        children: [
                                          statChip('운동 시간', '$totalMinutes분'),
                                          const SizedBox(width: 10),
                                          statChip(
                                              '완료 세트', '${completedSets}세트'),
                                          const SizedBox(width: 10),
                                          statChip(
                                              '총 무게',
                                              _formatWeight(
                                                  totalWeight * 1000)),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                      ),
                    ),
                    Expanded(
                      child: sessionWorkouts.isEmpty
                          ? Center(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 32),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 72,
                                      height: 72,
                                      decoration: BoxDecoration(
                                        color: context.appPrimaryContainer,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      child: Icon(
                                        Icons.fitness_center_rounded,
                                        size: 30,
                                        color: context.appOnPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    Text(
                                      '${index + 1}회차에 아직 기록된 운동이 없어요.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w700),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '아래 버튼으로 운동을 추가하고 오늘의 세션을 정리해보세요.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.color
                                                ?.withValues(alpha: 0.66),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ReorderableListView.builder(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 0, 16, 120),
                              itemCount:
                                  _buildWorkoutEntries(sessionWorkouts).length,
                              buildDefaultDragHandles: false,
                              onReorder: (oldIndex, newIndex) {
                                final entries =
                                    _buildWorkoutEntries(sessionWorkouts);
                                setState(() {
                                  if (newIndex > oldIndex) {
                                    newIndex -= 1;
                                  }
                                  final moved = entries.removeAt(oldIndex);
                                  entries.insert(newIndex, moved);

                                  final reordered = <WorkoutRecord>[];
                                  for (final entry in entries) {
                                    if (entry.isGroup) {
                                      reordered.addAll(entry.groupWorkouts!);
                                    } else {
                                      reordered.add(entry.workout!);
                                    }
                                  }

                                  _workouts.removeWhere((w) =>
                                      w.sessionIndex ==
                                      _tabController.index + 1);
                                  _workouts.addAll(reordered);
                                  _saveWorkouts();
                                });
                              },
                              itemBuilder: (context, i) {
                                final entry =
                                    _buildWorkoutEntries(sessionWorkouts)[i];
                                return ReorderableDelayedDragStartListener(
                                  key: ValueKey(entry.key),
                                  index: i,
                                  child: entry.isGroup
                                      ? _buildGroupedWorkoutCard(
                                          entry.groupWorkouts!,
                                        )
                                      : _buildSingleWorkoutCard(
                                          entry.workout!,
                                        ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              }),
            ),
          ),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(
                icon: Icon(CupertinoIcons.flame),
                selectedIcon: Icon(CupertinoIcons.flame_fill),
                label: '운동',
              ),
              NavigationDestination(
                icon: Icon(CupertinoIcons.person_crop_circle),
                selectedIcon: Icon(CupertinoIcons.person_crop_circle_fill),
                label: '프로필',
              ),
              NavigationDestination(
                icon: Icon(CupertinoIcons.calendar),
                selectedIcon: Icon(CupertinoIcons.calendar_today),
                label: '캘린더',
              ),
            ],
            selectedIndex: 0,
            onDestinationSelected: (index) {
              if (index == 1) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) =>
                          ProfileScreen(selectedDate: widget.selectedDate)),
                );
              } else if (index == 2) {
                Navigator.pop(context);
              }
            },
          ),
          floatingActionButton: Hero(
            tag: 'workout-add-exercise',
            child: CasualTextureButton(
              onPressed: _addWorkout,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded),
                  SizedBox(width: 8),
                  Text('운동 추가'),
                ],
              ),
            ),
          ),
        ),
        const RestFabOverlay(),
      ],
    );
  }

  Future<void> _addWorkout() async {
    try {
      final Exercise? selectedExercise = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => const SelectExerciseScreen(),
        ),
      );

      if (selectedExercise != null) {
        final addMode = await _showAddModeSheet(selectedExercise);
        if (addMode == null) return;

        if (addMode == _WorkoutAddMode.single) {
          await _addSingleWorkout(selectedExercise);
          return;
        }

        final secondExercise = await Navigator.push<Exercise>(
          context,
          MaterialPageRoute(
            builder: (context) => SelectExerciseScreen(
              title: '세트 운동 만들기',
              helperText:
                  '첫 운동: ${selectedExercise.name}\n함께 묶을 두 번째 운동을 선택하세요.',
            ),
          ),
        );

        if (secondExercise == null) return;

        await _addWorkoutGroup(
          first: selectedExercise,
          second: secondExercise,
        );
      }
    } catch (e) {
      debugPrint('Error adding workout: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('운동을 추가하는 중 문제가 생겼어요.')),
        );
      }
    }
  }

  Future<void> _addSingleWorkout(Exercise exercise) async {
    setState(() {
      _workouts.add(_createWorkoutRecord(exercise));
    });
    await _saveWorkouts();
  }

  WorkoutRecord _createWorkoutRecord(
    Exercise exercise, {
    String? groupId,
    String? groupType,
    String? groupLabel,
    int? groupOrder,
  }) {
    return WorkoutRecord(
      id: DateTime.now().microsecondsSinceEpoch + (_workouts.length * 10),
      name: exercise.name,
      imagePath: exercise.imagePath,
      sets: exercise.sets,
      weight: exercise.weight,
      timestamp: DateTime.now(),
      sessionIndex: _tabController.index + 1,
      equipment: exercise.equipment,
      bodyPart: exercise.bodyPart,
      groupId: groupId,
      groupType: groupType,
      groupLabel: groupLabel,
      groupOrder: groupOrder,
    );
  }

  Future<_WorkoutAddMode?> _showAddModeSheet(Exercise exercise) async {
    return showModalBottomSheet<_WorkoutAddMode>(
      context: context,
      backgroundColor: Theme.of(context).bottomSheetTheme.backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.name,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  '어떤 방식으로 추가할까요?',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.color
                            ?.withValues(alpha: 0.68),
                      ),
                ),
                const SizedBox(height: 18),
                _buildAddModeTile(
                  mode: _WorkoutAddMode.single,
                  icon: Icons.add_circle_outline_rounded,
                  title: '일반 추가',
                  subtitle: '단일 운동으로 바로 추가',
                ),
                const SizedBox(height: 10),
                _buildAddModeTile(
                  mode: _WorkoutAddMode.setWorkout,
                  icon: Icons.link_rounded,
                  title: '세트 운동',
                  subtitle: '다른 운동 1개와 묶어서 추가',
                  accentColor: workoutGroupAccentColor,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAddModeTile({
    required _WorkoutAddMode mode,
    required IconData icon,
    required String title,
    required String subtitle,
    Color? accentColor,
  }) {
    final color = accentColor ?? Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.pop(context, mode),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.appGroupedSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.16)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.color
                              ?.withValues(alpha: 0.72),
                        ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: Theme.of(context).iconTheme.color?.withValues(alpha: 0.54),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addWorkoutGroup({
    required Exercise first,
    required Exercise second,
  }) async {
    final groupId = DateTime.now().microsecondsSinceEpoch.toString();
    final label = _nextGroupLabel();

    setState(() {
      _workouts.addAll([
        _createWorkoutRecord(
          first,
          groupId: groupId,
          groupType: WorkoutGroupType.setWorkout,
          groupLabel: label,
          groupOrder: 0,
        ),
        _createWorkoutRecord(
          second,
          groupId: groupId,
          groupType: WorkoutGroupType.setWorkout,
          groupLabel: label,
          groupOrder: 1,
        ),
      ]);
    });
    await _seedExerciseSetsForToday(first);
    await _seedExerciseSetsForToday(second);
    await _saveWorkouts();
  }

  Future<void> _seedExerciseSetsForToday(Exercise exercise) async {
    final dateStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    final key = 'exercise_sets_${exercise.name}_$dateStr';
    if ((_prefs.getStringList(key) ?? const <String>[]).isNotEmpty) return;

    final previousSets = await _loadLatestSingleExerciseSets(exercise.name);
    final seededSets = previousSets.isNotEmpty
        ? previousSets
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
            exercise.sets.clamp(1, 20),
            (_) => ExerciseSet(
              weight: exercise.weight,
              reps: 12,
              restTime: const Duration(minutes: 1),
              bodyWeight: exercise.isAssisted ? 70.0 : null,
              assistedWeight: exercise.isAssisted ? 0.0 : null,
            ),
          );

    await _prefs.setStringList(
      key,
      seededSets.map((set) => jsonEncode(set.toJson())).toList(),
    );
    await _updateRecordedDatesForExercise(exercise.name, seededSets.isNotEmpty);
  }

  Future<List<ExerciseSet>> _loadLatestSingleExerciseSets(
    String exerciseName,
  ) async {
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

      final setsKey = 'exercise_sets_${exerciseName}_$dateStr';
      final setsJson = _prefs.getStringList(setsKey) ?? const <String>[];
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
      if (sets.isNotEmpty) return sets;
    }

    return const <ExerciseSet>[];
  }

  Future<void> _updateRecordedDatesForExercise(
    String exerciseName,
    bool hasSets,
  ) async {
    final key = 'recorded_dates_$exerciseName';
    final todayStr = DateFormat('yyyy-MM-dd').format(widget.selectedDate);
    final recordedDates =
        (_prefs.getStringList(key) ?? const <String>[]).toSet();
    if (hasSets) {
      recordedDates.add(todayStr);
    } else {
      recordedDates.remove(todayStr);
    }
    final sorted = recordedDates.where((e) => e.isNotEmpty).toList()..sort();
    await _prefs.setStringList(key, sorted);
  }

  void _deleteWorkout(WorkoutRecord workout) async {
    try {
      setState(() {
        _workouts.removeWhere((w) => w.id == workout.id);
      });
      await _saveWorkouts(triggerSync: true);
    } catch (e) {
      debugPrint('Error deleting workout: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('운동 삭제 중 오류가 발생했습니다: $e')),
        );
      }
    }
  }

  void _deleteWorkoutGroup(List<WorkoutRecord> workouts) async {
    try {
      final ids = workouts.map((w) => w.id).toSet();
      setState(() {
        _workouts.removeWhere((w) => ids.contains(w.id));
      });
      await _saveWorkouts(triggerSync: true);
    } catch (e) {
      debugPrint('Error deleting workout group: $e');
    }
  }

  Widget _buildSingleWorkoutCard(WorkoutRecord workout) {
    final sessionOrder = _workouts
            .where((item) => item.sessionIndex == workout.sessionIndex)
            .toList()
            .indexWhere((item) => item.id == workout.id) +
        1;
    final accent = _editorialAccent(context);

    return CasualTextureSurface(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      color: context.appGroupedSurface,
      borderRadius: 4,
      borderColor: context.appSeparator,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () async {
            await openExerciseDetail(
              context: context,
              exerciseName: workout.name,
              selectedDate: widget.selectedDate,
              initialWeight: workout.weight.toInt(),
              initialSets: workout.sets,
              recordDay: _recordDay,
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ExerciseArt(
                              exerciseName: workout.name,
                              equipment: workout.equipment,
                              height: 72,
                              borderRadius:
                                  const BorderRadius.all(Radius.circular(4)),
                            ),
                          ),
                          Positioned(
                            left: 4,
                            bottom: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: Text(
                                sessionOrder.toString().padLeft(2, '0'),
                                style: TextStyle(
                                  color: _editorialOnAccent(context),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            workout.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  color: _editorialInk(context),
                                  fontWeight: FontWeight.w900,
                                  height: 1.05,
                                  letterSpacing: -0.7,
                                ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 7),
                          Text(
                            [
                              if (workout.bodyPart?.isNotEmpty == true)
                                workout.bodyPart!,
                              if (workout.equipment.isNotEmpty)
                                workout.equipment,
                            ].isEmpty
                                ? 'WORKOUT RECORD'
                                : [
                                    if (workout.bodyPart?.isNotEmpty == true)
                                      workout.bodyPart!,
                                    if (workout.equipment.isNotEmpty)
                                      workout.equipment,
                                  ].join('  /  '),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: context.appSecondaryText,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.drag_indicator_rounded,
                      color: Theme.of(context)
                          .iconTheme
                          .color
                          ?.withValues(alpha: 0.48),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: _workoutSoftSurface(context),
                    border: Border(
                      top: BorderSide(color: context.appSeparator),
                      bottom: BorderSide(color: context.appSeparator),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      FutureBuilder<List<dynamic>>(
                        future: _getSetInfo(workout.name, widget.selectedDate),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) {
                            return Text(
                              '세트 정보를 불러오는 중...',
                              style: Theme.of(context).textTheme.bodySmall,
                            );
                          }
                          final sets = snapshot.data![0] as int;
                          final completed = snapshot.data![1] as int;
                          return Text(
                            'PROGRESS  $completed / $sets SETS',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: _editorialInk(context),
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                          );
                        },
                      ),
                      TextButton(
                        onPressed: () => _deleteWorkout(workout),
                        style: TextButton.styleFrom(
                          foregroundColor: accent,
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('REMOVE'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupedWorkoutCard(List<WorkoutRecord> workouts) {
    final first = workouts.first;
    final accent = _editorialAccent(context);
    final label = workoutGroupDisplayLabel(first.groupType);
    final groupBadge = first.groupLabel != null ? ' ${first.groupLabel}' : '';

    return CasualTextureSurface(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      color: context.appGroupedSurface,
      borderRadius: 4,
      borderColor: accent.withValues(alpha: 0.72),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () async {
            await openGroupedExerciseDetail(
              context: context,
              workouts: workouts,
              selectedDate: widget.selectedDate,
              recordDay: _recordDay,
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(
                          color: accent,
                        ),
                      ),
                      child: Text(
                        '$label$groupBadge',
                        style: TextStyle(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF221A13)
                              : Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.drag_indicator_rounded,
                      color: Theme.of(context)
                          .iconTheme
                          .color
                          ?.withValues(alpha: 0.48),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ...workouts.asMap().entries.map((entry) {
                  final index = entry.key;
                  final workout = entry.value;
                  return Padding(
                    padding: EdgeInsets.only(
                        bottom: index == workouts.length - 1 ? 0 : 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: _workoutSoftSurface(context),
                        border: Border(
                          left: BorderSide(
                            color: accent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 72,
                            height: 72,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: ExerciseArt(
                                    exerciseName: workout.name,
                                    equipment: workout.equipment,
                                    height: 72,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(4),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                    child: Text(
                                      '${first.groupLabel ?? ''}${index + 1}',
                                      style: TextStyle(
                                        color: _editorialOnAccent(context),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  workout.name,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        color: _editorialInk(context),
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.3,
                                      ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  workout.equipment.isNotEmpty
                                      ? workout.equipment
                                      : (workout.bodyPart ?? '라운드 기록 열기'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: context.appSecondaryText,
                                        fontWeight: FontWeight.w600,
                                      ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          FutureBuilder<List<dynamic>>(
                            future:
                                _getSetInfo(workout.name, widget.selectedDate),
                            builder: (context, snapshot) {
                              if (!snapshot.hasData) {
                                return const SizedBox.shrink();
                              }
                              final sets = snapshot.data![0] as int;
                              final completed = snapshot.data![1] as int;
                              return Text(
                                '$completed/$sets',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      color: _editorialInk(context),
                                      fontWeight: FontWeight.w900,
                                    ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${workouts.map((w) => w.name).join(' · ')}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.color
                                  ?.withValues(alpha: 0.72),
                            ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: () => _deleteWorkoutGroup(workouts),
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('REMOVE SET'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 운동별 세트 정보 불러오기
  Future<List<dynamic>> _getSetInfo(String exerciseName, DateTime date) async {
    final prefs = await SharedPreferences.getInstance();
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    final key = 'exercise_sets_${exerciseName}_$dateStr';
    final setsJson = prefs.getStringList(key) ?? [];
    int total = setsJson.length;
    int completed = 0;
    for (final jsonStr in setsJson) {
      try {
        final set = jsonDecode(jsonStr);
        if (set['isCompleted'] == true) completed++;
      } catch (_) {}
    }
    return [total, completed];
  }

  // 완료 세트의 총 시간(분), 완료 세트 수, 완료 세트 무게(톤) 반환
  Future<List<dynamic>> _getCompletedSetStats(
      List<WorkoutRecord> workouts) async {
    final prefs = await SharedPreferences.getInstance();
    int totalSeconds = 0;
    int completedSets = 0;
    double totalWeight = 0.0;
    for (final workout in workouts) {
      final dateStr = DateFormat('yyyy-MM-dd').format(workout.timestamp);
      final key = 'exercise_sets_${workout.name}_$dateStr';
      final setsJson = prefs.getStringList(key) ?? [];
      for (final jsonStr in setsJson) {
        try {
          final set = jsonDecode(jsonStr);
          if (set['isCompleted'] == true) {
            completedSets++;
            // 실제 수행 시간(초)
            if (set['startTime'] != null && set['endTime'] != null) {
              final start = DateTime.tryParse(set['startTime']);
              final end = DateTime.tryParse(set['endTime']);
              if (start != null && end != null) {
                totalSeconds += end.difference(start).inSeconds;
              }
            } else if (set['restTime'] != null) {
              totalSeconds += set['restTime'] as int;
            }
            // 무게(kg) * 횟수
            final weight = (set['weight'] is int)
                ? (set['weight'] as int).toDouble()
                : (set['weight'] is double)
                    ? set['weight']
                    : double.tryParse(set['weight'].toString()) ?? 0.0;
            final reps = set['reps'] ?? 0;
            totalWeight += weight *
                (reps is int ? reps : int.tryParse(reps.toString()) ?? 0);
          }
        } catch (_) {}
      }
    }
    // kg → 톤
    return [(totalSeconds / 60).round(), completedSets, totalWeight / 1000];
  }

  String _formatWeight(double kg) {
    if (kg < 1000) {
      return '${kg.toStringAsFixed(1)}kg';
    } else {
      return '${(kg / 1000).toStringAsFixed(1)}톤';
    }
  }
}
