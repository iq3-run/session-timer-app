import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';

/// The stored state with the clock needed to read it.
///
/// [timerAt] and [stopwatchAt] express it in wall-clock terms for the `now`
/// given. Ask again on every use: a value held on to would move with a later
/// change of the device clock, which the state itself does not.
@immutable
class TimingView {
  const TimingView({
    required this.state,
    required this.base,
    required this.elapsedMs,
    this.clockChanges = 0,
  });

  final TimingState state;
  final int base;
  final int Function() elapsedMs;

  /// Counts changes of the device clock, so that what was worked out in
  /// wall-clock terms is worked out again.
  final int clockChanges;

  int get t => elapsedMs() + base;

  TimerState timerAt(DateTime now, [int number = 1]) {
    final timer = state.timer(number);
    final deadline = timer.deadlineT;
    return TimerState(
      mode: timer.mode,
      targetEpochMs: deadline == null
          ? null
          : now.millisecondsSinceEpoch + deadline - t,
    );
  }

  StopwatchState stopwatchAt(DateTime now) {
    final stopwatch = state.stopwatch;
    final elapsed = stopwatch.elapsedMsAt(t);
    if (!stopwatch.isRunning) {
      return StopwatchState(
        accumulatedMs: elapsed,
        lapStartMs: stopwatch.lapStartMs,
      );
    }
    return StopwatchState(
      runningSinceEpochMs: now.millisecondsSinceEpoch - elapsed,
      lapStartMs: stopwatch.lapStartMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TimingView &&
      other.base == base &&
      other.clockChanges == clockChanges &&
      jsonEncode(other.state.toJson()) == jsonEncode(state.toJson());

  @override
  int get hashCode =>
      Object.hash(base, clockChanges, jsonEncode(state.toJson()));
}
