/// Whether a running timer counts down from the moment it was set, or from
/// the stopwatch's effective start time (see docs/session-timer-spec.md
/// 3-1節).
enum TimerMode { normal, linked }

class TimerState {
  const TimerState({this.targetEpochMs, this.mode = TimerMode.normal});

  final int? targetEpochMs;

  /// Kept even while unset — it doubles as "last selected mode", which the
  /// +30s/+1min long-press quick-start reuses (spec: 直前に選んでいたモード
  /// を引き継ぐ).
  final TimerMode mode;

  bool get isRunning => targetEpochMs != null;

  DateTime? get targetTime => targetEpochMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(targetEpochMs!);

  bool isOverdueAt(DateTime now) =>
      targetEpochMs != null && !now.isBefore(targetTime!);

  /// Positive while counting down, negative once overdue (counting up).
  /// Zero while unset.
  Duration remainingAt(DateTime now) =>
      targetTime == null ? Duration.zero : targetTime!.difference(now);
}
