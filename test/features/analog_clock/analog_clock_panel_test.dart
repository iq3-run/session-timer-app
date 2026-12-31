import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/analog_clock/analog_clock_painter.dart';
import 'package:session_timer/features/analog_clock/analog_clock_panel.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/timing.dart';

// The panel measures the timer and stopwatch against the device clock, so
// this is the real time (the "corrected" clock is overridden to match it).
final _now = DateTime.now();

// How far the real clock may have moved since `_now` was taken.
const _drift = 0.05;

Future<AnalogClockPainter> _pump(
  WidgetTester tester,
  Map<String, Object> prefs,
) async {
  SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [nowProvider.overrideWith((ref) => Stream.value(_now))],
      child: const MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 300, child: AnalogClockPanel())),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(AnalogClockPanel),
      matching: find.byType(CustomPaint),
    ),
  );
  return paint.painter! as AnalogClockPainter;
}

List<DialSource> _sources(AnalogClockPainter p) => [
  for (final a in p.arcs) a.source,
];

void main() {
  testWidgets('draws no arcs when nothing is running or set', (tester) async {
    final painter = await _pump(tester, {});

    expect(painter.arcs, isEmpty);
    expect(painter.now, _now);
  });

  testWidgets('is a square', (tester) async {
    await _pump(tester, {});

    final size = tester.getSize(find.byType(AnalogClockPanel));
    expect(size.width, size.height);
  });

  testWidgets('a running timer is drawn as the time left until it ends', (
    tester,
  ) async {
    final target = _now.add(const Duration(seconds: 43));
    final painter = await _pump(tester, {
      ...timingPrefs(
        timer: TimerState(targetEpochMs: target.millisecondsSinceEpoch),
      ),
    });

    expect(_sources(painter).toSet(), {DialSource.timer});
    final second = painter.arcs
        .map((a) => a.arc)
        .singleWhere((a) => a.layer == DialLayer.second);
    expect(second.sweep, closeTo(43 / 60, _drift));
  });

  testWidgets('an overdue timer is not drawn', (tester) async {
    final painter = await _pump(tester, {
      ...timingPrefs(
        timer: TimerState(
          targetEpochMs: _now
              .subtract(const Duration(seconds: 5))
              .millisecondsSinceEpoch,
        ),
      ),
    });

    expect(painter.arcs, isEmpty);
  });

  testWidgets('a running stopwatch is drawn as the time elapsed', (
    tester,
  ) async {
    final since = _now.subtract(const Duration(seconds: 14));
    final painter = await _pump(tester, {
      ...timingPrefs(
        stopwatch: StopwatchState(
          runningSinceEpochMs: since.millisecondsSinceEpoch,
        ),
      ),
    });

    expect(_sources(painter).toSet(), {DialSource.stopwatch});
    final second = painter.arcs
        .map((a) => a.arc)
        .singleWhere((a) => a.layer == DialLayer.second);
    final here = dialPosition(_now, DialLayer.second);
    expect(second.start, closeTo((here - 14 / 60) % 1.0, _drift));
    expect(second.sweep, closeTo(14 / 60, _drift));
  });

  testWidgets('a paused stopwatch is not drawn', (tester) async {
    final painter = await _pump(tester, {
      ...timingPrefs(stopwatch: const StopwatchState(accumulatedMs: 14000)),
    });

    expect(painter.arcs, isEmpty);
  });

  testWidgets('the completion time is drawn behind the timer', (tester) async {
    final painter = await _pump(tester, {
      completionTimeEpochMsKey: _now
          .add(const Duration(minutes: 30))
          .millisecondsSinceEpoch,
      ...timingPrefs(
        timer: TimerState(
          targetEpochMs: _now
              .add(const Duration(minutes: 5))
              .millisecondsSinceEpoch,
        ),
      ),
    });

    final sources = _sources(painter);
    expect(sources.toSet(), {DialSource.completion, DialSource.timer});
    expect(
      sources.lastIndexOf(DialSource.completion),
      lessThan(sources.indexOf(DialSource.timer)),
    );
  });

  testWidgets('the painter gets the saved settings', (tester) async {
    final painter = await _pump(tester, {
      analogClockJsonKey: jsonEncode(
        const AnalogClockSettings()
            .withStyle(
              DialSource.timer,
              const DialSourceStyle(color: 0xFFFF3B30, filled: false),
            )
            .toJson(),
      ),
    });

    expect(painter.settings.timer.filled, isFalse);
    expect(painter.settings.timer.color, 0xFFFF3B30);
  });

  testWidgets('painting every layer and style does not throw', (tester) async {
    final target = _now.add(const Duration(seconds: 43));
    await _pump(tester, {
      completionTimeEpochMsKey: _now
          .add(const Duration(minutes: 30))
          .millisecondsSinceEpoch,
      ...timingPrefs(
        stopwatch: StopwatchState(
          runningSinceEpochMs: _now
              .subtract(const Duration(seconds: 14))
              .millisecondsSinceEpoch,
        ),
        timer: TimerState(targetEpochMs: target.millisecondsSinceEpoch),
      ),
      analogClockJsonKey: jsonEncode(
        const AnalogClockSettings()
            .withStyle(
              DialSource.stopwatch,
              const DialSourceStyle(color: 0xFF0A84FF, filled: false),
            )
            .toJson(),
      ),
    });

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(AnalogClockPanel),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
  });
}
