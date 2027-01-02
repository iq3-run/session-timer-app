import 'package:intl/intl.dart';
import 'package:session_timer/features/timer/timer_state.dart';

/// The label shown above the countdown value: [title], with the end time
/// appended while running (e.g. "タイマー1(21:45まで)") so it stays visible
/// without needing a separate display. "・連動" marks a linked timer, and
/// "（超過）" one that is overdue.
///
/// The timer runs on the device clock, as does [now]. The end is a time of day
/// to read beside the clock shown in the app, so it is given on that one,
/// [clockOffset] ahead of the device's.
String timerLabel(
  String title,
  TimerState? state,
  DateTime now, {
  required Duration clockOffset,
}) {
  if (state == null || !state.isRunning) return title;
  final modeSuffix = state.mode == TimerMode.linked ? '・連動' : '';
  final overdueSuffix = state.isOverdueAt(now) ? '（超過）' : '';
  final endTime = DateFormat('H:mm').format(state.targetTime!.add(clockOffset));
  return '$title$modeSuffix$overdueSuffix($endTimeまで)';
}
