/// The clock time [minutes] from [now], to the minute.
///
/// Seconds are dropped first, so "10 minutes from 1:25:30" is 1:35 — the same
/// as from 1:25:00. With [roundUpToFive] the minute is then rounded up to a
/// multiple of five (1:26–1:30 → 1:30; 1:30 stays 1:30), which suits an
/// announcement like "10-minute break, back at 1:30".
DateTime minutesLaterTime(
  DateTime now,
  int minutes, {
  required bool roundUpToFive,
}) {
  // Cut the seconds off by subtracting them, not by rebuilding the time from
  // its parts: on the night clocks go back, a rebuilt 1:30 can't tell which
  // of the two 1:30s it was.
  final base = now.subtract(
    Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    ),
  );
  final target = base.add(Duration(minutes: minutes));
  if (!roundUpToFive) return target;
  final over = target.minute % 5;
  return over == 0 ? target : target.add(Duration(minutes: 5 - over));
}
