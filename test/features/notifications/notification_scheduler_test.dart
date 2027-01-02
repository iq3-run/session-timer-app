import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/notifications/notification_event_source.dart';
import 'package:session_timer/features/notifications/notification_scheduler.dart';
import 'package:session_timer/features/notifications/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_clock.dart';

class _TestOffset extends Notifier<int> {
  @override
  int build() => 0;

  // `Notifier.state` is protected, so changing it goes through here.
  // ignore: use_setters_to_change_properties
  void change(int value) => state = value;
}

final _testOffsetProvider = NotifierProvider<_TestOffset, int>(
  _TestOffset.new,
);

class _TestCandidates extends Notifier<List<FlashEvent>?> {
  @override
  List<FlashEvent>? build() => null;

  // See `_TestOffset.change`.
  // ignore: use_setters_to_change_properties
  void change(List<FlashEvent>? value) => state = value;
}

final _testCandidatesProvider =
    NotifierProvider<_TestCandidates, List<FlashEvent>?>(_TestCandidates.new);

class _RecordingService extends NotificationService {
  _RecordingService() : super(FlutterLocalNotificationsPlugin());

  int clearSuppressedCalls = 0;
  final List<List<FlashEvent>> rescheduled = [];
  final List<int> offsets = [];

  @override
  Future<void> init() async {}

  bool failPermission = false;
  Completer<void>? permissionPrompt;
  Completer<void>? exactCheck;
  bool? exactAllowed = false;

  @override
  Future<void> requestPermissions() async {
    if (failPermission) throw Exception('request failed');
    await permissionPrompt?.future;
  }

  @override
  Future<bool?> exactAlarmsAllowed() async {
    await exactCheck?.future;
    return exactAllowed;
  }

  @override
  bool clearSuppressed() {
    clearSuppressedCalls++;
    // Like the real service: only the first call finds anything to forget.
    final hadAny = suppressed;
    suppressed = false;
    return hadAny;
  }

  bool suppressed = true;
  bool failReschedule = false;

  @override
  Future<void> rescheduleAll(
    List<FlashEvent> events, {
    int ntpOffsetMs = 0,
  }) async {
    rescheduled.add(events);
    offsets.add(ntpOffsetMs);
    if (failReschedule) throw Exception('plugin failed');
  }
}

Future<void> _pumpScheduler(
  WidgetTester tester,
  _RecordingService service,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationServiceProvider.overrideWithValue(service),
        notificationCandidateEventsProvider.overrideWithValue(const []),
      ],
      child: const MaterialApp(
        home: NotificationScheduler(child: SizedBox()),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}

void main() {
  testWidgets('a failed permission request still schedules', (tester) async {
    final service = _RecordingService()..failPermission = true;

    await _pumpScheduler(tester, service);

    expect(service.rescheduled, hasLength(2));
  });

  testWidgets('an unanswered permission prompt does not delay scheduling', (
    tester,
  ) async {
    final service = _RecordingService()..permissionPrompt = Completer<void>();

    await _pumpScheduler(tester, service);

    expect(service.rescheduled, hasLength(1));
  });

  testWidgets('scheduling is queued without waiting for the permission check', (
    tester,
  ) async {
    final service = _RecordingService()..exactCheck = Completer<void>();

    await _pumpScheduler(tester, service);

    expect(service.rescheduled, isNotEmpty);
  });

  testWidgets('resuming reschedules only if exact alarms changed', (
    tester,
  ) async {
    final service = _RecordingService();
    await _pumpScheduler(tester, service);
    service.rescheduled.clear();

    await _resume(tester);
    expect(service.rescheduled, isEmpty);

    service.exactAllowed = true;
    await _resume(tester);
    expect(service.rescheduled, hasLength(1));

    // Revoked again: the alarms have to become inexact ones.
    service.exactAllowed = false;
    await _resume(tester);
    expect(service.rescheduled, hasLength(2));
  });

  testWidgets(
    'leaving the foreground restores notifications cancelled for a flash '
    '(#95)',
    (tester) async {
      final service = _RecordingService();
      final event = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '指定時刻',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider.overrideWithValue(service),
            notificationCandidateEventsProvider.overrideWithValue([event]),
          ],
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      service.rescheduled.clear();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(service.clearSuppressedCalls, 1);
      expect(service.rescheduled, [
        [event],
      ]);
    },
  );

  testWidgets('inactive alone does not restore (the app is still on screen)', (
    tester,
  ) async {
    final service = _RecordingService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
        ],
        child: const MaterialApp(
          home: NotificationScheduler(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    service.rescheduled.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    expect(service.clearSuppressedCalls, 0);
    expect(service.rescheduled, isEmpty);
  });

  testWidgets(
    'nothing suppressed: leaving the foreground does not reschedule',
    (
      tester,
    ) async {
      final service = _RecordingService()..suppressed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationServiceProvider.overrideWithValue(service),
            notificationCandidateEventsProvider.overrideWithValue(const []),
          ],
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      service.rescheduled.clear();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(service.rescheduled, isEmpty);
    },
  );

  testWidgets('returning to the foreground does not reschedule', (
    tester,
  ) async {
    final service = _RecordingService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
        ],
        child: const MaterialApp(
          home: NotificationScheduler(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    service.rescheduled.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(service.clearSuppressedCalls, 0);
    expect(service.rescheduled, isEmpty);
  });

  testWidgets('a failed restore is retried on the next trip to the background '
      'even though the suppression record is already gone', (tester) async {
    final service = _RecordingService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
        ],
        child: const MaterialApp(
          home: NotificationScheduler(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    service.rescheduled.clear();
    service.failReschedule = true;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(service.rescheduled, hasLength(1)); // failed

    // The record is gone now; only the pending flag knows to retry.
    service
      ..suppressed = false
      ..failReschedule = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(service.rescheduled, hasLength(2)); // retried, and succeeded

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(service.rescheduled, hasLength(2)); // done: no more retries
  });

  group('while the candidate events are not known yet (#29)', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      _RecordingService service,
    ) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          key: key,
          overrides: [
            notificationServiceProvider.overrideWithValue(service),
            notificationCandidateEventsProvider.overrideWith(
              (ref) => ref.watch(_testCandidatesProvider),
            ),
          ],
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      return ProviderScope.containerOf(
        tester.element(find.byType(NotificationScheduler)),
      );
    }

    testWidgets(
      'nothing is rescheduled, so registered ones are not cancelled',
      (
        tester,
      ) async {
        final service = _RecordingService();
        await pump(tester, service);

        expect(service.rescheduled, isEmpty);
      },
    );

    testWidgets('the first known list is registered once it arrives', (
      tester,
    ) async {
      final service = _RecordingService();
      final container = await pump(tester, service);
      final event = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '指定時刻',
      );

      container.read(_testCandidatesProvider.notifier).change([event]);
      await tester.pump();

      expect(service.rescheduled, [
        [event],
      ]);
    });

    testWidgets('leaving the foreground does not wipe them, and the restore '
        'is kept pending until the list is known', (tester) async {
      final service = _RecordingService();
      final container = await pump(tester, service);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(service.rescheduled, isEmpty);

      final event = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '指定時刻',
      );
      container.read(_testCandidatesProvider.notifier).change([event]);
      await tester.pump();
      service.rescheduled.clear();
      service.suppressed = false;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // The pending restore ran now that the list is known. It may overlap
      // with the reschedule the arrival itself triggers; what matters is that
      // every pass carried the real list, never an empty one.
      expect(service.rescheduled, isNotEmpty);
      expect(service.rescheduled, everyElement([event]));
    });
  });

  testWidgets('hidden then paused reschedule only once', (tester) async {
    final service = _RecordingService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
        ],
        child: const MaterialApp(
          home: NotificationScheduler(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    service.rescheduled.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(service.rescheduled, hasLength(1));
  });

  group('NTP offset', () {
    testWidgets('is passed along when scheduling, and a change reschedules '
        'what is already registered', (tester) async {
      final service = _RecordingService();
      final event = FlashEvent(
        id: 'target:t1:1',
        instant: DateTime.now().add(const Duration(hours: 1)),
        label: '指定時刻',
      );
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue([event]),
          ntpOffsetMsProvider.overrideWith(
            (ref) => ref.watch(_testOffsetProvider),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      expect(service.offsets.last, 0);
      service.rescheduled.clear();
      service.offsets.clear();

      container.read(_testOffsetProvider.notifier).change(60000);
      await tester.pump();

      expect(service.rescheduled, [
        [event],
      ]);
      expect(service.offsets, [60000]);
    });

    testWidgets('is the exact one, even when the device clock moved too '
        'little for the offset to follow', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final device = FakeDevice();
      final service = _RecordingService();
      final container = ProviderContainer(
        overrides: [
          deviceClockProvider.overrideWithValue(device.clock),
          clockReferenceStoreProvider.overrideWithValue(
            FakeClockReferenceStore(),
          ),
          ntpOffsetFetcherProvider.overrideWithValue(
            (host, {required timeout}) async => 60000,
          ),
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(ntpSyncControllerProvider.notifier)
          .syncNow(defaultNtpServerHost);
      device.setClockBy(const Duration(milliseconds: 900));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();

      expect(container.read(ntpOffsetMsProvider), 60000);
      expect(service.offsets.last, 59100);
    });

    testWidgets('a change under a second does not re-register anything', (
      tester,
    ) async {
      final service = _RecordingService();
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWithValue(service),
          notificationCandidateEventsProvider.overrideWithValue(const []),
          ntpOffsetMsProvider.overrideWith(
            (ref) => ref.watch(_testOffsetProvider),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: NotificationScheduler(child: SizedBox()),
          ),
        ),
      );
      await tester.pump();
      service.rescheduled.clear();

      container.read(_testOffsetProvider.notifier).change(400);
      await tester.pump();
      expect(service.rescheduled, isEmpty);

      // Measured from what is registered (0), not from the last tiny step.
      container.read(_testOffsetProvider.notifier).change(1200);
      await tester.pump();
      expect(service.rescheduled, hasLength(1));
    });
  });
}
