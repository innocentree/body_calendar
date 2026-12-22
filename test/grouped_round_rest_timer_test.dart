import 'dart:convert';

import 'package:body_calendar/core/utils/ticker.dart';
import 'package:body_calendar/features/cloud_sync/data/services/cloud_sync_service.dart';
import 'package:body_calendar/features/calendar/presentation/widgets/rest_fab_overlay.dart';
import 'package:body_calendar/features/timer/bloc/timer_bloc.dart';
import 'package:body_calendar/features/workout/domain/models/exercise.dart';
import 'package:body_calendar/features/workout/domain/models/exercise_category.dart';
import 'package:body_calendar/features/workout/domain/models/exercise_set.dart';
import 'package:body_calendar/features/workout/domain/models/workout_group_type.dart';
import 'package:body_calendar/features/workout/domain/models/workout_record.dart';
import 'package:body_calendar/features/workout/domain/repositories/exercise_repository.dart';
import 'package:body_calendar/features/workout/presentation/screens/exercise_detail_screen.dart';
import 'package:body_calendar/features/workout/presentation/screens/grouped_exercise_detail_screen.dart';
import 'package:body_calendar/features/workout/presentation/widgets/exercise_statistics_popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeExerciseRepository implements ExerciseRepository {
  final Set<String> bodyweightExercises;

  const _FakeExerciseRepository({this.bodyweightExercises = const {}});

  @override
  Future<Exercise?> getExerciseByName(String name) async => Exercise(
        name: name,
        imagePath: '',
        sets: 3,
        weight: 20,
        description: '',
        needsWeight: !bodyweightExercises.contains(name),
      );

  @override
  Future<void> addCustomExercise(Exercise exercise) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCustomExercise(String id) => throw UnimplementedError();

  @override
  Future<List<ExerciseCategory>> getExerciseCategories() =>
      throw UnimplementedError();

  @override
  Future<List<Exercise>> getCustomExercises() => throw UnimplementedError();
}

class _RouteObserver extends NavigatorObserver {
  final pushedNames = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedNames.add(route.settings.name);
    super.didPush(route, previousRoute);
  }
}

Future<void> _scrollUntilBuilt(
  WidgetTester tester,
  Finder target, {
  bool down = true,
}) async {
  for (var attempt = 0; attempt < 12 && target.evaluate().isEmpty; attempt++) {
    await tester.drag(
      find.byType(Scrollable).first,
      Offset(0, down ? -300 : 300),
    );
    await tester.pump();
  }
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pump();
}

Future<List<bool>> _roundExpansionStates(
  WidgetTester tester,
  int roundCount,
) async {
  final listScrollable = find.descendant(
    of: find.byType(ListView),
    matching: find.byType(Scrollable),
  );
  tester.state<ScrollableState>(listScrollable.first).position.jumpTo(0);
  await tester.pump();

  final states = <bool>[];
  for (var i = 0; i < roundCount; i++) {
    await _scrollUntilBuilt(
      tester,
      find.byKey(ValueKey('round-toggle-$i')),
    );
    states.add(find.byKey(ValueKey('round-body-$i')).evaluate().isNotEmpty);
  }
  return states;
}

List<WorkoutRecord> _groupWorkouts(String groupType, DateTime selectedDate) => [
      WorkoutRecord(
        id: 1,
        name: '벤치 프레스',
        sets: 3,
        weight: 20,
        timestamp: selectedDate,
        sessionIndex: 1,
        groupId: 'group-a',
        groupType: groupType,
        groupOrder: 0,
      ),
      WorkoutRecord(
        id: 2,
        name: '덤벨 플라이',
        sets: 3,
        weight: 10,
        timestamp: selectedDate,
        sessionIndex: 1,
        groupId: 'group-a',
        groupType: groupType,
        groupOrder: 1,
      ),
    ];

void main() {
  final selectedDate = DateTime(2026, 9, 17);
  final workouts = _groupWorkouts(
    WorkoutGroupType.legacySuperset,
    selectedDate,
  );

  setUp(() async {
    await GetIt.I.reset();
    final sets = [
      ExerciseSet(
        weight: 20,
        reps: 10,
        restTime: const Duration(seconds: 5),
        isCompleted: true,
      ),
      ExerciseSet(
        weight: 20,
        reps: 10,
        restTime: const Duration(seconds: 7),
        isCompleted: true,
      ),
      ExerciseSet(
        weight: 20,
        reps: 10,
        restTime: const Duration(seconds: 9),
      ),
    ];
    SharedPreferences.setMockInitialValues({
      for (final workout in workouts)
        'exercise_sets_${workout.name}_2026-09-17':
            sets.map((set) => jsonEncode(set.toJson())).toList(),
    });
    final prefs = await SharedPreferences.getInstance();
    GetIt.I.registerSingleton<ExerciseRepository>(_FakeExerciseRepository());
    GetIt.I.registerSingleton<CloudSyncService>(CloudSyncService(prefs));
  });

  tearDown(() => GetIt.I.reset());

  testWidgets(
      'the single header action preserves expansion while starting the timer',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    for (final workout in workouts) {
      final key = 'exercise_sets_${workout.name}_2026-09-17';
      final sets = prefs
          .getStringList(key)!
          .map((raw) => ExerciseSet.fromJson(jsonDecode(raw)))
          .toList();
      sets[1] = sets[1].copyWith(isCompleted: false);
      await prefs.setStringList(
        key,
        sets.map((set) => jsonEncode(set.toJson())).toList(),
      );
    }
    await tester.binding.setSurfaceSize(const Size(400, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var clock = DateTime(2026, 9, 17, 12);
    final timerBloc = TimerBloc(ticker: const Ticker(), now: () => clock);
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 700),
              textScaler: TextScaler.linear(1.6),
            ),
            child: GroupedExerciseDetailScreen(
              workouts: workouts,
              selectedDate: selectedDate,
              recordDay: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final headerAction = find.byKey(const ValueKey('header-round-action'));
    expect(headerAction, findsOneWidget);
    expect(
        find.byKey(const ValueKey('complete-current-round-1')), findsOneWidget);
    final completeButton = find.descendant(
      of: find.byKey(const ValueKey('complete-current-round-1')),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(completeButton, findsOneWidget);
    expect(tester.widget<FilledButton>(completeButton).onPressed, isNotNull);
    expect(
        find.byKey(const ValueKey('complete-current-round-0')), findsNothing);
    expect(
        find.byKey(const ValueKey('complete-current-round-2')), findsNothing);
    expect(find.byKey(const ValueKey('round-action-0')), findsNothing);
    expect(find.byKey(const ValueKey('round-action-1')), findsNothing);
    expect(find.byKey(const ValueKey('round-action-2')), findsNothing);
    final expansionBeforeCompletion = await _roundExpansionStates(tester, 3);
    expect(expansionBeforeCompletion, [false, true, false]);
    await _scrollUntilBuilt(tester, headerAction, down: false);
    final originalRect = tester.getRect(headerAction);

    await tester.tap(find.byKey(const ValueKey('complete-current-round-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(timerBloc.state, isA<TimerRunInProgress>());
    expect(timerBloc.state.duration, 7);
    expect(
      timerBloc.ownerId,
      GroupedExerciseDetailScreen.timerOwnerId(
        groupId: 'group-a',
        selectedDate: selectedDate,
        roundIndex: 1,
      ),
    );
    expect(
      timerBloc.groupNavigationContext,
      const GroupTimerNavigationContext(
        groupId: 'group-a',
        sessionIndex: 1,
        recordDay: 1,
      ),
    );
    expect(find.byKey(const ValueKey('header-round-rest-timer-1')),
        findsOneWidget);
    expect(
      await _roundExpansionStates(tester, 3),
      expansionBeforeCompletion,
    );
    await _scrollUntilBuilt(tester, headerAction, down: false);
    expect(find.text('3/3'), findsOneWidget);
    expect(tester.getRect(headerAction), originalRect);
    final gauge = find.byKey(const ValueKey('round-timer-gauge'));
    final initialGaugeWidth = tester.getSize(gauge).width;
    expect(initialGaugeWidth, tester.getSize(headerAction).width);
    clock = clock.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final decreasedGaugeWidth = tester.getSize(gauge).width;
    expect(decreasedGaugeWidth, lessThan(initialGaugeWidth));
    for (final workout in workouts) {
      final saved = prefs
          .getStringList('exercise_sets_${workout.name}_2026-09-17')!
          .map((raw) => ExerciseSet.fromJson(jsonDecode(raw)))
          .toList();
      expect(saved[1].isCompleted, isTrue);
    }

    await tester.tap(find.byKey(const ValueKey('round-timer-pause-resume')));
    await tester.pump();
    expect(timerBloc.state, isA<TimerRunPause>());
    final pausedGaugeWidth = tester.getSize(gauge).width;
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getSize(gauge).width, pausedGaugeWidth);

    await tester.tap(find.byKey(const ValueKey('round-timer-pause-resume')));
    await tester.pump();
    expect(timerBloc.state, isA<TimerRunInProgress>());

    await tester.tap(find.byKey(const ValueKey('round-timer-reset')));
    await tester.pump();
    expect(timerBloc.state, isA<TimerInitial>());
    expect(
      await _roundExpansionStates(tester, 3),
      expansionBeforeCompletion,
    );
    await _scrollUntilBuilt(tester, headerAction, down: false);
    expect(
        find.byKey(const ValueKey('complete-current-round-2')), findsOneWidget);
    expect(tester.getRect(headerAction), originalRect);
  });

  for (final groupType in [
    WorkoutGroupType.legacySuperset,
    WorkoutGroupType.legacyCompound,
    WorkoutGroupType.setWorkout,
  ]) {
    testWidgets(
        'collapsed rounds stay collapsed through completion and rest for $groupType',
        (tester) async {
      final timerBloc = TimerBloc(ticker: const Ticker());
      addTearDown(timerBloc.close);

      await tester.pumpWidget(
        BlocProvider.value(
          value: timerBloc,
          child: MaterialApp(
            home: GroupedExerciseDetailScreen(
              workouts: _groupWorkouts(groupType, selectedDate),
              selectedDate: selectedDate,
              recordDay: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('세트 운동'), findsOneWidget);
      final currentToggle = find.byKey(const ValueKey('round-toggle-2'));
      await _scrollUntilBuilt(tester, currentToggle);
      expect(find.byKey(const ValueKey('round-body-2')), findsOneWidget);
      await tester.tap(currentToggle);
      await tester.pump();
      expect(await _roundExpansionStates(tester, 3), [false, false, false]);

      final complete = find.byKey(
        const ValueKey('complete-current-round-2'),
      );
      await _scrollUntilBuilt(tester, complete, down: false);
      await tester.tap(complete);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerBloc.state, isA<TimerRunInProgress>());
      expect(await _roundExpansionStates(tester, 3), [false, false, false]);
      await tester.pump(const Duration(seconds: 1));
      expect(await _roundExpansionStates(tester, 3), [false, false, false]);

      timerBloc.add(const TimerReset());
      await tester.pump();
      expect(await _roundExpansionStates(tester, 3), [false, false, false]);
    });
  }

  testWidgets('compact mode keeps only the current round open', (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker());
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('round-body-0')), findsNothing);
    await _scrollUntilBuilt(
      tester,
      find.byKey(const ValueKey('round-toggle-1')),
    );
    expect(find.byKey(const ValueKey('round-body-1')), findsNothing);
    await _scrollUntilBuilt(
      tester,
      find.byKey(const ValueKey('round-body-2')),
    );
    expect(find.byKey(const ValueKey('round-body-2')), findsOneWidget);
    expect(find.textContaining('벤치 프레스 20.0kg×10'), findsWidgets);

    final expandAll = find.byKey(const ValueKey('expand-all-rounds'));
    await _scrollUntilBuilt(tester, expandAll, down: false);
    await tester.tap(expandAll);
    await tester.pump();
    expect(find.byKey(const ValueKey('compact-rounds')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('compact-rounds')));
    await tester.pump();
    expect(find.byKey(const ValueKey('round-body-0')), findsNothing);
  });

  testWidgets('manual expansion survives set edits and timer ticks',
      (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker());
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstToggle = find.byKey(const ValueKey('round-toggle-0'));
    await tester.scrollUntilVisible(
      firstToggle,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(firstToggle);
    await tester.pump();
    final firstBody = find.byKey(const ValueKey('round-body-0'));
    expect(firstBody, findsOneWidget);

    final firstCard = find.byKey(const ValueKey('exercise-round-card-0-1'));
    final increaseWeight = find
        .descendant(
          of: firstCard,
          matching: find.byIcon(Icons.add_circle_outline),
        )
        .first;
    await tester.ensureVisible(increaseWeight);
    await tester.tap(increaseWeight);
    await tester.pumpAndSettle();
    expect(firstBody, findsOneWidget);

    final currentToggle = find.byKey(const ValueKey('round-toggle-2'));
    await _scrollUntilBuilt(tester, currentToggle);
    expect(find.byKey(const ValueKey('round-body-2')), findsNothing);
    await tester.tap(currentToggle);
    await tester.pump();
    expect(find.byKey(const ValueKey('round-body-2')), findsOneWidget);
    expect(firstBody, findsNothing);
    await _scrollUntilBuilt(tester, firstToggle, down: false);
    await tester.tap(firstToggle);
    await tester.pump();
    expect(find.byKey(const ValueKey('round-body-2')), findsNothing);

    timerBloc.add(TimerStarted(
      duration: 5,
      exerciseName: '그룹',
      selectedDate: selectedDate,
      ownerId: GroupedExerciseDetailScreen.timerOwnerId(
        groupId: 'group-a',
        selectedDate: selectedDate,
        roundIndex: 2,
      ),
      groupNavigationContext: const GroupTimerNavigationContext(
        groupId: 'group-a',
        sessionIndex: 1,
        recordDay: 1,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(firstBody, findsOneWidget);
    expect(find.byKey(const ValueKey('round-body-2')), findsNothing);
    timerBloc.add(const TimerReset());
    await tester.pump();
    expect(find.byKey(const ValueKey('round-body-2')), findsNothing);
  });

  testWidgets('completed timers do not keep a round expanded', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    for (final workout in workouts) {
      final key = 'exercise_sets_${workout.name}_2026-09-17';
      final sets = prefs
          .getStringList(key)!
          .map((raw) => ExerciseSet.fromJson(jsonDecode(raw)))
          .map((set) => set.copyWith(isCompleted: true))
          .toList();
      await prefs.setStringList(
        key,
        sets.map((set) => jsonEncode(set.toJson())).toList(),
      );
    }
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 0,
        exerciseName: '그룹',
        selectedDate: selectedDate,
        ownerId: GroupedExerciseDetailScreen.timerOwnerId(
          groupId: 'group-a',
          selectedDate: selectedDate,
          roundIndex: 1,
        ),
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(timerBloc.state, isA<TimerRunComplete>());
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('round-body-$i')), findsNothing);
    }
  });

  testWidgets('undo, add, and delete keep round expansion indexes correct',
      (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker());
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final undoFirst = find.byKey(const ValueKey('undo-round-completion-0'));
    await tester.scrollUntilVisible(
      undoFirst,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(undoFirst);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('round-body-0')), findsOneWidget);

    final expandAllAfterUndo = find.byKey(const ValueKey('expand-all-rounds'));
    await _scrollUntilBuilt(tester, expandAllAfterUndo, down: false);
    await tester.tap(expandAllAfterUndo);
    await tester.pump();
    final deleteFirst = find.byKey(const ValueKey('delete-round-0'));
    await tester.ensureVisible(deleteFirst);
    await tester.tap(deleteFirst);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('round-body-0')), findsOneWidget);
    await _scrollUntilBuilt(
      tester,
      find.byKey(const ValueKey('round-body-1')),
    );
    expect(find.byKey(const ValueKey('round-body-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('round-container-2')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('add-round')));
    await tester.pumpAndSettle();
    await _scrollUntilBuilt(
      tester,
      find.byKey(const ValueKey('round-body-2')),
    );
    expect(find.byKey(const ValueKey('round-body-2')), findsOneWidget);
  });

  testWidgets(
      'deleting an earlier round preserves the current round manual collapse',
      (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker());
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final currentToggle = find.byKey(const ValueKey('round-toggle-2'));
    await _scrollUntilBuilt(tester, currentToggle);
    expect(find.byKey(const ValueKey('round-body-2')), findsOneWidget);
    await tester.tap(currentToggle);
    await tester.pump();
    expect(find.byKey(const ValueKey('round-body-2')), findsNothing);

    final deleteFirst = find.byKey(const ValueKey('delete-round-0'));
    await _scrollUntilBuilt(tester, deleteFirst, down: false);
    await tester.tap(deleteFirst);
    await tester.pumpAndSettle();

    final remappedCurrentToggle = find.byKey(const ValueKey('round-toggle-1'));
    await _scrollUntilBuilt(tester, remappedCurrentToggle);
    expect(find.byKey(const ValueKey('round-body-1')), findsNothing);
    expect(find.byKey(const ValueKey('round-container-2')), findsNothing);
  });

  testWidgets('exercise statistics expose metrics for exact exercise names',
      (tester) async {
    await GetIt.I.unregister<ExerciseRepository>();
    GetIt.I.registerSingleton<ExerciseRepository>(
      const _FakeExerciseRepository(bodyweightExercises: {'덤벨 플라이'}),
    );
    final timerBloc = TimerBloc(ticker: const Ticker());
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final weighted = find.byKey(const ValueKey('exercise-statistics-1'));
    await tester.scrollUntilVisible(
      weighted,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(weighted);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('exercise-statistics-1-maxWeight')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('exercise-statistics-1-oneRM')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('exercise-statistics-1-volume')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('exercise-statistics-1-maxWeight')),
    );
    await tester.pumpAndSettle();
    final weightedPopup = tester.widget<ExerciseStatisticsPopup>(
      find.byType(ExerciseStatisticsPopup),
    );
    expect(weightedPopup.exerciseName, '벤치 프레스');
    expect(weightedPopup.type, ExerciseStatisticType.maxWeight);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();

    final bodyweight = find.byKey(const ValueKey('exercise-statistics-2'));
    await tester.tap(bodyweight);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('exercise-statistics-2-maxReps')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('exercise-statistics-2-totalReps')),
      findsOneWidget,
    );
  });

  testWidgets('a timer owned by another date does not appear in this group',
      (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 30,
        exerciseName: '다른 운동',
        selectedDate: selectedDate.add(const Duration(days: 1)),
        ownerId: GroupedExerciseDetailScreen.timerOwnerId(
          groupId: 'group-a',
          selectedDate: selectedDate.add(const Duration(days: 1)),
          roundIndex: 1,
        ),
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: GroupedExerciseDetailScreen(
            workouts: workouts,
            selectedDate: selectedDate,
            recordDay: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('header-round-rest-timer-1')), findsNothing);
    expect(
        find.byKey(const ValueKey('complete-current-round-2')), findsOneWidget);
    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  testWidgets('very narrow timer actions stack without overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 10800,
        exerciseName: '그룹',
        selectedDate: selectedDate,
        ownerId: GroupedExerciseDetailScreen.timerOwnerId(
          groupId: 'group-a',
          selectedDate: selectedDate,
          roundIndex: 1,
        ),
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
            ),
            child: GroupedExerciseDetailScreen(
              workouts: workouts,
              selectedDate: selectedDate,
              recordDay: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('header-round-action'));
    final status = find.byKey(const ValueKey('header-round-status'));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(action).width, greaterThan(120));
    expect(
      tester.getTopRight(status).dx,
      closeTo(
        tester
            .getTopRight(
              find.byKey(const ValueKey('header-action-status-row')),
            )
            .dx,
        0.01,
      ),
    );
    expect(tester.getTopLeft(action).dy, tester.getTopLeft(status).dy);
    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  for (final width in [400.0, 320.0]) {
    testWidgets('expanded exercise cards fit at ${width.toInt()}px',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final timerBloc = TimerBloc(ticker: const Ticker());
      addTearDown(timerBloc.close);

      await tester.pumpWidget(
        BlocProvider.value(
          value: timerBloc,
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 700),
                textScaler: TextScaler.linear(width == 320 ? 1.6 : 1),
              ),
              child: GroupedExerciseDetailScreen(
                workouts: workouts,
                selectedDate: selectedDate,
                recordDay: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(
        const ValueKey('exercise-round-card-0-1'),
      );
      final toggle = find.byKey(const ValueKey('round-toggle-0'));
      await tester.scrollUntilVisible(
        toggle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(toggle);
      await tester.pump();
      await tester.scrollUntilVisible(
        card,
        300,
        scrollable: find.byType(Scrollable).first,
      );

      final round = find.byKey(const ValueKey('round-container-0'));
      final secondCard = find.byKey(
        const ValueKey('exercise-round-card-0-2'),
      );
      final roundRect = tester.getRect(round);
      final cardRect = tester.getRect(card);

      expect(tester.takeException(), isNull);
      expect(cardRect.left, closeTo(roundRect.left + 10, 1.01));
      expect(cardRect.right, closeTo(roundRect.right - 10, 1.01));
      expect(tester.getRect(secondCard).right, closeTo(cardRect.right, 0.01));
      expect(find.byKey(const ValueKey('round-rest-0')), findsOneWidget);
      expect(cardRect.width, greaterThan(width - 100));
    });
  }

  testWidgets('rest FAB opens the stored owning group in group order',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final unrelatedWorkouts = [
      WorkoutRecord(
        id: 3,
        name: '스쿼트',
        sets: 3,
        weight: 40,
        timestamp: selectedDate,
        sessionIndex: 1,
        groupId: 'other-group',
        groupOrder: 0,
      ),
      WorkoutRecord(
        id: 4,
        name: '데드리프트',
        sets: 3,
        weight: 60,
        timestamp: selectedDate,
        sessionIndex: 2,
        groupId: 'group-a',
        groupOrder: 0,
      ),
    ];
    await prefs.setStringList(
      'workouts_2026-09-17',
      [...workouts.reversed, ...unrelatedWorkouts]
          .map((workout) => jsonEncode(workout.toJson()))
          .toList(),
    );
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 30,
        exerciseName: '벤치 프레스 · 덤벨 플라이',
        selectedDate: selectedDate,
        ownerId: 'group:group-a:2026-09-17:round:1',
        groupNavigationContext: GroupTimerNavigationContext(
          groupId: 'group-a',
          sessionIndex: 1,
          recordDay: 4,
        ),
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: const MaterialApp(
          home: Scaffold(body: Stack(children: [RestFabOverlay()])),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rest-fab-overlay')));
    await tester.pumpAndSettle();

    final screen = tester.widget<GroupedExerciseDetailScreen>(
      find.byType(GroupedExerciseDetailScreen),
    );
    expect(screen.workouts.map((workout) => workout.id), [1, 2]);
    expect(screen.selectedDate, selectedDate);
    expect(screen.recordDay, 4);
    expect(find.byType(ExerciseDetailScreen), findsNothing);
    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  testWidgets('rest FAB keeps solo timers on the exercise detail route',
      (tester) async {
    final routeObserver = _RouteObserver();
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 30,
        exerciseName: '벤치 프레스',
        selectedDate: selectedDate,
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: MaterialApp(
          navigatorObservers: [routeObserver],
          home: const Scaffold(body: Stack(children: [RestFabOverlay()])),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('rest-fab-overlay')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rest-fab-overlay')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(routeObserver.pushedNames.last, '/exercise_detail');
    expect(find.byType(GroupedExerciseDetailScreen), findsNothing);
    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  testWidgets('rest FAB fits 320px at 1.6x text scale above one minute',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 125,
        exerciseName: '벤치 프레스',
        selectedDate: selectedDate,
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.6),
            ),
            child: Scaffold(body: Stack(children: [RestFabOverlay()])),
          ),
        ),
      ),
    );
    await tester.pump();

    final fabFinder = find.byKey(const ValueKey('rest-fab-overlay'));
    final timeFinder = find.text('2:05');
    expect(fabFinder, findsOneWidget);
    expect(timeFinder, findsOneWidget);
    expect(tester.getSize(fabFinder), const Size(128, 60));

    final fabRect = tester.getRect(fabFinder);
    final timeRect = tester.getRect(timeFinder);
    expect(fabRect.left, greaterThanOrEqualTo(0));
    expect(fabRect.right, lessThanOrEqualTo(320));
    expect(timeRect.left, greaterThanOrEqualTo(fabRect.left));
    expect(timeRect.right, lessThanOrEqualTo(fabRect.right));
    expect(timeRect.top, greaterThanOrEqualTo(fabRect.top));
    expect(timeRect.bottom, lessThanOrEqualTo(fabRect.bottom));
    expect(tester.takeException(), isNull);

    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  testWidgets('rest FAB stays put when its group was deleted', (tester) async {
    final timerBloc = TimerBloc(ticker: const Ticker())
      ..add(TimerStarted(
        duration: 30,
        exerciseName: '삭제된 그룹',
        selectedDate: selectedDate,
        groupNavigationContext: GroupTimerNavigationContext(
          groupId: 'deleted-group',
          sessionIndex: 1,
          recordDay: 1,
        ),
      ));
    addTearDown(timerBloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: timerBloc,
        child: const MaterialApp(
          home: Scaffold(body: Stack(children: [RestFabOverlay()])),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rest-fab-overlay')));
    await tester.pumpAndSettle();

    expect(find.byType(GroupedExerciseDetailScreen), findsNothing);
    expect(find.byType(ExerciseDetailScreen), findsNothing);
    expect(find.text('이 그룹 운동을 찾을 수 없어요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('rest-fab-overlay')), findsOneWidget);
    timerBloc.add(const TimerReset());
    await tester.pump();
  });

  test('zero-duration timers complete immediately and keep ownership',
      () async {
    final bloc = TimerBloc(ticker: const Ticker());
    addTearDown(bloc.close);
    bloc.add(TimerStarted(
      duration: 0,
      exerciseName: '그룹',
      selectedDate: selectedDate,
      ownerId: 'owner',
    ));
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state, isA<TimerRunComplete>());
    expect(bloc.ownerId, 'owner');
  });

  test('solo starts and resets clear group navigation metadata', () async {
    final bloc = TimerBloc(ticker: const Ticker());
    addTearDown(bloc.close);
    bloc.add(TimerStarted(
      duration: 0,
      exerciseName: '그룹',
      selectedDate: selectedDate,
      groupNavigationContext: const GroupTimerNavigationContext(
        groupId: 'group-a',
        sessionIndex: 1,
        recordDay: 1,
      ),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.groupNavigationContext, isNotNull);

    bloc.add(TimerStarted(
      duration: 0,
      exerciseName: '단독',
      selectedDate: selectedDate,
    ));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.groupNavigationContext, isNull);

    bloc.add(TimerStarted(
      duration: 0,
      exerciseName: '그룹',
      selectedDate: selectedDate,
      groupNavigationContext: const GroupTimerNavigationContext(
        groupId: 'group-a',
        sessionIndex: 1,
        recordDay: 1,
      ),
    ));
    await Future<void>.delayed(Duration.zero);
    bloc.add(const TimerReset());
    await Future<void>.delayed(Duration.zero);
    expect(bloc.groupNavigationContext, isNull);
  });
}
