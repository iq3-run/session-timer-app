import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await container.read(advanceNotificationSettingsControllerProvider.future);
  return container;
}

AdvanceNotificationSettings _read(ProviderContainer c) =>
    c.read(advanceNotificationSettingsControllerProvider).value!;

AdvanceNotificationSettingsController _notifier(ProviderContainer c) =>
    c.read(advanceNotificationSettingsControllerProvider.notifier);

void main() {
  test('starts with nothing enabled, at 9:00', () async {
    final settings = _read(await _container());

    expect(settings.types, isEmpty);
    expect(settings.daysBefore, isEmpty);
    expect([settings.hour, settings.minute], [9, 0]);
  });

  test('day counts are kept sorted, without duplicates', () async {
    final container = await _container();
    final notifier = _notifier(container);

    await notifier.addDaysBefore(7);
    await notifier.addDaysBefore(1);
    await notifier.addDaysBefore(7);

    expect(_read(container).daysBefore, [1, 7]);

    await notifier.removeDaysBefore(1);
    expect(_read(container).daysBefore, [7]);
  });

  test('ignores a day count outside 1..365', () async {
    final container = await _container();
    final notifier = _notifier(container);

    await notifier.addDaysBefore(0);
    await notifier.addDaysBefore(366);

    expect(_read(container).daysBefore, isEmpty);
  });

  test('persists what was set, and reads it back', () async {
    final container = await _container();
    final notifier = _notifier(container);
    await notifier.setTypeEnabled(SessionEventType.weekend, enabled: true);
    await notifier.setTypeEnabled(SessionEventType.classroom, enabled: true);
    await notifier.setTypeEnabled(SessionEventType.classroom, enabled: false);
    await notifier.addDaysBefore(3);
    await notifier.setTime(hour: 20, minute: 15);

    final prefs = await SharedPreferences.getInstance();
    final reloaded = await _container({
      advanceNotificationSettingsJsonKey: prefs.getString(
        advanceNotificationSettingsJsonKey,
      )!,
    });

    final settings = _read(reloaded);
    expect(settings.types, {SessionEventType.weekend});
    expect(settings.daysBefore, [3]);
    expect([settings.hour, settings.minute], [20, 15]);
  });

  test('corrupt stored values fall back to the defaults', () async {
    final notJson = _read(
      await _container({advanceNotificationSettingsJsonKey: '{oops'}),
    );
    final badFields = _read(
      await _container({
        advanceNotificationSettingsJsonKey:
            '{"types":["weekend","nope",1],"daysBefore":[0,5,"x",5],'
            '"hour":99,"minute":-1}',
      }),
    );

    expect(notJson.types, isEmpty);
    expect(badFields.types, {SessionEventType.weekend});
    expect(badFields.daysBefore, [5]);
    expect([badFields.hour, badFields.minute], [9, 0]);
  });
}
