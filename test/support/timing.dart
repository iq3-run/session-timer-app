import 'dart:convert';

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
TimingState _stateOf(TimerState? timer, StopwatchState? stopwatch) =>
    TimingState(
      stopwatch: TimedStopwatch(
        accumulatedMs: stopwatch?.accumulatedMs ?? 0,
        runningSinceT: stopwatch?.runningSinceEpochMs,
      ),
      timers: {
        if (timer != null)
          1: TimedTimer(mode: timer.mode, deadlineT: timer.targetEpochMs),
      },
    );

/// Preference values that seed the substitute store.
Map<String, Object> timingPrefs({
  TimerState? timer,
  StopwatchState? stopwatch,
}) => {
  preferencesTimingStoreKey: jsonEncode({
    'schema': 1,
    'storeId': 'preferences',
    'revision': 1,
    'nextSeq': 1,
    'clock': {'base': 0, 'uncertainEpoch': 0},
    'state': _stateOf(timer, stopwatch).toJson(),
    'inbox': <Object?>[],
  }),
};

class _FixedTimingController extends TimingController {
  _FixedTimingController(this._view);

  final TimingView _view;

  @override
  Future<TimingView> build() async => _view;
}

/// A timer that does not change, read against a clock stopped at [now] so
/// that its target comes out exactly as given.
///
/// [correctedNow] stands for the NTP-corrected clock where a test moves it.
List<Override> fixedTiming(
  TimerState timer, {
  DateTime? now,
  DateTime Function()? correctedNow,
}) {
  final at = now ?? DateTime.now();
  return [
    correctedNowProvider.overrideWithValue(correctedNow ?? () => at),
    timingControllerProvider.overrideWith(
      () => _FixedTimingController(
        TimingView(
          state: _stateOf(timer, null),
          base: 0,
          elapsedMs: () => at.millisecondsSinceEpoch,
        ),
      ),
    ),
  ];
}
