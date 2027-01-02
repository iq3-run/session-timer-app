import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:timing_store/timing_store.dart';

const _stopwatchKind = 'stopwatch';
const _stopwatchTarget = 'main';
const _timerKind = 'timer';
const _operationVersion = 1;

enum StopwatchAction { start, pause, reset, restart, lap, setElapsed }

enum TimerAction { start, addTime, quickStart, reset }

TimingOperation stopwatchOperation(StopwatchAction action, {Duration? value}) =>
    TimingOperation(
      kind: _stopwatchKind,
      target: _stopwatchTarget,
      action: action.name,
      args: {'ms': ?value?.inMilliseconds},
    );

TimingOperation timerOperation(
  TimerAction action, {
  int number = 1,
  Duration? duration,
  TimerMode? mode,
}) => TimingOperation(
  kind: _timerKind,
  target: '$number',
  action: action.name,
  args: {'ms': ?duration?.inMilliseconds, 'mode': ?mode?.name},
);

/// Applies one recorded operation, judged at the `t` it was recorded at, not at
/// the time of processing. Throws [FormatException] for one it cannot read.
TimingState applyOperation(TimingState state, Map<String, Object?> record) {
  if (record['version'] != _operationVersion) {
    throw FormatException('unknown operation version: ${record['version']}');
  }
  final t = _number(record, 't');
  final args = record['args'];
  if (args is! Map<String, Object?>) throw const FormatException('no args');
  final action = '${record['action']}';
  return switch (record['kind']) {
    _stopwatchKind => _applyStopwatch(
      state,
      _named(StopwatchAction.values, action),
      t,
      args,
    ),
    _timerKind => _applyTimer(
      state,
      timerNumber(record['target']),
      _named(TimerAction.values, action),
      t,
      args,
    ),
    final kind => throw FormatException('unknown kind: $kind'),
  };
}

TimingState _applyStopwatch(
  TimingState state,
  StopwatchAction action,
  int t,
  Map<String, Object?> args,
) {
  final stopwatch = state.stopwatch;
  return switch (action) {
    StopwatchAction.start => state.copyWith(stopwatch: stopwatch.startedAt(t)),
    StopwatchAction.pause => state.copyWith(stopwatch: stopwatch.pausedAt(t)),
    StopwatchAction.lap => state.copyWith(stopwatch: stopwatch.lappedAt(t)),
    StopwatchAction.reset => _resetAll(state),
    StopwatchAction.restart => _restart(state, t),
    StopwatchAction.setElapsed => state.copyWith(
      stopwatch: _withElapsed(stopwatch, _number(args, 'ms'), t),
    ),
  };
}

/// Resetting the stopwatch resets every timer, which keeps its mode.
TimingState _resetAll(TimingState state) => state.copyWith(
  stopwatch: const TimedStopwatch(),
  timers: {
    for (final MapEntry(:key, :value) in state.timers.entries)
      key: TimedTimer(mode: value.mode),
  },
);

/// Restarting resets only the timers that have already run out.
TimingState _restart(TimingState state, int t) => state.copyWith(
  stopwatch: TimedStopwatch(runningSinceT: t),
  timers: {
    for (final MapEntry(:key, :value) in state.timers.entries)
      key: value.isOverdueAt(t) ? TimedTimer(mode: value.mode) : value,
  },
);

TimedStopwatch _withElapsed(TimedStopwatch stopwatch, int ms, int t) {
  final elapsed = clampToNonNegativeMs(ms);
  // The current lap keeps its length, or as much of it as fits in [elapsed].
  // Set to zero while stopped, the stopwatch is idle and has none.
  final idle = elapsed == 0 && !stopwatch.isRunning;
  final lap = idle ? null : stopwatch.lapStartMs;
  final shift = elapsed - stopwatch.elapsedMsAt(t);
  return TimedStopwatch(
    accumulatedMs: elapsed,
    runningSinceT: stopwatch.isRunning ? t : null,
    lapStartMs: lap == null ? null : clampToNonNegativeMs(lap + shift),
  );
}

TimingState _applyTimer(
  TimingState state,
  int number,
  TimerAction action,
  int t,
  Map<String, Object?> args,
) {
  final timer = state.timer(number);
  return switch (action) {
    TimerAction.reset => state.withTimer(number, TimedTimer(mode: timer.mode)),
    TimerAction.start => _startTimer(
      state,
      number,
      timerModeNamed(args['mode']),
      _number(args, 'ms'),
      t,
    ),
    TimerAction.quickStart => _startFresh(
      state,
      number,
      timer.mode,
      _number(args, 'ms'),
      t,
    ),
    TimerAction.addTime => _addTime(state, number, _number(args, 'ms'), t),
  };
}

/// A linked timer counts from when the stopwatch effectively started, so it
/// is only as certain as the stopwatch is.
TimingState _startTimer(
  TimingState state,
  int number,
  TimerMode mode,
  int ms,
  int t,
) {
  final linked = mode == TimerMode.linked;
  final elapsed = linked ? state.stopwatch.elapsedMsAt(t) : 0;
  final timer = TimedTimer(
    mode: mode,
    deadlineT: t + ms - elapsed,
    uncertain: linked && state.stopwatch.uncertain,
  );
  return _withStopwatchRunning(state.withTimer(number, timer), t);
}

TimingState _startFresh(
  TimingState state,
  int number,
  TimerMode mode,
  int ms,
  int t,
) => _withStopwatchRunning(
  state.withTimer(number, TimedTimer(mode: mode, deadlineT: t + ms)),
  t,
);

/// Extends a timer still counting down, otherwise starts a new countdown.
TimingState _addTime(TimingState state, int number, int ms, int t) {
  final timer = state.timer(number);
  if (!timer.isSet || timer.isOverdueAt(t)) {
    return _startFresh(state, number, timer.mode, ms, t);
  }
  return state.withTimer(
    number,
    TimedTimer(
      mode: timer.mode,
      deadlineT: timer.deadlineT! + ms,
      uncertain: timer.uncertain,
    ),
  );
}

TimingState _withStopwatchRunning(TimingState state, int t) =>
    state.copyWith(stopwatch: state.stopwatch.startedAt(t));

int _number(Map<String, Object?> source, String key) => switch (source[key]) {
  final int value => value,
  final value => throw FormatException('$key is not a whole number: $value'),
};

T _named<T extends Enum>(List<T> values, String name) => values.firstWhere(
  (value) => value.name == name,
  orElse: () => throw FormatException('unknown action: $name'),
);
