import 'package:session_timer/features/timer/timer_state.dart';

/// Timer numbers run from 1 to this.
const maxTimers = 3;

/// The stopwatch on the time axis `T` of the timing store.
class TimedStopwatch {
  const TimedStopwatch({
    this.accumulatedMs = 0,
    this.runningSinceT,
    this.lapStartMs,
    this.uncertain = false,
  });

  factory TimedStopwatch.fromJson(Map<String, Object?> json) => TimedStopwatch(
    accumulatedMs: _required(json, 'accumulatedMs'),
    runningSinceT: _int(json['runningSinceT']),
    lapStartMs: _int(json['lapStartMs']),
    uncertain: _flag(json, 'uncertain'),
  );

  final int accumulatedMs;
  final int? runningSinceT;

  /// The elapsed time at which the current lap began.
  final int? lapStartMs;

  /// A reboot may have made the elapsed time wrong.
  final bool uncertain;

  bool get isRunning => runningSinceT != null;

  /// Nothing has been timed, so there is nothing for a lap to begin at.
  bool get isIdle => !isRunning && accumulatedMs == 0;

  int elapsedMsAt(int t) {
    final since = runningSinceT;
    if (since == null || t < since) return accumulatedMs;
    return accumulatedMs + t - since;
  }

  TimedStopwatch startedAt(int t) => isRunning
      ? this
      : TimedStopwatch(
          accumulatedMs: accumulatedMs,
          runningSinceT: t,
          lapStartMs: lapStartMs,
          uncertain: uncertain,
        );

  /// Paused before any time has passed, it is idle and has no lap.
  TimedStopwatch pausedAt(int t) {
    final elapsed = elapsedMsAt(t);
    return TimedStopwatch(
      accumulatedMs: elapsed,
      lapStartMs: elapsed == 0 ? null : lapStartMs,
      uncertain: uncertain,
    );
  }

  /// Unchanged when idle: a press can be recorded just after a reset that the
  /// screen did not show yet.
  TimedStopwatch lappedAt(int t) => isIdle
      ? this
      : TimedStopwatch(
          accumulatedMs: accumulatedMs,
          runningSinceT: runningSinceT,
          lapStartMs: elapsedMsAt(t),
          uncertain: uncertain,
        );

  TimedStopwatch markedUncertain() => !isRunning
      ? this
      : TimedStopwatch(
          accumulatedMs: accumulatedMs,
          runningSinceT: runningSinceT,
          lapStartMs: lapStartMs,
          uncertain: true,
        );

  Map<String, Object?> toJson() => {
    'accumulatedMs': accumulatedMs,
    'runningSinceT': ?runningSinceT,
    'lapStartMs': ?lapStartMs,
    if (uncertain) 'uncertain': true,
  };
}

/// One timer. [mode] is kept while unset, as the last one chosen.
class TimedTimer {
  const TimedTimer({
    this.mode = TimerMode.normal,
    this.deadlineT,
    this.uncertain = false,
  });

  factory TimedTimer.fromJson(Map<String, Object?> json) => TimedTimer(
    mode: timerModeNamed(json['mode']),
    // Below zero for a linked timer shorter than the elapsed time, soon after
    // the device started.
    deadlineT: _signedInt(json['deadlineT']),
    uncertain: _flag(json, 'uncertain'),
  );

  final TimerMode mode;
  final int? deadlineT;
  final bool uncertain;

  bool get isSet => deadlineT != null;

  bool isOverdueAt(int t) => deadlineT != null && t >= deadlineT!;

  TimedTimer markedUncertain() => !isSet
      ? this
      : TimedTimer(mode: mode, deadlineT: deadlineT, uncertain: true);

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'deadlineT': ?deadlineT,
    if (uncertain) 'uncertain': true,
  };
}

/// Everything the timing store keeps under `state`.
class TimingState {
  const TimingState({
    this.stopwatch = const TimedStopwatch(),
    this.timers = const {},
    this.seenUncertainEpoch = 0,
  });

  /// Throws [FormatException] rather than dropping what it cannot read, so
  /// that unreadable state is never overwritten. Only a new, empty store may
  /// leave anything out.
  factory TimingState.fromJson(Map<String, Object?> json) {
    if (json.isEmpty) return const TimingState();
    return TimingState(
      stopwatch: TimedStopwatch.fromJson(_object(json['stopwatch'])),
      timers: {
        for (final MapEntry(:key, :value) in _object(json['timers']).entries)
          timerNumber(key): TimedTimer.fromJson(_object(value)),
      },
      seenUncertainEpoch: _required(json, 'seenUncertainEpoch'),
    );
  }

  final TimedStopwatch stopwatch;
  final Map<int, TimedTimer> timers;

  /// The store's count of uncertain reboots already marked on the items.
  final int seenUncertainEpoch;

  TimedTimer timer(int number) => timers[number] ?? const TimedTimer();

  TimingState copyWith({
    TimedStopwatch? stopwatch,
    Map<int, TimedTimer>? timers,
    int? seenUncertainEpoch,
  }) => TimingState(
    stopwatch: stopwatch ?? this.stopwatch,
    timers: timers ?? this.timers,
    seenUncertainEpoch: seenUncertainEpoch ?? this.seenUncertainEpoch,
  );

  TimingState withTimer(int number, TimedTimer timer) =>
      copyWith(timers: {...timers, number: timer});

  Map<String, Object?> toJson() => {
    'stopwatch': stopwatch.toJson(),
    'timers': {
      for (final MapEntry(:key, :value) in timers.entries)
        '$key': value.toJson(),
    },
    'seenUncertainEpoch': seenUncertainEpoch,
  };
}

TimerMode timerModeNamed(Object? name) => TimerMode.values.firstWhere(
  (mode) => mode.name == name,
  orElse: () => throw FormatException('unknown timer mode: $name'),
);

int timerNumber(Object? name) {
  final number = int.tryParse('$name');
  if (number == null || number < 1 || number > maxTimers) {
    throw FormatException('unknown timer: $name');
  }
  return number;
}

int? _int(Object? value) {
  final number = _signedInt(value);
  if (number != null && number < 0) {
    throw FormatException('negative number: $value');
  }
  return number;
}

int? _signedInt(Object? value) => switch (value) {
  null => null,
  final int number => number,
  _ => throw FormatException('not a whole number: $value'),
};

bool _flag(Map<String, Object?> json, String key) {
  if (!json.containsKey(key)) return false;
  final value = json[key];
  if (value is bool) return value;
  throw FormatException('not true or false: $key');
}

int _required(Map<String, Object?> json, String key) =>
    _int(json[key]) ?? (throw FormatException('missing $key'));

Map<String, Object?> _object(Object? value) => switch (value) {
  final Map<String, Object?> object => object,
  _ => throw FormatException('not an object: $value'),
};
