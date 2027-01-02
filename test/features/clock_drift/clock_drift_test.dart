import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/clock_drift/clock_drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_clock.dart';

void main() {
  late FakeDevice device;
  late FakeClockReferenceStore store;
  late int offsetMs;
  late StreamController<DateTime> ticks;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    device = FakeDevice();
    store = FakeClockReferenceStore();
    ticks = StreamController();
  });
  tearDown(() => unawaited(ticks.close()));

  ProviderContainer start() {
    final container = ProviderContainer(
      overrides: [
        deviceClockProvider.overrideWithValue(device.clock),
        nowProvider.overrideWith((ref) => ticks.stream),
        clockReferenceStoreProvider.overrideWithValue(store),
        ntpOffsetFetcherProvider.overrideWithValue(
          (host, {required timeout}) async => offsetMs,
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ProviderContainer> synced(int offset) async {
    offsetMs = offset;
    final container = start();
    await container
        .read(ntpSyncControllerProvider.notifier)
        .syncNow(defaultNtpServerHost);
    return container;
  }

  for (final (offset, expected) in [
    (1999, null),
    (-1999, null),
    (2000, const Duration(seconds: -2)),
    (-2000, const Duration(seconds: 2)),
  ]) {
    test('with $offset ms to add, the drift told is $expected', () async {
      final container = await synced(offset);
      expect(container.read(clockDriftProvider), expected);
    });
  }

  test('nothing is told before a sync', () async {
    final container = start();
    await container.read(ntpSyncControllerProvider.future);
    expect(container.read(clockDriftProvider), isNull);
  });

  test('is told for a day after the sync', () async {
    final container = await synced(-5000)
      ..listen(clockDriftProvider, (_, _) {});
    Future<void> pass(Duration time) async {
      device.pass(time);
      ticks.add(device.clock.now());
      await pumpEventQueue();
    }

    await pass(const Duration(hours: 24));
    expect(container.read(clockDriftProvider), isNotNull);

    await pass(const Duration(seconds: 1));
    expect(container.read(clockDriftProvider), isNull);
  });

  test('is gone once the clock is put right, back if set wrong', () async {
    final container = await synced(-60000);
    final controller = container.read(ntpSyncControllerProvider.notifier);
    device.setClockBy(const Duration(minutes: -1));
    controller.followDeviceClock();
    expect(container.read(clockDriftProvider), isNull);

    device.setClockBy(const Duration(minutes: -10));
    controller.followDeviceClock();
    expect(
      container.read(clockDriftProvider),
      const Duration(minutes: -10),
    );
  });

  test('is not told while the sync state is an error', () async {
    final container = await synced(-5000);
    final controller = container.read(ntpSyncControllerProvider.notifier);
    final before = controller.state;
    controller.state = AsyncError<NtpSyncState>(
      Exception('save failed'),
      StackTrace.empty,
      // The old value stays readable, as after a failed save.
      // ignore: invalid_use_of_internal_member
    ).copyWithPrevious(before);
    expect(container.read(ntpReferenceProvider), isNotNull);
    expect(container.read(clockDriftProvider), isNull);

    controller.state = before;
    expect(container.read(clockDriftProvider), isNotNull);
  });

  test('is not told from a sync before a reboot', () async {
    await synced(-5000);
    store.boot = 2;
    final container = start();
    await container.read(ntpSyncControllerProvider.future);
    expect(container.read(ntpOffsetMsProvider), -5000);
    expect(container.read(clockDriftProvider), isNull);
  });

  group('clockDriftMessage', () {
    for (final (drift, expected) in [
      (const Duration(milliseconds: 2400), '2秒進んで'),
      (const Duration(milliseconds: -59600), '1分遅れて'),
      (const Duration(seconds: 90), '1分30秒進んで'),
      (const Duration(minutes: 10, seconds: 20), '10分進んで'),
      (const Duration(minutes: 59, seconds: 50), '1時間進んで'),
      (const Duration(hours: -2, minutes: -5), '2時間5分遅れて'),
      (const Duration(hours: 23, minutes: 59, seconds: 50), '1日進んで'),
      (const Duration(days: 3, hours: 4), '3日4時間進んで'),
    ]) {
      test('$drift', () {
        expect(clockDriftMessage(drift), '端末の時計が約$expectedいます');
      });
    }
  });
}
