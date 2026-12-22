import 'package:body_calendar/core/utils/ticker.dart';
import 'package:body_calendar/features/timer/bloc/timer_bloc.dart';
import 'package:body_calendar/features/timer/presentation/rest_timer_cue_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final selectedDate = DateTime(2026, 10, 1);

  test('remaining seconds reach zero only at the deadline', () {
    final deadline = DateTime(2026, 10, 1, 12);
    int remaining(int microsecondsBefore) => TimerBloc.remainingSeconds(
          deadline,
          deadline.subtract(Duration(microseconds: microsecondsBefore)),
        );
    expect(remaining(10000001), 11);
    expect(remaining(10000000), 10);
    expect(remaining(3000000), 3);
    expect(remaining(2000000), 2);
    expect(remaining(1000000), 1);
    expect(remaining(1), 1);
    expect(remaining(0), 0);
    expect(remaining(-1), 0);
  });

  testWidgets('countdown emits each warning at its deadline and completes',
      (tester) async {
    var now = DateTime(2026, 10, 1, 12);
    final bloc = TimerBloc(ticker: const Ticker(), now: () => now);
    addTearDown(bloc.close);
    final cues = <String>[];
    final subscription = bloc.stream.listen((state) {
      final cue = restTimerCueForState(state);
      if (cue != null) cues.add('${state.duration}:$cue');
    });
    addTearDown(subscription.cancel);
    bloc.add(TimerStarted(
      duration: 12,
      exerciseName: 'test',
      selectedDate: selectedDate,
    ));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }
    expect(cues, [
      '10:RestTimerCue.warning',
      '3:RestTimerCue.warning',
      '2:RestTimerCue.warning',
      '1:RestTimerCue.warning',
      '0:RestTimerCue.complete',
    ]);
  });

  group('restTimerCueForState', () {
    test('uses the existing warning seconds and completion cue', () {
      for (final duration in const [10, 3, 2, 1]) {
        expect(
          restTimerCueForState(TimerRunInProgress(duration, 60)),
          RestTimerCue.warning,
        );
      }

      expect(
        restTimerCueForState(const TimerRunInProgress(9, 60)),
        isNull,
      );
      expect(
        restTimerCueForState(const TimerRunComplete()),
        RestTimerCue.complete,
      );
    });

    test('manual reset does not produce a completion cue', () {
      expect(restTimerCueForState(const TimerInitial(0)), isNull);
    });
  });

  group('rest timer cue ownership', () {
    test('a solo timer belongs only to its matching exercise screen', () async {
      final bloc = TimerBloc(ticker: const Ticker());
      addTearDown(bloc.close);
      final nextState = bloc.stream.first;

      bloc.add(
        TimerStarted(
          duration: 30,
          exerciseName: '벤치프레스',
          selectedDate: selectedDate,
        ),
      );
      await nextState;

      expect(
        restTimerBelongsToSoloExercise(
          bloc: bloc,
          exerciseName: '벤치프레스',
          selectedDate: selectedDate,
        ),
        isTrue,
      );
      expect(
        restTimerBelongsToSoloExercise(
          bloc: bloc,
          exerciseName: '스쿼트',
          selectedDate: selectedDate,
        ),
        isFalse,
      );
      expect(
        restTimerBelongsToGroup(
          bloc: bloc,
          groupId: 'group-a',
          sessionIndex: 1,
          recordDay: 2,
          selectedDate: selectedDate,
        ),
        isFalse,
      );
    });

    test('a group timer belongs only to its matching group screen', () async {
      final bloc = TimerBloc(ticker: const Ticker());
      addTearDown(bloc.close);
      final nextState = bloc.stream.first;

      bloc.add(
        TimerStarted(
          duration: 30,
          exerciseName: '스쿼트 · 런지',
          selectedDate: selectedDate,
          ownerId: 'group:group-a:2026-10-01:round:0',
          groupNavigationContext: const GroupTimerNavigationContext(
            groupId: 'group-a',
            sessionIndex: 1,
            recordDay: 2,
          ),
        ),
      );
      await nextState;

      expect(
        restTimerBelongsToGroup(
          bloc: bloc,
          groupId: 'group-a',
          sessionIndex: 1,
          recordDay: 2,
          selectedDate: selectedDate,
        ),
        isTrue,
      );
      expect(
        restTimerBelongsToGroup(
          bloc: bloc,
          groupId: 'group-b',
          sessionIndex: 1,
          recordDay: 2,
          selectedDate: selectedDate,
        ),
        isFalse,
      );
      expect(
        restTimerBelongsToSoloExercise(
          bloc: bloc,
          exerciseName: '스쿼트 · 런지',
          selectedDate: selectedDate,
        ),
        isFalse,
      );
    });
  });
}
