import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/auto_dim/auto_dim_controller.dart';
import 'package:session_timer/features/auto_dim/auto_dim_scheduler.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/auto_dim/screen_dimmer.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_event_candidates.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDimmer {
  final calls = <bool>[];
  Future<void> call({required bool dimmed}) async => calls.add(dimmed);
}

final _t0 = DateTime(2026, 12, 18, 10);

class _Harness {
  _Harness(this.container, this.clock, this.dimmer);

  final ProviderContainer container;
  final StreamController<DateTime> clock;
  final _FakeDimmer dimmer;
  int taps = 0;
  DateTime now = _t0;

  Future<void> tick(WidgetTester tester, Duration after) async {
    now = _t0.add(after);
    clock.add(now);
    await tester.pump();
    await tester.pump();
  }
}

Future<_Harness> _pump(
  WidgetTester tester, {
  bool enabled = true,
  List<FlashEvent> events = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    autoDimSettingsJsonKey:
        '{"enabled":$enabled,"delaySeconds":15,"leadSeconds":5}',
  });
  final clock = StreamController<DateTime>.broadcast();
  addTearDown(clock.close);
  final dimmer = _FakeDimmer();
  late _Harness h;
  final container = ProviderContainer(
    overrides: [
      screenDimmerProvider.overrideWithValue(dimmer.call),
      flashEventCandidatesProvider.overrideWithValue(events),
      nowProvider.overrideWith((ref) async* {
        yield _t0;
        yield* clock.stream;
      }),
      correctedNowProvider.overrideWithValue(() => h.now),
    ],
  );
  addTearDown(container.dispose);
  h = _Harness(container, clock, dimmer);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AutoDimScheduler(
          child: Center(
            child: GestureDetector(
              key: const Key('target'),
              behavior: HitTestBehavior.opaque,
              onTap: () => h.taps++,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return h;
}

bool _dimmed(_Harness h) => h.container.read(autoDimControllerProvider);

void main() {
  group('AutoDimScheduler', () {
    testWidgets('dims after the delay and applies it to the screen', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(_dimmed(h), isFalse);

      await h.tick(tester, const Duration(seconds: 15));

      expect(_dimmed(h), isTrue);
      expect(h.dimmer.calls.last, isTrue);
    });

    testWidgets('never dims while the setting is off', (tester) async {
      final h = await _pump(tester, enabled: false);

      await h.tick(tester, const Duration(minutes: 5));

      expect(_dimmed(h), isFalse);
      expect(h.dimmer.calls, everyElement(isFalse));
    });

    testWidgets('the first touch while dimmed only brightens the screen', (
      tester,
    ) async {
      final h = await _pump(tester);
      await h.tick(tester, const Duration(seconds: 20));
      expect(_dimmed(h), isTrue);

      await tester.tap(find.byKey(const Key('target')));
      await tester.pump();

      expect(h.taps, 0);
      expect(_dimmed(h), isFalse);
      expect(h.dimmer.calls.last, isFalse);

      await tester.tap(find.byKey(const Key('target')));
      expect(h.taps, 1);
    });

    testWidgets('a touch restarts the count', (tester) async {
      final h = await _pump(tester);
      await h.tick(tester, const Duration(seconds: 10));
      await tester.tap(find.byKey(const Key('target')));
      await tester.pump();

      await h.tick(tester, const Duration(seconds: 20));
      expect(_dimmed(h), isFalse);

      await h.tick(tester, const Duration(seconds: 26));
      expect(_dimmed(h), isTrue);
    });

    testWidgets('brightens ahead of a flash and dims again after it', (
      tester,
    ) async {
      final flashEnd = _t0.add(const Duration(seconds: 60));
      final h = await _pump(
        tester,
        events: [FlashEvent(id: 'f', instant: flashEnd, label: 'x')],
      );
      await h.tick(tester, const Duration(seconds: 30));
      expect(_dimmed(h), isTrue);

      // The flash starts at +57s; the lead of 5s -> bright from +52s.
      await h.tick(tester, const Duration(seconds: 52));
      expect(_dimmed(h), isFalse);

      await h.tick(tester, const Duration(seconds: 76));
      expect(_dimmed(h), isTrue);
    });

    testWidgets('a held drag counts as activity', (tester) async {
      final h = await _pump(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('target'))),
      );
      await h.tick(tester, const Duration(seconds: 14));
      await gesture.moveBy(const Offset(0, 10));
      await h.tick(tester, const Duration(seconds: 28));

      expect(_dimmed(h), isFalse);
      await gesture.up();
    });

    testWidgets('screen readers get one button and cannot reach the content '
        'while dimmed', (tester) async {
      final handle = tester.ensureSemantics();
      final h = await _pump(tester);
      expect(find.bySemanticsLabel('画面を明るくする'), findsNothing);

      await h.tick(tester, const Duration(seconds: 20));
      expect(_dimmed(h), isTrue);
      expect(find.bySemanticsLabel('画面を明るくする'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('画面を明るくする'));
      await tester.pump();

      expect(_dimmed(h), isFalse);
      expect(h.taps, 0);
      expect(find.bySemanticsLabel('画面を明るくする'), findsNothing);
      handle.dispose();
    });

    testWidgets('does not touch the brightness at startup while off', (
      tester,
    ) async {
      final h = await _pump(tester, enabled: false);

      expect(h.dimmer.calls, isEmpty);
    });

    testWidgets('puts the brightness back when removed', (tester) async {
      final h = await _pump(tester);
      await h.tick(tester, const Duration(seconds: 20));

      await tester.pumpWidget(const SizedBox.shrink());

      expect(h.dimmer.calls.last, isFalse);
    });

    testWidgets('puts the brightness back in the background and counts '
        'resuming as activity', (tester) async {
      final h = await _pump(tester);
      await h.tick(tester, const Duration(seconds: 20));
      expect(_dimmed(h), isTrue);

      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pump();
      expect(h.dimmer.calls.last, isFalse);

      [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pump();
      expect(_dimmed(h), isFalse);
    });
  });
}
