import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/notifications/notification_service.dart';

// flutter_local_notifications dispatches to a platform-specific
// implementation based on `defaultTargetPlatform`, all of which funnel
// through this single method channel — mocking it here (forced to Android,
// since that's this project's primary target) is the only way to observe
// what NotificationService actually asks the plugin to do, since the
// plugin's own public class can't be subclassed for a fake (its generative
// constructor is private).
const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

class _RecordedCall {
  _RecordedCall(this.method, this.arguments);
  final String method;
  final Object? arguments;
}

/// `scheduleMode` and the `AndroidNotificationDetails` fields (e.g.
/// `importance`) are nested under `platformSpecifics` in the plugin's
/// `zonedSchedule` method-channel arguments, not top-level.
Map<dynamic, dynamic> _platformSpecifics(Map<dynamic, dynamic> arguments) =>
    arguments['platformSpecifics']! as Map<dynamic, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<_RecordedCall> calls;
  late bool canScheduleExactAlarms;
  Completer<void>? cancelAllGate;

  setUp(() {
    calls = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    // Normally done by the generated plugin registrant at native app
    // startup — `flutter test` never runs that, so
    // `FlutterLocalNotificationsPlatform.instance` is otherwise left
    // uninitialized.
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    canScheduleExactAlarms = false;
    cancelAllGate = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(_RecordedCall(call.method, call.arguments));
          return switch (call.method) {
            'initialize' => true,
            'cancelAllPendingNotifications' => await cancelAllGate?.future,
            'canScheduleExactNotifications' => canScheduleExactAlarms,
            _ => null,
          };
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  NotificationService buildService() => NotificationService(
    FlutterLocalNotificationsPlugin(),
    localTimezoneIdentifier: () async => 'Etc/UTC',
  );

  group('NotificationService.requestPermissions', () {
    test('asks for notifications but not for exact alarms', () async {
      await buildService().requestPermissions();

      final methods = calls.map((c) => c.method);
      expect(methods, contains('requestNotificationsPermission'));
      expect(methods, isNot(contains('requestExactAlarmsPermission')));
    });

    test('exact alarms are requested only when asked for', () async {
      await buildService().requestExactAlarms();

      expect(
        calls.map((c) => c.method),
        contains('requestExactAlarmsPermission'),
      );
    });
  });

  group('NotificationService.rescheduleAll', () {
    test('cancels all pending notifications before rescheduling', () async {
      final service = buildService();

      await service.rescheduleAll(const []);

      expect(
        calls.map((c) => c.method),
        contains('cancelAllPendingNotifications'),
      );
    });

    test('skips events whose instant has already passed', () async {
      final service = buildService();
      final past = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().subtract(const Duration(minutes: 1)),
        label: '過去',
      );

      await service.rescheduleAll([past]);

      expect(calls.where((c) => c.method == 'zonedSchedule'), isEmpty);
    });

    test('schedules future events with their label as the body', () async {
      final service = buildService();
      final future = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '指定時刻になりました',
      );

      await service.rescheduleAll([future]);

      final scheduled = calls.where((c) => c.method == 'zonedSchedule');
      expect(scheduled, hasLength(1));
      final arguments = scheduled.single.arguments! as Map<dynamic, dynamic>;
      expect(arguments['body'], '指定時刻になりました');
    });

    group('with an NTP offset', () {
      DateTime scheduledAt(_RecordedCall call) => DateTime.parse(
        (call.arguments! as Map<dynamic, dynamic>)['scheduledDateTimeISO8601']!
            as String,
      );

      test('registers each alarm earlier by the offset, so it rings when '
          'the corrected clock reaches the instant', () async {
        final service = buildService();
        final instant = DateTime.now().add(const Duration(hours: 1));
        final event = FlashEvent(id: 'a', instant: instant, label: 'x');

        await service.rescheduleAll([event], ntpOffsetMs: 60000);

        final at = scheduledAt(
          calls.singleWhere((c) => c.method == 'zonedSchedule'),
        );
        final expected = instant.subtract(const Duration(seconds: 60));
        expect(
          at.difference(expected).abs(),
          lessThan(const Duration(seconds: 1)),
        );
      });

      test('a device clock that is ahead (negative offset) registers it '
          'later', () async {
        final service = buildService();
        final instant = DateTime.now().add(const Duration(seconds: 30));
        final event = FlashEvent(id: 'a', instant: instant, label: 'x');

        await service.rescheduleAll([event], ntpOffsetMs: -60000);

        final at = scheduledAt(
          calls.singleWhere((c) => c.method == 'zonedSchedule'),
        );
        final expected = instant.add(const Duration(seconds: 60));
        expect(
          at.difference(expected).abs(),
          lessThan(const Duration(seconds: 1)),
        );
      });

      test('skips an event that has already passed by the corrected clock, '
          'though the device clock has not reached it', () async {
        final service = buildService();
        final event = FlashEvent(
          id: 'a',
          instant: DateTime.now().add(const Duration(seconds: 30)),
          label: 'x',
        );

        await service.rescheduleAll([event], ntpOffsetMs: 60000);

        expect(calls.where((c) => c.method == 'zonedSchedule'), isEmpty);
      });
    });

    test('sends advance notices on their own, quieter channel', () async {
      final service = buildService();
      final instant = DateTime.now().add(const Duration(hours: 1));

      await service.rescheduleAll([
        FlashEvent(id: 'flash', instant: instant, label: 'f'),
        FlashEvent(
          id: 'advance',
          instant: instant,
          label: 'a',
          kind: FlashEventKind.advance,
        ),
      ]);

      final channels = {
        for (final call in calls.where((c) => c.method == 'zonedSchedule'))
          (call.arguments!
              as Map<dynamic, dynamic>)['body']: _platformSpecifics(
            call.arguments! as Map<dynamic, dynamic>,
          ),
      };
      expect(channels['f']!['channelId'], 'flash_points_v2');
      expect(channels['f']!['importance'], Importance.max.value);
      expect(channels['a']!['channelId'], 'session_advance');
      expect(channels['a']!['importance'], Importance.defaultImportance.value);
    });

    test('creates both channels up front, so they can be changed before '
        'their first notification', () async {
      final service = buildService();

      await service.init();

      final importances = {
        for (final call in calls.where(
          (c) => c.method == 'createNotificationChannel',
        ))
          (call.arguments! as Map<dynamic, dynamic>)['id']:
              (call.arguments! as Map<dynamic, dynamic>)['importance'],
      };
      expect(importances, {
        'flash_points_v2': Importance.max.value,
        'session_advance': Importance.defaultImportance.value,
      });
    });

    test(
      'still schedules when a channel cannot be created',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
              calls.add(_RecordedCall(call.method, call.arguments));
              if (call.method == 'createNotificationChannel') {
                throw PlatformException(code: 'failed');
              }
              return call.method == 'initialize' ? true : null;
            });
        final service = buildService();
        final future = FlashEvent(
          id: 'target:t1:1',
          instant: DateTime.now().add(const Duration(hours: 1)),
          label: 'test',
        );

        await service.rescheduleAll([future]);

        expect(
          calls.where((c) => c.method == 'createNotificationChannel'),
          hasLength(2),
        );
        expect(calls.map((c) => c.method), contains('zonedSchedule'));
      },
    );

    test('on iOS, schedules only the 64 soonest events', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      IOSFlutterLocalNotificationsPlugin.registerWith();
      final service = buildService();
      final base = DateTime.now().add(const Duration(hours: 1));
      // Latest first, so keeping the soonest needs a sort.
      final events = [
        for (var i = 69; i >= 0; i--)
          FlashEvent(
            id: 'e$i',
            instant: base.add(Duration(minutes: i)),
            label: 'e$i',
          ),
      ];

      await service.rescheduleAll(events);

      final bodies = {
        for (final call in calls.where((c) => c.method == 'zonedSchedule'))
          (call.arguments! as Map<dynamic, dynamic>)['body'],
      };
      expect(bodies, {for (var i = 0; i < 64; i++) 'e$i'});
    });

    test('derives a stable, deterministic id from the event id', () async {
      final service = buildService();
      final event = FlashEvent(
        id: 'completion:123456:10',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '残り10分',
      );

      await service.rescheduleAll([event]);
      final firstArgs =
          calls.singleWhere((c) => c.method == 'zonedSchedule').arguments!
              as Map<dynamic, dynamic>;
      calls.clear();
      await service.rescheduleAll([event]);
      final secondArgs =
          calls.singleWhere((c) => c.method == 'zonedSchedule').arguments!
              as Map<dynamic, dynamic>;

      expect(secondArgs['id'], firstArgs['id']);
      expect(firstArgs['id'] as int, greaterThanOrEqualTo(0));
    });

    test(
      'schedules exactly when the user has granted exact-alarm permission',
      () async {
        canScheduleExactAlarms = true;
        final service = buildService();
        final future = FlashEvent(
          id: 'target:t1:1',
          instant: DateTime.now().add(const Duration(hours: 1)),
          label: 'test',
        );

        await service.rescheduleAll([future]);

        final scheduled = calls.singleWhere(
          (c) => c.method == 'zonedSchedule',
        );
        final arguments = scheduled.arguments! as Map<dynamic, dynamic>;
        expect(
          _platformSpecifics(arguments)['scheduleMode'],
          AndroidScheduleMode.exactAllowWhileIdle.name,
        );
      },
    );

    test(
      'falls back to inexact scheduling without exact-alarm permission',
      () async {
        canScheduleExactAlarms = false;
        final service = buildService();
        final future = FlashEvent(
          id: 'target:t1:1',
          instant: DateTime.now().add(const Duration(hours: 1)),
          label: 'test',
        );

        await service.rescheduleAll([future]);

        final scheduled = calls.singleWhere(
          (c) => c.method == 'zonedSchedule',
        );
        final arguments = scheduled.arguments! as Map<dynamic, dynamic>;
        expect(
          _platformSpecifics(arguments)['scheduleMode'],
          AndroidScheduleMode.inexactAllowWhileIdle.name,
        );
      },
    );

    test(
      'schedules at max importance and high priority so it can appear as '
      'a heads-up popup',
      () async {
        final service = buildService();
        final future = FlashEvent(
          id: 'target:t1:1',
          instant: DateTime.now().add(const Duration(hours: 1)),
          label: 'test',
        );

        await service.rescheduleAll([future]);

        final scheduled = calls.singleWhere(
          (c) => c.method == 'zonedSchedule',
        );
        final arguments = scheduled.arguments! as Map<dynamic, dynamic>;
        final platformSpecifics = _platformSpecifics(arguments);
        expect(platformSpecifics['importance'], Importance.max.value);
        expect(platformSpecifics['priority'], Priority.high.value);
      },
    );

    test(
      'serializes overlapping calls instead of interleaving their '
      'cancelAll/zonedSchedule steps',
      () async {
        // Gate 'zonedSchedule' so the first call can't finish until the
        // test releases it — if the two calls below weren't serialized,
        // the second call's (ungated) cancelAll() would run while the
        // first call is still stuck waiting, landing before the first
        // call's zonedSchedule instead of after it.
        final zonedScheduleGate = Completer<void>();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_channel, (call) async {
              calls.add(_RecordedCall(call.method, call.arguments));
              if (call.method == 'zonedSchedule') {
                await zonedScheduleGate.future;
              }
              return switch (call.method) {
                'initialize' => true,
                _ => null,
              };
            });
        final service = buildService();
        final eventA = FlashEvent(
          id: 'a',
          instant: DateTime.now().add(const Duration(hours: 1)),
          label: 'A',
        );
        final eventB = FlashEvent(
          id: 'b',
          instant: DateTime.now().add(const Duration(hours: 2)),
          label: 'B',
        );

        final first = service.rescheduleAll([eventA]);
        final second = service.rescheduleAll([eventB]);
        zonedScheduleGate.complete();
        await Future.wait([first, second]);

        expect(calls.map((c) => c.method).toList(), [
          'initialize',
          'createNotificationChannel',
          'createNotificationChannel',
          'cancelAllPendingNotifications',
          'canScheduleExactNotifications',
          'zonedSchedule',
          'cancelAllPendingNotifications',
          'canScheduleExactNotifications',
          'zonedSchedule',
        ]);
        final scheduledBodies = calls
            .where((c) => c.method == 'zonedSchedule')
            .map((c) => (c.arguments! as Map<dynamic, dynamic>)['body'])
            .toList();
        expect(scheduledBodies, ['A', 'B']);
      },
    );
  });

  group('NotificationService.cancelForEvent (#95)', () {
    FlashEvent futureEvent() => FlashEvent(
      id: 'target:t1:1',
      instant: DateTime.now().add(const Duration(hours: 1)),
      label: '指定時刻になりました',
    );

    test(
      'cancels the notification under the id it was scheduled with',
      () async {
        final service = buildService();
        final event = futureEvent();
        await service.rescheduleAll([event]);
        final scheduledId =
            (calls.singleWhere((c) => c.method == 'zonedSchedule').arguments!
                as Map<dynamic, dynamic>)['id'];
        calls.clear();

        await service.cancelForEvent(event);

        final cancel = calls.singleWhere((c) => c.method == 'cancel');
        expect((cancel.arguments! as Map<dynamic, dynamic>)['id'], scheduledId);
      },
    );

    test('runs after a reschedule that is still in flight', () async {
      final service = buildService();
      final event = futureEvent();
      // A different, unsuppressed event, so the in-flight reschedule really
      // reaches `zonedSchedule` (the suppressed one is skipped).
      final other = FlashEvent(
        id: 'target:t2:1',
        instant: DateTime.now().add(const Duration(hours: 2)),
        label: '別の指定時刻',
      );
      cancelAllGate = Completer<void>();

      final reschedule = service.rescheduleAll([event, other]);
      final cancel = service.cancelForEvent(event);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((c) => c.method), isNot(contains('cancel')));

      cancelAllGate!.complete();
      await Future.wait([reschedule, cancel]);
      final methods = calls.map((c) => c.method).toList();
      expect(methods, contains('zonedSchedule'));
      expect(methods, contains('cancel'));
      expect(
        methods.lastIndexOf('zonedSchedule'),
        lessThan(methods.indexOf('cancel')),
      );
    });

    test('a later reschedule does not bring the notification back', () async {
      final service = buildService();
      final event = futureEvent();
      final other = FlashEvent(
        id: 'target:t2:1',
        instant: DateTime.now().add(const Duration(hours: 2)),
        label: '別の指定時刻',
      );
      await service.cancelForEvent(event);
      calls.clear();

      await service.rescheduleAll([event, other]);

      final scheduled = calls.where((c) => c.method == 'zonedSchedule');
      expect(scheduled, hasLength(1));
      expect(
        (scheduled.single.arguments! as Map<dynamic, dynamic>)['body'],
        '別の指定時刻',
      );
    });

    test('clearSuppressed lets the next reschedule bring it back', () async {
      final service = buildService();
      final event = futureEvent();
      await service.cancelForEvent(event);
      expect(service.clearSuppressed(), isTrue);
      expect(service.clearSuppressed(), isFalse); // nothing left to forget
      calls.clear();

      await service.rescheduleAll([event]);

      expect(calls.where((c) => c.method == 'zonedSchedule'), hasLength(1));
    });
  });
}
