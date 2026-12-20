import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
}
