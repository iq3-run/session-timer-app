import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntp_dart/ntp_dart.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

ProviderContainer _buildContainer({required NtpOffsetFetcher fetcher}) {
  return ProviderContainer(
    overrides: [ntpOffsetFetcherProvider.overrideWithValue(fetcher)],
  );
}

Future<int> _neverCalled(String host, {required Duration timeout}) {
  fail('the offset fetcher must not be called');
}

/// Same shape as the `_FlakyStore` test double already duplicated across
/// `flash_points_controller_test.dart`/`stopwatch_controller_test.dart`/
/// `time_targets_controller_test.dart` — makes the next write report
/// failure without a full fake platform implementation.
class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.empty() : super.empty();

  bool failNextWrite = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failNextWrite) {
      failNextWrite = false;
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  group('NtpSyncController.build', () {
    test('defaults to NICT when nothing is persisted', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(fetcher: _neverCalled);
      addTearDown(container.dispose);

      final state = await container.read(ntpSyncControllerProvider.future);

      expect(state.serverHost, defaultNtpServerHost);
      expect(state.status, NtpSyncStatus.unsynced);
    });

    test('loads a previously persisted server host', () async {
      SharedPreferences.setMockInitialValues({
        ntpServerHostKey: 'pool.ntp.org',
      });
      final container = _buildContainer(fetcher: _neverCalled);
      addTearDown(container.dispose);

      final state = await container.read(ntpSyncControllerProvider.future);

      expect(state.serverHost, 'pool.ntp.org');
      expect(state.status, NtpSyncStatus.unsynced);
    });

    test('never queries the network on its own', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(fetcher: _neverCalled);
      addTearDown(container.dispose);

      await container.read(ntpSyncControllerProvider.future);
    });
  });

  group('NtpSyncController.syncNow', () {
    test(
      'applies the fetched offset and persists the host on success',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = _buildContainer(
          fetcher: (host, {required timeout}) async => 1234,
        );
        addTearDown(container.dispose);
        await container.read(ntpSyncControllerProvider.future);

        await container
            .read(ntpSyncControllerProvider.notifier)
            .syncNow('time.example.com');
        final state = container.read(ntpSyncControllerProvider).value!;
        final prefs = await container.read(sharedPreferencesProvider.future);

        expect(state.status, NtpSyncStatus.synced);
        expect(state.offsetMs, 1234);
        expect(state.serverHost, 'time.example.com');
        expect(prefs.getString(ntpServerHostKey), 'time.example.com');
      },
    );

    test('falls back to failed, but still persists the host', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(
        fetcher: (host, {required timeout}) async =>
            throw Exception('no network'),
      );
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);

      await container
          .read(ntpSyncControllerProvider.notifier)
          .syncNow('unreachable.example.com');
      final state = container.read(ntpSyncControllerProvider).value!;
      final prefs = await container.read(sharedPreferencesProvider.future);

      expect(state.status, NtpSyncStatus.failed);
      expect(state.offsetMs, 0);
      expect(prefs.getString(ntpServerHostKey), 'unreachable.example.com');
    });

    test('a failure after a success keeps the last offset and its time, so '
        'the clock does not fall back to the device clock', () async {
      SharedPreferences.setMockInitialValues({});
      var reachable = true;
      final container = ProviderContainer(
        overrides: [
          ntpOffsetFetcherProvider.overrideWithValue(
            (host, {required timeout}) async =>
                reachable ? 90000 : throw Exception('no network'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);
      final notifier = container.read(ntpSyncControllerProvider.notifier);
      await notifier.syncNow('ntp.example.com');
      final syncedAt = container
          .read(ntpSyncControllerProvider)
          .value!
          .lastSyncedAt;

      reachable = false;
      await notifier.syncNow('ntp.example.com');
      final state = container.read(ntpSyncControllerProvider).value!;

      expect(state.status, NtpSyncStatus.failed);
      expect(state.offsetMs, 90000);
      expect(state.lastSyncedAt, syncedAt);
      expect(container.read(ntpOffsetMsProvider), 90000);
    });

    test(
      'also falls back to failed for a thrown value that is not an Exception',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = _buildContainer(
          fetcher: (host, {required timeout}) =>
              Future<int>.error('Could not resolve address for $host.'),
        );
        addTearDown(container.dispose);
        await container.read(ntpSyncControllerProvider.future);

        await container
            .read(ntpSyncControllerProvider.notifier)
            .syncNow('unresolvable.example.com');
        final state = container.read(ntpSyncControllerProvider).value!;

        expect(state.status, NtpSyncStatus.failed);
      },
    );

    test(
      'a failed host persist surfaces as AsyncError instead of proceeding '
      'to sync as if it succeeded',
      () async {
        final previousStore = SharedPreferencesStorePlatform.instance;
        addTearDown(
          () => SharedPreferencesStorePlatform.instance = previousStore,
        );
        SharedPreferences.setMockInitialValues({});
        final store = _FlakyStore.empty();
        SharedPreferencesStorePlatform.instance = store;
        final container = _buildContainer(fetcher: _neverCalled);
        addTearDown(container.dispose);
        await container.read(ntpSyncControllerProvider.future);

        store.failNextWrite = true;
        await container
            .read(ntpSyncControllerProvider.notifier)
            .syncNow('time.example.com');

        expect(
          container.read(ntpSyncControllerProvider),
          isA<AsyncError<NtpSyncState>>(),
        );
      },
    );

    test(
      'a failed prefs write on a re-sync also keeps the last offset',
      () async {
        final previousStore = SharedPreferencesStorePlatform.instance;
        addTearDown(
          () => SharedPreferencesStorePlatform.instance = previousStore,
        );
        SharedPreferences.setMockInitialValues({});
        final store = _FlakyStore.empty();
        SharedPreferencesStorePlatform.instance = store;
        final container = _buildContainer(
          fetcher: (host, {required timeout}) async => 90000,
        );
        addTearDown(container.dispose);
        await container.read(ntpSyncControllerProvider.future);
        final notifier = container.read(ntpSyncControllerProvider.notifier);
        await notifier.syncNow('ntp.example.com');
        expect(container.read(ntpOffsetMsProvider), 90000);

        store.failNextWrite = true;
        await notifier.syncNow('ntp.example.com');

        expect(
          container.read(ntpSyncControllerProvider),
          isA<AsyncError<NtpSyncState>>(),
        );
        expect(container.read(ntpOffsetMsProvider), 90000);
      },
    );

    test(
      'lastSyncedAt reflects the NTP-corrected time, not raw device time',
      () async {
        SharedPreferences.setMockInitialValues({});
        const offsetMs = 90000;
        final container = _buildContainer(
          fetcher: (host, {required timeout}) async => offsetMs,
        );
        addTearDown(container.dispose);
        await container.read(ntpSyncControllerProvider.future);

        final before = DateTime.now();
        await container
            .read(ntpSyncControllerProvider.notifier)
            .syncNow(defaultNtpServerHost);
        final after = DateTime.now();
        final syncedAt = container
            .read(ntpSyncControllerProvider)
            .value!
            .lastSyncedAt!;

        expect(
          syncedAt.difference(before).inMilliseconds,
          greaterThanOrEqualTo(offsetMs),
        );
        expect(
          syncedAt.difference(after).inMilliseconds,
          lessThanOrEqualTo(offsetMs + 1000),
        );
      },
    );

    test('blank input falls back to the default host', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(
        fetcher: (host, {required timeout}) async => 0,
      );
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);

      await container.read(ntpSyncControllerProvider.notifier).syncNow('   ');
      final state = container.read(ntpSyncControllerProvider).value!;

      expect(state.serverHost, defaultNtpServerHost);
    });
  });

  group('ntpOffsetMsProvider', () {
    test('is 0 before any successful sync', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(fetcher: _neverCalled);
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);

      expect(container.read(ntpOffsetMsProvider), 0);
    });

    test('reflects the offset from the most recent successful sync', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(
        fetcher: (host, {required timeout}) async => 4321,
      );
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);

      await container
          .read(ntpSyncControllerProvider.notifier)
          .syncNow(defaultNtpServerHost);

      expect(container.read(ntpOffsetMsProvider), 4321);
    });

    test('resets to 0 once a sync fails', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _buildContainer(
        fetcher: (host, {required timeout}) async =>
            throw Exception('no network'),
      );
      addTearDown(container.dispose);
      await container.read(ntpSyncControllerProvider.future);

      await container
          .read(ntpSyncControllerProvider.notifier)
          .syncNow(defaultNtpServerHost);

      expect(container.read(ntpOffsetMsProvider), 0);
    });
  });

  group('fetchNtpOffsetMs', () {
    Future<int> fetchFrom(
      Duration serverAhead, {
      _ReplyShape shape = const _ReplyShape(),
    }) async {
      final server = await _startFakeServer(serverAhead, shape);
      addTearDown(server.close);
      return fetchNtpOffsetMs(
        InternetAddress.loopbackIPv4.address,
        port: server.port,
        timeout: const Duration(seconds: 2),
      );
    }

    test('is positive when the server is ahead of the device', () async {
      expect(await fetchFrom(const Duration(seconds: 10)), closeTo(10000, 500));
    });

    test('is negative when the server is behind the device', () async {
      expect(
        await fetchFrom(const Duration(seconds: -10)),
        closeTo(-10000, 500),
      );
    });

    for (final (name, shape) in const [
      ('stratum 16', _ReplyShape(stratum: 16)),
      ("a Kiss-o'-Death (stratum 0)", _ReplyShape(stratum: 0)),
      ('an unsynchronised server (leap 3)', _ReplyShape(leap: 3)),
    ]) {
      test('rejects $name', () async {
        await expectLater(
          fetchFrom(Duration.zero, shape: shape),
          // A timeout would mean the fake never answered.
          throwsA(
            allOf(isA<NtpException>(), isNot(isA<TimeoutException>())),
          ),
        );
      });
    }

    test('ignores a reply to some other request until it times out', () async {
      await expectLater(
        fetchFrom(Duration.zero, shape: const _ReplyShape(echoOrigin: false)),
        throwsA(isA<NtpTimeoutException>()),
      );
    });
  });
}

/// The header fields of a fake reply that the tests vary.
class _ReplyShape {
  const _ReplyShape({this.stratum = 1, this.leap = 0, this.echoOrigin = true});

  final int stratum;
  final int leap;
  final bool echoOrigin;
}

/// A loopback SNTP server whose clock is [ahead] of this device's.
Future<RawDatagramSocket> _startFakeServer(
  Duration ahead,
  _ReplyShape shape,
) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final request = socket.receive();
    if (request == null) return;
    socket.send(
      _reply(request.data, DateTime.now().add(ahead), shape),
      request.address,
      request.port,
    );
  });
  return socket;
}

Uint8List _reply(Uint8List request, DateTime serverTime, _ReplyShape shape) {
  const serverModeVersion4 = 0x24;
  final reply = Uint8List(48)
    ..[0] = serverModeVersion4 | (shape.leap << 6)
    ..[1] = shape.stratum;
  if (shape.echoOrigin) reply.setRange(24, 32, request, 40);
  _writeServerTimestamps(reply, serverTime);
  return reply;
}

/// Writes [time] as both the receive and the transmit timestamp.
void _writeServerTimestamps(Uint8List reply, DateTime time) {
  const ntpEpochOffsetSeconds = 2208988800;
  final micros = time.microsecondsSinceEpoch;
  final seconds = micros ~/ Duration.microsecondsPerSecond;
  final fraction =
      ((micros % Duration.microsecondsPerSecond) << 32) ~/
      Duration.microsecondsPerSecond;
  final data = ByteData.sublistView(reply);
  for (final at in [32, 40]) {
    data
      ..setUint32(at, seconds + ntpEpochOffsetSeconds)
      ..setUint32(at + 4, fraction);
  }
}
