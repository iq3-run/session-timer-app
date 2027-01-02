import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_view.dart';

/// Length of the strobe animation played by `FlashOverlay`. Each flash event
/// is scheduled to *end* exactly at [FlashEvent.instant], so the overlay
/// starts this long before it (docs/session-timer-spec.md 3-5節).
const flashAnimationDuration = Duration(milliseconds: 3000);

/// Number of visible on/off blinks within [flashAnimationDuration], matching
/// the HTML prototype's `steps(1) 6` strobe animation.
const flashBlinkCount = 6;

/// Default 完了◯分前 flash points (docs/session-timer-spec.md 3-3節), used
/// to seed `FlashPointsController` on first launch.
const defaultCompletionFlashPointsMinutes = [
  120,
  90,
  60,
  45,
  30,
  20,
  15,
  10,
  5,
  3,
  2,
  1,
];

/// Timer完了 5/3/1分前 single-shot flash points (spec 3-1節).
const timerFlashPointsMinutes = [5, 3, 1];

/// Timer完了 30/15/10秒前 single-shot flash points, in addition to
/// [timerFlashPointsMinutes].
const timerFlashPointsSeconds = [30, 15, 10];

/// 指定時刻 15/10/5/3/2/1分前 pre-notify flash points.
const targetFlashPointsMinutes = [15, 10, 5, 3, 2, 1];

/// Which device notification channel an event is delivered on.
enum FlashEventKind { flash, advance }

/// A single scheduled flash. [instant] is the wall-clock moment the flash
/// animation must *end* — see [flashAnimationDuration].
class FlashEvent {
  const FlashEvent({
    required this.id,
    required this.instant,
    required this.label,
    this.kind = FlashEventKind.flash,
  });

  final FlashEventKind kind;

  /// Composite key that embeds the source's current target epoch, so a
  /// changed target (timer reset, edited time target, new completion time)
  /// naturally produces a fresh id — old fired-state for the previous
  /// target is simply never referenced again.
  final String id;

  final DateTime instant;
  final String label;

  /// The moment this flash's animation must *start* so it ends at [instant].
  DateTime get windowStart => instant.subtract(flashAnimationDuration);
}

/// The exact-completion flash plus one flash per entry in [minutesBefore],
/// or `[]` if no completion time is set.
List<FlashEvent> completionFlashEvents(
  CompletionTimeState? completion,
  List<int> minutesBefore,
) {
  final target = completion?.targetTime;
  if (target == null) return const [];
  return _exactPlusMinutesBefore(
    idPrefix: 'completion',
    target: target,
    minutesBefore: minutesBefore,
    exactLabel: '完了時刻です',
    labelFor: (m) => '残り$m分',
  );
}

/// Per time target: the exact-instant flash plus the 15/10/5/3/2/1分前
/// pre-notify flashes. A titled target uses its title in the wording
/// ("タイトルまで残り○分"); an untitled one keeps the generic
/// "指定時刻"/"残り○分" text.
List<FlashEvent> targetFlashEvents(List<TimeTarget> targets) => [
  for (final t in targets)
    ..._exactPlusMinutesBefore(
      idPrefix: 'target:${t.id}',
      target: t.targetTime,
      minutesBefore: targetFlashPointsMinutes,
      exactLabel: t.title != null ? '${t.title}になりました' : '指定時刻になりました',
      labelFor: (m) => t.title != null ? '${t.title}まで残り$m分' : '残り$m分',
    ),
];

/// What the event ids of timer [number] start with, so that timers ending at
/// the same moment keep separate notifications and fired state.
String timerEventIdPrefix(int number) => 'timer:$number';

/// The flashes of every timer that is set, as of [now]. [names] are only for
/// the wording.
List<FlashEvent> allTimerFlashEvents(
  TimingView? timing,
  DateTime now, {
  Map<int, String>? names,
}) => [
  if (timing != null)
    for (var number = 1; number <= maxTimers; number++)
      ...timerFlashEvents(
        timing.timerAt(now, number),
        number: number,
        title: timerTitle(names, number),
        idEpochMs: timing.state.timer(number).deadlineT,
      ),
];

/// Timer完了 5/3/1分前 flashes plus the exact-completion (0分) flash, or `[]`
/// while the timer is unset. A point already passed at the moment the timer
/// was (re)started is naturally excluded by the queue controller's window
/// check — no special-casing needed here (spec 3-1節: "すでに過ぎているフラッ
/// シュポイントは発火させない").
///
/// [idEpochMs] identifies the countdown in the event ids. Pass it when the
/// target was derived from another clock, and so may differ between calls.
List<FlashEvent> timerFlashEvents(
  TimerState? timer, {
  required int number,
  required String title,
  int? idEpochMs,
}) {
  final target = timer?.targetTime;
  if (target == null) return const [];
  return [
    ..._exactPlusMinutesBefore(
      idPrefix: timerEventIdPrefix(number),
      idEpochMs: idEpochMs,
      target: target,
      minutesBefore: timerFlashPointsMinutes,
      exactLabel: '$title 終了です',
      labelFor: (m) => '$title 残り$m分',
    ),
    ..._secondsBefore(
      idPrefix: timerEventIdPrefix(number),
      idEpochMs: idEpochMs,
      target: target,
      secondsBefore: timerFlashPointsSeconds,
      labelFor: (s) => '$title 残り$s秒',
    ),
  ];
}

/// One flash per entry in [secondsBefore], counted down from [target]. Kept
/// separate from [_exactPlusMinutesBefore] (minute-only) rather than
/// generalizing it, so the id format completion/target already rely on
/// stays untouched. The trailing "s" in each id keeps these from ever
/// colliding with a minute-based id from the same [target].
List<FlashEvent> _secondsBefore({
  required String idPrefix,
  required DateTime target,
  required List<int> secondsBefore,
  required String Function(int seconds) labelFor,
  int? idEpochMs,
}) {
  final targetEpochMs = idEpochMs ?? target.millisecondsSinceEpoch;
  return [
    for (final s in secondsBefore)
      FlashEvent(
        id: '$idPrefix:$targetEpochMs:${s}s',
        instant: target.subtract(Duration(seconds: s)),
        label: labelFor(s),
      ),
  ];
}

/// Shared shape behind [completionFlashEvents], [timerFlashEvents], and
/// [targetFlashEvents]: one exact-instant flash at [target] plus one per
/// entry in [minutesBefore].
List<FlashEvent> _exactPlusMinutesBefore({
  required String idPrefix,
  required DateTime target,
  required List<int> minutesBefore,
  required String exactLabel,
  required String Function(int minutes) labelFor,
  int? idEpochMs,
}) {
  final targetEpochMs = idEpochMs ?? target.millisecondsSinceEpoch;
  return [
    FlashEvent(
      id: '$idPrefix:$targetEpochMs:0',
      instant: target,
      label: exactLabel,
    ),
    for (final m in minutesBefore)
      FlashEvent(
        id: '$idPrefix:$targetEpochMs:$m',
        instant: target.subtract(Duration(minutes: m)),
        label: labelFor(m),
      ),
  ];
}
