import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:body_calendar/core/utils/ticker.dart';

part 'timer_event.dart';
part 'timer_state.dart';

class TimerBloc extends Bloc<TimerEvent, TimerState> {
  final Ticker _ticker;
  final DateTime Function() _now;
  StreamSubscription<int>? _tickerSubscription;

  String? exerciseName;
  DateTime? selectedDate;
  String? ownerId;
  GroupTimerNavigationContext? groupNavigationContext;
  DateTime? _expiresAt; // Internal tracking of expiration time

  TimerBloc({required Ticker ticker, DateTime Function()? now})
      : _ticker = ticker,
        _now = now ?? DateTime.now,
        super(const TimerInitial(0)) {
    on<TimerStarted>(_onStarted);
    on<TimerPaused>(_onPaused);
    on<TimerResumed>(_onResumed);
    on<TimerReset>(_onReset);
    on<TimerDurationUpdated>(_onDurationUpdated);
    on<TimerRestored>(_onRestored);
    on<_TimerTicked>(_onTicked);
  }

  @override
  Future<void> close() {
    _tickerSubscription?.cancel();
    return super.close();
  }

  void _onStarted(TimerStarted event, Emitter<TimerState> emit) {
    _tickerSubscription?.cancel();
    final duration = event.duration < 0 ? 0 : event.duration;
    _expiresAt = _now().add(Duration(seconds: duration));
    exerciseName = event.exerciseName;
    selectedDate = event.selectedDate;
    ownerId = event.ownerId;
    groupNavigationContext = event.groupNavigationContext;
    if (duration == 0) {
      emit(const TimerRunComplete());
      return;
    }
    emit(TimerRunInProgress(duration, duration, expiresAt: _expiresAt));
    _restartTicker(duration);
  }

  void _onPaused(TimerPaused event, Emitter<TimerState> emit) {
    if (state is TimerRunInProgress) {
      _tickerSubscription?.pause();
      // When paused, we lose the "flow". If needed to resume correctly, we might need to adjust logic.
      // But user requirement is mainly about background resilience.
      // For simple pause:
      emit(TimerRunPause(
          state.duration, (state as TimerRunInProgress).initialDuration));
    }
  }

  void _onResumed(TimerResumed event, Emitter<TimerState> emit) {
    if (state is TimerRunPause) {
      final remaining = state.duration;
      _expiresAt = _now().add(Duration(seconds: remaining));
      _restartTicker(remaining);

      emit(TimerRunInProgress(
          state.duration, (state as TimerRunPause).initialDuration,
          expiresAt: _expiresAt));
    }
  }

  void _onReset(TimerReset event, Emitter<TimerState> emit) {
    _tickerSubscription?.cancel();
    _expiresAt = null;
    emit(const TimerInitial(0));
    exerciseName = null;
    selectedDate = null;
    ownerId = null;
    groupNavigationContext = null;
  }

  void _onDurationUpdated(
      TimerDurationUpdated event, Emitter<TimerState> emit) {
    if (state is TimerRunInProgress) {
      final oldState = state as TimerRunInProgress;
      final delta = event.duration - oldState.initialDuration;
      final adjustedRemaining =
          (oldState.duration + delta).clamp(0, event.duration);

      _expiresAt = _now().add(Duration(seconds: adjustedRemaining));
      _restartTicker(adjustedRemaining);
      emit(
        TimerRunInProgress(
          adjustedRemaining,
          event.duration,
          expiresAt: _expiresAt,
        ),
      );
    } else if (state is TimerRunPause) {
      final oldState = state as TimerRunPause;
      final delta = event.duration - oldState.initialDuration;
      final adjustedRemaining =
          (oldState.duration + delta).clamp(0, event.duration);
      emit(TimerRunPause(adjustedRemaining, event.duration));
    }
  }

  void _onRestored(TimerRestored event, Emitter<TimerState> emit) {
    _tickerSubscription?.cancel();
    final remaining = event.remainingDuration < 0 ? 0 : event.remainingDuration;
    final initialDuration =
        event.initialDuration < remaining ? remaining : event.initialDuration;
    exerciseName = event.exerciseName;
    selectedDate = event.selectedDate;
    ownerId = event.ownerId;
    groupNavigationContext = event.groupNavigationContext;

    if (remaining == 0) {
      _expiresAt = null;
      emit(const TimerRunComplete());
      return;
    }
    if (event.isPaused) {
      _expiresAt = null;
      emit(TimerRunPause(remaining, initialDuration));
      return;
    }

    _expiresAt = _now().add(Duration(seconds: remaining));
    emit(
      TimerRunInProgress(
        remaining,
        initialDuration,
        expiresAt: _expiresAt,
      ),
    );
    _restartTicker(remaining);
  }

  @visibleForTesting
  static int remainingSeconds(DateTime deadline, DateTime now) =>
      _remainingSeconds(deadline, now);

  static int _remainingSeconds(DateTime deadline, DateTime now) {
    final remainingMicros = deadline.difference(now).inMicroseconds;
    return remainingMicros <= 0 ? 0 : (remainingMicros + 999999) ~/ 1000000;
  }

  void _restartTicker(int ticks) {
    _tickerSubscription?.cancel();
    if (ticks <= 0) return;
    _tickerSubscription = _ticker.tick(ticks: ticks + 1).listen((_) {
      final now = _now();
      if (_expiresAt != null) {
        final remaining = _remainingSeconds(_expiresAt!, now);
        add(_TimerTicked(
            duration: remaining < 0 ? 0 : remaining, expiresAt: _expiresAt));
      }
    });
  }

  void _onTicked(_TimerTicked event, Emitter<TimerState> emit) {
    if (state is! TimerRunInProgress || event.expiresAt != _expiresAt) return;
    int duration = event.duration;

    if (_expiresAt != null) {
      final remaining = _remainingSeconds(_expiresAt!, _now());
      duration = remaining < 0 ? 0 : remaining;
    }

    if (duration == 0) {
      _tickerSubscription?.cancel();
    }

    emit(
      duration > 0
          ? TimerRunInProgress(
              duration,
              (state as TimerRunInProgress).initialDuration,
              expiresAt: _expiresAt,
            )
          : const TimerRunComplete(),
    );
  }
}
