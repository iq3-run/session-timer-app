import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_clock_follower.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_clock.dart';

const _hour = Duration(hours: 1);
const _ahead = 90000;

void main() {
  late FakeDevice device;
  late FakeClockReferenceStore store;
  late NtpOffsetFetcher fetcher;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    device = FakeDevice();
    store = FakeClockReferenceStore();
    fetcher = (host, {required timeout}) async => _ahead;
  });

  ProviderContainer newContainer() {
    final container = ProviderContainer(
      overrides: [
        deviceClockProvider.overrideWithValue(device.clock),
        clockReferenceStoreProvider.overrideWithValue(store),
        ntpOffsetFetcherProvider.overrideWithValue(
          (host, {required timeout}) => fetcher(host, timeout: timeout),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// One run of the app: what an earlier one left is in [store].
  Future<ProviderContainer> start() async {
    final container = newContainer();
    await container.read(ntpSyncControllerProvider.future);
    return container;
  }

  Future<void> sync(ProviderContainer container) => container
      .read(ntpSyncControllerProvider.notifier)
      .syncNow('ntp.example.com');

  NtpSyncState stateOf(ProviderContainer container) =>
      container.read(ntpSyncControllerProvider).value!;

  int nowOf(ProviderContainer container) =>
      container.read(correctedNowProvider)().millisecondsSinceEpoch;

  group('after a sync', () {
    test('a change of the device clock does not move the time', () async {
      final container = await start();
      await sync(container);

      device
        ..pass(const Duration(seconds: 5))
        ..setClockBy(_hour);

      expect(nowOf(container), fakeClockStartMs + _ahead + 5000);
    });

    test('the offset follows the device clock, in steps of a second', () async {
      final container = await start();
      await sync(container);
      final notifier = container.read(ntpSyncControllerProvider.notifier);

      device.setClockBy(const Duration(milliseconds: 999));
      notifier.followDeviceClock();
      expect(container.read(ntpOffsetMsProvider), _ahead);

      device.setClockBy(const Duration(milliseconds: 1));
      notifier.followDeviceClock();
      expect(container.read(ntpOffsetMsProvider), _ahead - 1000);
      expect(stateOf(container).status, NtpSyncStatus.synced);
    });

    test('a tick is on the second of the server, whatever the device clock '
        'did since', () async {
      final container = await start();
      await sync(container);
      final ticks = <int>[];
      container.listen(
        nowProvider,
        (_, next) => ticks.add(next.value!.millisecondsSinceEpoch),
      );
      await Future<void>.delayed(Duration.zero);

      // Too little for the offset to follow.
      device
        ..pass(const Duration(seconds: 1))
        ..setClockBy(const Duration(milliseconds: 999));
      await Future<void>.delayed(const Duration(milliseconds: 1100));

      expect(ticks, [
        fakeClockStartMs + _ahead,
        fakeClockStartMs + _ahead + 1000,
      ]);
    });

    test('the offset handed to alarms is exact', () async {
      final container = await start();
      await sync(container);

      device.setClockBy(const Duration(milliseconds: 900));

      expect(container.read(currentNtpOffsetMsProvider)(), _ahead - 900);
    });

    test('a failed save still corrects this run', () async {
      store.failWrites = true;
      final container = await start();
      await sync(container);

      expect(stateOf(container).status, NtpSyncStatus.synced);
      expect(nowOf(container), fakeClockStartMs + _ahead);
    });
  });

  group('the next start', () {
    setUp(() async => sync(await start()));

    test('has the time right even if the clock was set in between', () async {
      device
        ..pass(_hour)
        ..setClockBy(-_hour);
      final container = await start();

      expect(stateOf(container).status, NtpSyncStatus.restored);
      expect(
        nowOf(container),
        fakeClockStartMs + _ahead + _hour.inMilliseconds,
      );
      expect(
        container.read(ntpOffsetMsProvider),
        _ahead + _hour.inMilliseconds,
      );
    });

    for (final boot in [2, null]) {
      test('applies the saved offset when the boot count is $boot', () async {
        store.boot = boot;
        device
          ..elapsedMs = 9000000
          ..deviceMs += 777;
        final container = await start();

        expect(nowOf(container), device.deviceMs + _ahead);
      });
    }

    for (final (name, whileRunning) in [
      ('while the app ran', true),
      ('before the app was opened again', false),
    ]) {
      test('a clock put right $name stays right after a reboot', () async {
        final container = await start();
        device.setClockBy(const Duration(milliseconds: _ahead));
        if (whileRunning) {
          container
              .read(ntpSyncControllerProvider.notifier)
              .followDeviceClock();
        } else {
          await start();
        }
        await Future<void>.delayed(Duration.zero);

        store.boot = 2;
        device.elapsedMs = 5;
        expect(nowOf(await start()), device.deviceMs);
      });
    }

    test('a sync asked for while loading still falls back on it', () async {
      fetcher = (host, {required timeout}) async => throw Exception('offline');
      final container = newContainer();
      await sync(container);

      expect(stateOf(container).status, NtpSyncStatus.failed);
      expect(nowOf(container), fakeClockStartMs + _ahead);
    });

    test('keeps the saved time when its own sync fails', () async {
      final container = await start();
      fetcher = (host, {required timeout}) async => throw Exception('offline');
      await sync(container);

      expect(stateOf(container).status, NtpSyncStatus.failed);
      expect(nowOf(container), fakeClockStartMs + _ahead);
    });

    test(
      'runs on the device clock when the saved sync is unreadable',
      () async {
        store.failReads = true;
        expect(nowOf(await start()), fakeClockStartMs);

        store
          ..failReads = false
          ..text = 'broken';
        final container = await start();
        expect(nowOf(container), fakeClockStartMs);
        expect(stateOf(container).status, NtpSyncStatus.unsynced);
      },
    );
  });

  group('an answer that cannot be right is refused', () {
    Future<void> expectRefused() async {
      final container = await start();
      await sync(container);
      expect(stateOf(container).status, NtpSyncStatus.failed);
      expect(nowOf(container), device.deviceMs);
      expect(store.text, isNull);
    }

    test('a time before this app existed', () async {
      fetcher = (host, {required timeout}) async =>
          -const Duration(days: 400).inMilliseconds;
      await expectRefused();
    });

    test('a device clock set while waiting', () async {
      fetcher = (host, {required timeout}) async {
        device.setClockBy(const Duration(seconds: 1));
        return _ahead;
      };
      await expectRefused();
    });

    test('but not one that merely took long', () async {
      fetcher = (host, {required timeout}) async {
        device.pass(const Duration(seconds: 4));
        return _ahead;
      };
      final container = await start();
      await sync(container);

      expect(stateOf(container).status, NtpSyncStatus.synced);
      expect(nowOf(container), device.deviceMs + _ahead);
    });
  });

  testWidgets('a server that never answers fails after the total timeout', (
    tester,
  ) async {
    fetcher = (host, {required timeout}) => Completer<int>().future;
    final container = await start();
    unawaited(sync(container));

    await tester.pump();
    await tester.pump(ntpSyncTotalTimeout - const Duration(milliseconds: 1));
    expect(stateOf(container).status, NtpSyncStatus.syncing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(stateOf(container).status, NtpSyncStatus.failed);
  });

  testWidgets('the mounted follower notices a change within a second', (
    tester,
  ) async {
    final container = await start();
    await sync(container);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const NtpClockFollower(child: SizedBox()),
      ),
    );

    device
      ..pass(const Duration(seconds: 1))
      ..setClockBy(_hour);
    await tester.pump(const Duration(seconds: 1));

    expect(
      container.read(ntpOffsetMsProvider),
      _ahead - _hour.inMilliseconds,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
