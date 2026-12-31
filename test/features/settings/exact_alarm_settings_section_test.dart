import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/notifications/notification_service.dart';
import 'package:session_timer/features/settings/exact_alarm_settings_section.dart';

class _FakeService extends NotificationService {
  _FakeService(this.allowed) : super(FlutterLocalNotificationsPlugin());

  bool? allowed;

  @override
  Future<bool?> exactAlarmsAllowed() async => allowed;

  @override
  Future<void> requestExactAlarms() async => allowed = true;
}

Future<void> _pump(WidgetTester tester, _FakeService service) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [notificationServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(
        home: Scaffold(body: ExactAlarmSettingsSection()),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  final button = find.byKey(const Key('requestExactAlarmsButton'));

  testWidgets('offers to allow exact alarms, then shows them allowed', (
    tester,
  ) async {
    await _pump(tester, _FakeService(false));

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(button, findsNothing);
    expect(find.text('正確な時刻の通知: 許可されています'), findsOneWidget);
  });

  testWidgets('shows nothing where there is no such permission', (
    tester,
  ) async {
    await _pump(tester, _FakeService(null));

    expect(find.textContaining('正確な時刻の通知'), findsNothing);
  });
}
