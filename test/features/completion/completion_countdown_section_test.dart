import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/completion/completion_countdown_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the countdown is centred in the panel', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ntpOffsetFetcherProvider.overrideWithValue(
            (host, {required timeout}) => Future.value(0),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 350, child: CompletionCountdownSection()),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    for (final text in ['完了まで', '--:--']) {
      expect(
        tester.getCenter(find.text(text).first).dx,
        closeTo(175, 0.5),
        reason: text,
      );
    }
  });

  testWidgets('the picker starts from the corrected time', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime(2027, 1, 2, 9, 41);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [correctedNowProvider.overrideWithValue(() => now)],
        child: const MaterialApp(
          home: Scaffold(body: CompletionCountdownSection()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('完了まで'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      tester
          .widget<TimePickerDialog>(find.byType(TimePickerDialog))
          .initialTime,
      const TimeOfDay(hour: 9, minute: 41),
    );
  });
}
