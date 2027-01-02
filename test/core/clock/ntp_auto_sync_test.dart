import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/ntp_auto_sync.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_clock.dart';

void main() {
  late FakeDevice device;
  late FakeClockReferenceStore store;
  late ProviderContainer container;

  /// The servers asked, in order.
  late List<String> asked;

  /// What each answers with; null is no answer.
  late Future<int?> Function(String host) answer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    device = FakeDevice();
    store = FakeClockReferenceStore();
    asked = [];
    answer = (_) async => 500;
    container = ProviderContainer(
      overrides: [
        deviceClockProvider.overrideWithValue(device.clock),
        clockReferenceStoreProvider.overrideWithValue(store),
        ntpOffsetFetcherProvider.overrideWithValue((
          host, {
          required timeout,
        }) async {
          asked.add(host);
          return await answer(host) ?? (throw Exception('offline'));
        }),
      ],
    );
    addTearDown(container.dispose);
  });

  NtpSyncState state() => container.read(ntpSyncControllerProvider).value!;
  NtpSyncController controller() =>
      container.read(ntpSyncControllerProvider.notifier);

  group('NtpAutoSync', () {
    Future<void> start(WidgetTester tester) async {
      final sync = NtpAutoSync(container)..start();
      addTearDown(sync.stop);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.pump();
    }

    /// Lets time pass in steps the timer notices.
    Future<void> pass(WidgetTester tester, int minutes) async {
      for (var i = 0; i < minutes; i++) {
        device.pass(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
      }
    }

    Future<void> go(WidgetTester tester, List<AppLifecycleState> states) async {
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
      await tester.pump();
    }

    const leave = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const comeBack = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];

    testWidgets('syncs at launch, then every hour in front', (tester) async {
      await start(tester);
      expect(asked, hasLength(1));

      await pass(tester, 59);
      expect(asked, hasLength(1));
      await pass(tester, 1);
      expect(asked, hasLength(2));
      await pass(tester, 60);
      expect(asked, hasLength(3));
      expect(asked.toSet(), {defaultNtpServerHost});
    });

    testWidgets('syncs on return only if the last one is an hour old', (
      tester,
    ) async {
      await start(tester);
      await go(tester, leave);
      await pass(tester, 59);
      await go(tester, comeBack);
      expect(asked, hasLength(1));

      await go(tester, leave);
      await pass(tester, 30);
      expect(asked, hasLength(1), reason: 'not while in the background');
      await go(tester, comeBack);
      expect(asked, hasLength(2));
    });

    testWidgets('tries again every five minutes after a failure', (
      tester,
    ) async {
      answer = (_) async => null;
      await start(tester);
      expect(state().status, NtpSyncStatus.failed);

      await pass(tester, 4);
      expect(asked, hasLength(1));
      await pass(tester, 1);
      expect(asked, hasLength(2));

      answer = (_) async => 500;
      await pass(tester, 5);
      expect(asked, hasLength(3));
      expect(state().status, NtpSyncStatus.synced);
      await pass(tester, 59);
      expect(asked, hasLength(3));
    });

    testWidgets('goes on while another app beside it has the focus', (
      tester,
    ) async {
      await start(tester);
      await go(tester, [AppLifecycleState.inactive]);
      await pass(tester, 60);
      expect(asked, hasLength(2));
    });

    testWidgets('a return during a sync that then fails is not forgotten', (
      tester,
    ) async {
      final offline = Completer<int?>();
      answer = (_) => offline.future;
      await start(tester);
      await go(tester, [...leave, ...comeBack]);
      expect(asked, hasLength(1));

      answer = (_) async => 500;
      offline.complete(null);
      await tester.pump();
      await tester.pump();

      expect(asked, hasLength(2));
      expect(state().status, NtpSyncStatus.synced);
    });

    testWidgets('tries again at once on return, but not after a mere glance at '
        'the notifications', (tester) async {
      answer = (_) async => null;
      await start(tester);

      await go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      expect(asked, hasLength(1));
      await go(tester, [...leave, ...comeBack]);
      expect(asked, hasLength(2));
    });
  });

  group('syncIfDue', () {
    test('is due after a reboot, whatever the age', () async {
      await controller().syncNow(defaultNtpServerHost);
      store.boot = 2;
      final again = ProviderContainer(
        overrides: [
          deviceClockProvider.overrideWithValue(device.clock),
          clockReferenceStoreProvider.overrideWithValue(store),
          ntpOffsetFetcherProvider.overrideWithValue((
            host, {
            required timeout,
          }) async {
            asked.add(host);
            return 500;
          }),
        ],
      );
      addTearDown(again.dispose);

      await again.read(ntpSyncControllerProvider.notifier).syncIfDue();

      expect(asked, hasLength(2));
    });

    test('is due after a failure, however fresh the last success', () async {
      await controller().syncNow(defaultNtpServerHost);
      answer = (_) async => null;
      await controller().syncNow(defaultNtpServerHost);
      await controller().syncIfDue();
      expect(asked, hasLength(2), reason: 'not at once');

      device.pass(ntpRetryInterval);
      answer = (_) async => 500;
      await controller().syncIfDue();

      expect(asked, hasLength(3));
      expect(state().status, NtpSyncStatus.synced);
    });

    test('a retry wanted while it runs follows its failure, once', () async {
      final offline = Completer<int?>();
      answer = (_) => offline.future;
      final due = controller().syncIfDue();
      await pumpEventQueue();
      await controller().syncIfDue(retryNow: true);
      offline.complete(null);
      await due;
      await pumpEventQueue();

      expect(asked, hasLength(2));
    });

    test('is due if the count since boot has gone back', () async {
      await controller().syncNow(defaultNtpServerHost);
      device.elapsedMs = 1000;

      await controller().syncIfDue();

      expect(asked, hasLength(2));
    });

    test('runs once at a time and does not report syncing', () async {
      final seen = <NtpSyncStatus?>[];
      container.listen(
        ntpSyncControllerProvider,
        (_, next) => seen.add(next.value?.status),
      );
      final answers = Completer<int?>();
      answer = (_) => answers.future;
      final both = Future.wait([
        controller().syncIfDue(),
        controller().syncIfDue(),
      ]);
      await pumpEventQueue();
      final third = controller().syncIfDue();
      await pumpEventQueue();
      expect(asked, hasLength(1));
      answers.complete(700);
      await both;
      await third;

      expect(asked, hasLength(1));
      expect(state().offsetMs, 700);
      expect(seen, isNot(contains(NtpSyncStatus.syncing)));
    });

    test('a failure keeps the last sync, and says so', () async {
      await controller().syncNow(defaultNtpServerHost);
      device.pass(ntpResyncInterval);
      answer = (_) async => null;

      await controller().syncIfDue();

      expect(state().status, NtpSyncStatus.failed);
      expect(state().offsetMs, 500);
    });

    test('a sync asked for meanwhile waits its turn and wins', () async {
      final first = Completer<int?>();
      answer = (host) async => host == 'other' ? 900 : await first.future;
      final due = controller().syncIfDue();
      await pumpEventQueue();
      final manual = controller().syncNow('other');
      await pumpEventQueue();
      expect(asked, [defaultNtpServerHost], reason: 'one at a time');
      expect(state().status, NtpSyncStatus.syncing);

      first.complete(700);
      await due;
      expect(state().status, NtpSyncStatus.syncing);
      expect(state().serverHost, 'other');
      expect(state().offsetMs, 700, reason: 'good until the other answers');
      await manual;

      expect(asked, [defaultNtpServerHost, 'other']);
      expect(state().status, NtpSyncStatus.synced);
      expect(state().serverHost, 'other');
      expect(state().offsetMs, 900);
    });

    test('does nothing while a sync asked for is running', () async {
      final first = Completer<int?>();
      answer = (_) => first.future;
      final manual = controller().syncNow('other');
      await pumpEventQueue();
      await controller().syncIfDue(retryNow: true);
      first.complete(700);
      await manual;

      expect(asked, ['other']);
    });
  });
}
