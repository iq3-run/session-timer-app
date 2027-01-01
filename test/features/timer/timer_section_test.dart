import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_section.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
