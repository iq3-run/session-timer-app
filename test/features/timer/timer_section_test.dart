import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_section.dart';
import 'package:session_timer/features/timer/timer_setup_sheet.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const gestureBar = 24.0;
  for (final (size, statusBar) in [
    (const Size(780, 360), 0.0),
    (const Size(780, 360), 24.0),
    (const Size(640, 320), 24.0),
    (const Size(360, 780), 24.0),
  ]) {
    testWidgets('the timer can be started from the sheet at $size with a '
        'status bar of $statusBar', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: statusBar, bottom: gestureBar);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: TimerSection(number: 1))),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('タイマー1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final start = find.widgetWithText(FilledButton, 'この設定でスタート（タイマー1）');
      expect(start.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(start).bottom,
        lessThanOrEqualTo(size.height - gestureBar),
      );
      expect(
        tester.getRect(find.byType(TimerSetupSheet)).top,
        greaterThanOrEqualTo(statusBar),
      );

      // The wheel turns rather than the sheet scrolling or closing.
      final wheel = tester.getCenter(find.byType(CupertinoPicker).first);
      await tester.dragFrom(wheel, const Offset(0, -64));
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pumpAndSettle();
      final timing = ProviderScope.containerOf(
        tester.element(find.byType(TimerSection)),
      ).read(timingControllerProvider).value!;
      expect(
        timing.timerAt(DateTime.now()).remainingAt(DateTime.now()),
        greaterThan(const Duration(minutes: 6)),
      );
    });
  }

  testWidgets('the end is on the corrected clock', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const offset = Duration(hours: -3);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentNtpOffsetMsProvider.overrideWithValue(
            () => offset.inMilliseconds,
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TimerSection(number: 1)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimerSection)),
    );
    const length = Duration(minutes: 20);
    String end() => DateFormat(
      'H:mm',
    ).format(DateTime.now().add(length + offset));
    final before = end();
    await container
        .read(timingControllerProvider.notifier)
        .quickStart(1, length);
    await tester.pump();

    // Two, as the minute may turn in between.
    final shown = tester.widget<Text>(find.textContaining('まで)')).data;
    expect(shown, anyOf('タイマー1($beforeまで)', 'タイマー1(${end()}まで)'));
    await container.read(timingControllerProvider.notifier).resetTimer(1);
    await tester.pump();
  });

  testWidgets('each panel shows and operates its own timer', (tester) async {
    SharedPreferences.setMockInitialValues({timerNamesJsonKey: '{"2":"休憩"}'});
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [TimerSection(number: 1), TimerSection(number: 2)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimerSection).first),
    );
    List<bool> running() => [
      for (final number in [1, 2])
        container
            .read(timingControllerProvider)
            .value!
            .state
            .timer(number)
            .isSet,
    ];
    expect(find.text('タイマー1'), findsOneWidget);
    expect(find.text('休憩'), findsOneWidget);

    await tester.tap(find.text('+1分').last);
    await tester.pumpAndSettle();
    expect(running(), [false, true]);
    expect(find.text('タイマー1'), findsOneWidget);
    expect(find.textContaining('休憩('), findsOneWidget);

    await tester.longPress(find.text('+30秒').first);
    await tester.pumpAndSettle();
    expect(running(), [true, true]);

    await tester.longPress(find.textContaining('休憩('));
    await tester.pumpAndSettle();
    expect(running(), [true, false]);

    await tester.longPress(find.textContaining('タイマー1('));
    await tester.pumpAndSettle();
    expect(running(), [false, false]);
  });
}
