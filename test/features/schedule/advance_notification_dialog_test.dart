import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_schedule_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _openDialog(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(1000, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: SessionTimerTheme.dark,
        home: const SessionScheduleSettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('advanceNotificationSettings')));
  await tester.pumpAndSettle();
  return container;
}

AdvanceNotificationSettings _read(ProviderContainer c) =>
    c.read(advanceNotificationSettingsControllerProvider).value!;

Future<void> _addDays(WidgetTester tester, String text) async {
  await tester.tap(find.byKey(const Key('advanceDaysAdd')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('advanceDaysField')), text);
  await tester.pump();
  await tester.tap(find.byKey(const Key('advanceDaysSave')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('toggling a type chip enables that type', (tester) async {
    final container = await _openDialog(tester);

    await tester.tap(find.byKey(const Key('advanceType_weekend')));
    await tester.pumpAndSettle();

    expect(_read(container).types, {SessionEventType.weekend});

    await tester.tap(find.byKey(const Key('advanceType_weekend')));
    await tester.pumpAndSettle();

    expect(_read(container).types, isEmpty);
  });

  testWidgets('adds and removes a day count', (tester) async {
    final container = await _openDialog(tester);

    await _addDays(tester, '7');
    await _addDays(tester, '1');

    expect(_read(container).daysBefore, [1, 7]);
    expect(find.text('7日前'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('advanceDays_7')),
        matching: find.byType(Icon),
      ),
    );
    await tester.pumpAndSettle();

    expect(_read(container).daysBefore, [1]);
  });

  testWidgets('the add button stays disabled for an out-of-range count', (
    tester,
  ) async {
    await _openDialog(tester);
    await tester.tap(find.byKey(const Key('advanceDaysAdd')));
    await tester.pumpAndSettle();

    for (final text in ['0', '366']) {
      await tester.enterText(find.byKey(const Key('advanceDaysField')), text);
      await tester.pump();
      final save = tester.widget<TextButton>(
        find.byKey(const Key('advanceDaysSave')),
      );
      expect(save.onPressed, isNull, reason: text);
    }
  });
}
