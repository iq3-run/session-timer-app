import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
}
