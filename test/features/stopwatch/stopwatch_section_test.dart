import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:session_timer/core/timing/timing_platform.dart';
import 'package:session_timer/features/panels/panel_registry.dart';
import 'package:session_timer/features/stopwatch/stopwatch_section.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(timingControllerProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: StopwatchSection())),
      ),
    );
    return container;
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('adjustStopwatch')));
    await tester.pumpAndSettle();
  }

  testWidgets('adjusting sets the elapsed time of a paused stopwatch', (
    tester,
  ) async {
    final container = await pump(tester);
    await openDialog(tester);

    await tester.enterText(find.byKey(const Key('adjustMinutes')), '3');
    await tester.enterText(find.byKey(const Key('adjustSeconds')), '0');
    await tester.tap(find.byKey(const Key('adjustConfirm')));
    await tester.pumpAndSettle();

    final state = container.read(timingControllerProvider).value!.state;
    expect(state.stopwatch.accumulatedMs, 180000);
    expect(find.text('03:00.0'), findsOneWidget);
  });

  testWidgets('cancel leaves the stopwatch untouched', (tester) async {
    final container = await pump(tester);
    await openDialog(tester);

    await tester.enterText(find.byKey(const Key('adjustMinutes')), '9');
    await tester.tap(find.byKey(const Key('adjustCancel')));
    await tester.pumpAndSettle();

    expect(
      container
          .read(timingControllerProvider)
          .value!
          .state
          .stopwatch
          .accumulatedMs,
      0,
    );
  });

  testWidgets('invalid input shows an error and keeps the dialog open', (
    tester,
  ) async {
    final container = await pump(tester);
    await openDialog(tester);

    await tester.enterText(find.byKey(const Key('adjustSeconds')), '75');
    await tester.tap(find.byKey(const Key('adjustConfirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('adjustConfirm')), findsOneWidget);
    expect(find.textContaining('整数で入力'), findsOneWidget);
    expect(
      container
          .read(timingControllerProvider)
          .value!
          .state
          .stopwatch
          .accumulatedMs,
      0,
    );
  });

  testWidgets('the dialog is prefilled with the current elapsed time', (
    tester,
  ) async {
    final container = await pump(tester);
    await container
        .read(timingControllerProvider.notifier)
        .setElapsed(const Duration(minutes: 2, seconds: 30));
    await tester.pump();
    await openDialog(tester);

    expect(find.widgetWithText(TextField, '2'), findsOneWidget);
    expect(find.widgetWithText(TextField, '30'), findsOneWidget);
  });

  testWidgets('confirming without editing leaves a running stopwatch alone', (
    tester,
  ) async {
    final container = await pump(tester);
    final notifier = container.read(timingControllerProvider.notifier);
    await notifier.setElapsed(const Duration(minutes: 2));
    await notifier.toggleStopwatch(); // paused at 2:00 -> running
    await notifier.toggleStopwatch(); // running -> paused again keeps 2:00+
    await notifier.toggleStopwatch(); // running
    final before = container
        .read(timingControllerProvider)
        .value!
        .state
        .stopwatch;
    await tester.pump();
    await openDialog(tester);

    await tester.tap(find.byKey(const Key('adjustConfirm')));
    await tester.pumpAndSettle();

    final after = container
        .read(timingControllerProvider)
        .value!
        .state
        .stopwatch;
    expect(after.runningSinceT, before.runningSinceT);
    expect(after.accumulatedMs, before.accumulatedMs);
    // Stop the ticker so the test can end cleanly.
    await notifier.toggleStopwatch();
    await tester.pump();
  });

  testWidgets('non-digit characters are filtered out of the fields', (
    tester,
  ) async {
    await pump(tester);
    await openDialog(tester);

    await tester.enterText(find.byKey(const Key('adjustMinutes')), '-2.5');

    expect(find.widgetWithText(TextField, '25'), findsOneWidget);
  });

  group('lap', () {
    const button = Key('lapStopwatch');
    const hint = 'タップで開始/一時停止・長押しでリセット・ダブルタップでリスタート';

    bool enabled(WidgetTester tester) =>
        tester.widget<TextButton>(find.byKey(button)).onPressed != null;

    String? lap(WidgetTester tester) {
      final found = find.byKey(const Key('lapValue'));
      return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
    }

    /// The stopwatch on a clock that only moves when the test moves it.
    Future<(TimingController, void Function(int))> pumpAt(
      WidgetTester tester, {
      double width = 344,
    }) async {
      SharedPreferences.setMockInitialValues({});
      var t = 0;
      final store = PreferencesTimingStore(() => t);
      final container = ProviderContainer(
        overrides: [
          timingPlatformProvider.overrideWithValue(
            TimingPlatform(store: store, elapsedMs: () => t),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(timingControllerProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                // As tall as its content, as in a panel.
                child: SingleChildScrollView(
                  child: SizedBox(
                    width: width,
                    child: const StopwatchSection(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return (
        container.read(timingControllerProvider.notifier),
        (int ms) => t += ms,
      );
    }

    testWidgets('times from the press, and from 0 again when pressed again', (
      tester,
    ) async {
      final (notifier, advance) = await pumpAt(tester);
      expect(enabled(tester), isFalse, reason: 'nothing to time yet');
      await notifier.toggleStopwatch();
      await tester.pump();
      expect(lap(tester), isNull);
      expect(find.text(hint), findsOneWidget);

      advance(10000);
      await tester.tap(find.byKey(button));
      await tester.pump();
      advance(2500);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('00:12.5'), findsOneWidget);
      expect(lap(tester), '区間 00:02.5');
      expect(find.text(hint), findsNothing);

      await tester.tap(find.byKey(button));
      await tester.pump();
      expect(lap(tester), '区間 00:00.0');
      expect(find.text('00:12.5'), findsOneWidget);

      // Pausing stops both, and a lap can be started over while paused.
      advance(1000);
      await notifier.toggleStopwatch();
      advance(5000);
      await tester.pump();
      expect(lap(tester), '区間 00:01.0');
      expect(enabled(tester), isTrue);
      await tester.tap(find.byKey(button));
      await tester.pump();
      expect(lap(tester), '区間 00:00.0');
      expect(find.text('00:13.5'), findsOneWidget);
    });

    testWidgets('goes away with a restart and with a reset', (tester) async {
      final (notifier, advance) = await pumpAt(tester);
      await notifier.toggleStopwatch();
      advance(3000);
      await notifier.lapStopwatch();
      await tester.pump();
      expect(lap(tester), isNotNull);

      await notifier.restartStopwatch();
      await tester.pump();
      expect(lap(tester), isNull);

      advance(3000);
      await notifier.lapStopwatch();
      await tester.pump();
      expect(lap(tester), isNotNull);
      await notifier.resetStopwatch();
      await tester.pump();
      expect(lap(tester), isNull);
      expect(enabled(tester), isFalse);
      expect(find.text(hint), findsOneWidget);
    });

    testWidgets('a quick second tap starts the lap over, not the stopwatch', (
      tester,
    ) async {
      final (notifier, advance) = await pumpAt(tester);
      await notifier.toggleStopwatch();
      advance(3000);
      await tester.pump();
      await tester.tap(find.byKey(button));
      advance(200);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(button));
      await tester.pump();

      expect(find.text('00:03.2'), findsOneWidget);
      expect(lap(tester), '区間 00:00.0');
      await notifier.toggleStopwatch();
      await tester.pump();
    });

    testWidgets('the buttons share a line in the narrowest panel too', (
      tester,
    ) async {
      double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
      await pumpAt(tester, width: minPanelDesignWidth);
      expect(top(button), top(const Key('adjustStopwatch')));
    });

    testWidgets('showing it does not make the panel taller', (
      tester,
    ) async {
      final (notifier, _) = await pumpAt(tester);
      double height() => tester.getSize(find.byType(StopwatchSection)).height;
      await notifier.toggleStopwatch();
      await tester.pump();
      final before = height();
      await notifier.lapStopwatch();
      await tester.pump();
      expect(lap(tester), isNotNull);
      expect(height(), lessThanOrEqualTo(before));
      await notifier.toggleStopwatch();
      await tester.pump();
    });
  });
}
