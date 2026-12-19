import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/analog_clock/analog_clock_painter.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/stopwatch/stopwatch_controller.dart';
import 'package:session_timer/features/timer/timer_controller.dart';

/// The analog clock: the time as hands over three rings (hours, minutes,
/// seconds), with the time left until the completion time and the timer, and
/// the stopwatch's elapsed time, drawn as arcs in the rings.
class AnalogClockPanel extends ConsumerWidget {
  const AnalogClockPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = watchNow(ref);
    // The stopwatch and timer run on the device clock (see `nowProvider`),
    // like their own displays; only the completion time is an absolute time
    // on the corrected clock. Their spans come from the device clock, so the
    // arcs match the numbers; where they sit on the dial is still `now`.
    final deviceNow = DateTime.now();
    final settings =
        ref.watch(analogClockControllerProvider).value ??
        const AnalogClockSettings();
    final completion = ref
        .watch(completionTimeControllerProvider)
        .value
        ?.targetTime;
    final timer = ref.watch(timerControllerProvider).value;
    final stopwatch = ref.watch(stopwatchControllerProvider).value;

    final arcs = <SourceArc>[
      if (completion != null)
        for (final arc in dialArcs(
          now: now,
          span: completion.difference(now),
          remaining: true,
        ))
          (source: DialSource.completion, arc: arc),
      // A paused stopwatch has no place on the dial: its start moves with the
      // clock, and a paused one has nothing to anchor it to.
      if (stopwatch != null && stopwatch.isRunning)
        for (final arc in dialArcs(
          now: now,
          span: stopwatch.elapsedAt(deviceNow),
          remaining: false,
        ))
          (source: DialSource.stopwatch, arc: arc),
      if (timer != null && timer.isRunning)
        for (final arc in dialArcs(
          now: now,
          span: timer.remainingAt(deviceNow),
          remaining: true,
        ))
          (source: DialSource.timer, arc: arc),
    ];

    return AspectRatio(
      aspectRatio: 1,
      child: Semantics(
        label: 'アナログ時計',
        child: CustomPaint(
          painter: AnalogClockPainter(
            now: now,
            arcs: arcs,
            settings: settings,
          ),
        ),
      ),
    );
  }
}
