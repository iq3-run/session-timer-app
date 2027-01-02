// A device clock or NTP-driven correction (see docs/session-timer-spec.md
// section 3-6) can move `now` backwards relative to a stored start epoch,
// which would otherwise produce a negative elapsed segment.
int clampToNonNegativeMs(int ms) => ms < 0 ? 0 : ms;

class StopwatchState {
  const StopwatchState({
    this.accumulatedMs = 0,
    this.runningSinceEpochMs,
    this.lapStartMs,
  });

  final int accumulatedMs;
  final int? runningSinceEpochMs;

  /// The elapsed time at which the current lap began; null without one.
  final int? lapStartMs;

  bool get isRunning => runningSinceEpochMs != null;

  Duration elapsedAt(DateTime now) {
    final rawRunningMs = runningSinceEpochMs == null
        ? 0
        : now.millisecondsSinceEpoch - runningSinceEpochMs!;
    return Duration(
      milliseconds: accumulatedMs + clampToNonNegativeMs(rawRunningMs),
    );
  }

  /// How long the current lap has lasted; null without one.
  Duration? lapAt(DateTime now) {
    final start = lapStartMs;
    if (start == null) return null;
    return Duration(
      milliseconds: clampToNonNegativeMs(elapsedAt(now).inMilliseconds - start),
    );
  }
}
