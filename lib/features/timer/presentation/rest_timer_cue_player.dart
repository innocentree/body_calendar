import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:body_calendar/features/timer/bloc/timer_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:vibration/vibration.dart';

enum RestTimerCue { warning, complete }

@visibleForTesting
RestTimerCue? restTimerCueForState(TimerState state) {
  if (state is TimerRunComplete) return RestTimerCue.complete;
  if (state is TimerRunInProgress &&
      const {10, 3, 2, 1}.contains(state.duration)) {
    return RestTimerCue.warning;
  }
  return null;
}

bool restTimerBelongsToSoloExercise({
  required TimerBloc bloc,
  required String exerciseName,
  required DateTime selectedDate,
}) {
  return bloc.ownerId == null &&
      bloc.groupNavigationContext == null &&
      bloc.exerciseName == exerciseName &&
      _isSameDate(bloc.selectedDate, selectedDate);
}

bool restTimerBelongsToGroup({
  required TimerBloc bloc,
  required String groupId,
  required int sessionIndex,
  required int recordDay,
  required DateTime selectedDate,
}) {
  final group = bloc.groupNavigationContext;
  return group != null &&
      group.groupId == groupId &&
      group.sessionIndex == sessionIndex &&
      group.recordDay == recordDay &&
      _isSameDate(bloc.selectedDate, selectedDate);
}

bool _isSameDate(DateTime? first, DateTime second) {
  return first != null &&
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}

class RestTimerCuePlayer {
  final AudioPlayer _warningPlayer = AudioPlayer();
  final AudioPlayer _completePlayer = AudioPlayer();
  Future<void>? _configuration;
  final Set<int> _playedWarnings = {};
  TimerState? _previousState;

  Future<void> configure() => _configuration ??= _configure();

  Future<void> _configure() async {
    try {
      for (final player in [_warningPlayer, _completePlayer]) {
        await player.setPlayerMode(PlayerMode.lowLatency);
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setAudioContext(
          AudioContextConfig(
            route: AudioContextConfigRoute.system,
            duckAudio: true,
          ).build(),
        );
      }
      await _warningPlayer.setSource(AssetSource('sounds/rest_warning.wav'));
      await _completePlayer.setSource(AssetSource('sounds/rest_complete.wav'));
    } catch (error) {
      debugPrint('Failed to configure rest timer cues: $error');
    }
  }

  void handleState(TimerState state) {
    final previous = _previousState;
    if (state is TimerInitial ||
        (state is TimerRunInProgress &&
            (previous == null ||
                previous is TimerInitial ||
                previous is TimerRunComplete ||
                (previous is TimerRunInProgress &&
                    state.duration > previous.duration)))) {
      _playedWarnings.clear();
    }
    _previousState = state;
    final cue = restTimerCueForState(state);
    if (cue == null) return;
    if (cue == RestTimerCue.warning && !_playedWarnings.add(state.duration))
      return;
    if (cue == RestTimerCue.complete && previous is TimerRunComplete) return;
    unawaited(_play(cue));
  }

  Future<void> _play(RestTimerCue cue) async {
    try {
      await configure();
      final player =
          cue == RestTimerCue.warning ? _warningPlayer : _completePlayer;
      await player.stop();
      await player.resume();
      unawaited(
          Vibration.vibrate(duration: cue == RestTimerCue.warning ? 100 : 500));
    } catch (error) {
      debugPrint('Failed to play rest timer cue: $error');
    }
  }

  Future<void> dispose() async {
    await _warningPlayer.dispose();
    await _completePlayer.dispose();
  }
}
