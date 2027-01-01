import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_view.dart';

/// Where the substitute store's `T` is the wall clock, so wall-clock values
/// can be stored as they are.
TimingState _stateOf(Map<int, TimerState> timers, StopwatchState? stopwatch) =>
    TimingState(
      stopwatch: TimedStopwatch(
        accumulatedMs: stopwatch?.accumulatedMs ?? 0,
        runningSinceT: stopwatch?.runningSinceEpochMs,
      ),
      timers: {
        for (final MapEntry(:key, :value) in timers.entries)
          key: TimedTimer(mode: value.mode, deadlineT: value.targetEpochMs),
      },
    );

/// Preference values that seed the substitute store.
Map<String, Object> timingPrefs({
  TimerState? timer,
  Map<int, TimerState> others = const {},
  StopwatchState? stopwatch,
}) => {
  preferencesTimingStoreKey: jsonEncode({
    'schema': 1,
    'storeId': 'preferences',
    'revision': 1,
    'nextSeq': 1,
    'clock': {'base': 0, 'uncertainEpoch': 0},
    'state': _stateOf({1: ?timer, ...others}, stopwatch).toJson(),
    'inbox': <Object?>[],
  }),
};

/// Keeps the timers it was given until [setTimers] replaces them.
class FixedTimingController extends TimingController {
  FixedTimingController(this._view);

  final TimingView _view;

  @override
  Future<TimingView> build() async => _view;

  void setTimers(Map<int, TimerState> timers) => state = AsyncData(
    TimingView(
      state: _stateOf(timers, null),
      base: _view.base,
      elapsedMs: _view.elapsedMs,
    ),
  );
}

/// Timer 1, and [others] by number, read against a clock stopped at [now] so
/// that the targets come out exactly as given.
///
/// [correctedNow] stands for the NTP-corrected clock where a test moves it.
List<Override> fixedTiming(
  TimerState timer, {
  Map<int, TimerState> others = const {},
  DateTime? now,
  DateTime Function()? correctedNow,
}) {
  final at = now ?? DateTime.now();
  return [
    correctedNowProvider.overrideWithValue(correctedNow ?? () => at),
    timingControllerProvider.overrideWith(
      () => FixedTimingController(
        TimingView(
          state: _stateOf({1: timer, ...others}, null),
          base: 0,
          elapsedMs: () => at.millisecondsSinceEpoch,
        ),
      ),
    ),
  ];
}
