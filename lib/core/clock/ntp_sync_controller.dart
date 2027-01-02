import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ntp_dart/ntp_dart.dart';
import 'package:session_timer/core/async/serial_queue.dart';
import 'package:session_timer/core/clock/clock_reference.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';

const ntpServerHostKey = 'ntp_server_host';
const defaultNtpServerHost = 'ntp.nict.jp';

/// For each step of a sync: looking up the server, then its answer.
const ntpSyncTimeout = Duration(seconds: 5);

/// For a whole sync, which may try more than one address.
const ntpSyncTotalTimeout = Duration(seconds: 10);

/// How old the last sync may get before [NtpSyncController.syncIfDue] syncs
/// again: a device clock left to itself drifts by seconds a day.
const ntpResyncInterval = Duration(hours: 1);

/// How long it leaves a server alone after a failure.
const ntpRetryInterval = Duration(minutes: 5);

/// The device clock moved against the time since boot by more than this while
/// waiting for the server: it was set meanwhile, and the answer means nothing.
const _clockStepToleranceMs = 100;

/// [ntpOffsetMsProvider] follows the device clock in steps of at least this:
/// every step registers alarms again and redraws widgets.
const _offsetStepMs = 1000;

/// `restored` is a sync of an earlier run of the app, still in use.
enum NtpSyncStatus { unsynced, restored, syncing, synced, failed }

class NtpSyncState {
  const NtpSyncState({
    required this.serverHost,
    this.status = NtpSyncStatus.unsynced,
    this.reference,
  });

  final String serverHost;
  final NtpSyncStatus status;

  /// The last successful sync, if any.
  final ClockReference? reference;

  /// What to add to the device clock, as of the last sync or the last change
  /// of the device clock that was noticed.
  int get offsetMs => reference?.offsetMs ?? 0;

  /// In the server's time.
  DateTime? get lastSyncedAt => switch (reference) {
    final reference? => DateTime.fromMillisecondsSinceEpoch(reference.serverMs),
    null => null,
  };

  NtpSyncState copyWith({
    String? serverHost,
    NtpSyncStatus? status,
    ClockReference? reference,
  }) {
    return NtpSyncState(
      serverHost: serverHost ?? this.serverHost,
      status: status ?? this.status,
      reference: reference ?? this.reference,
    );
  }
}

/// Fetches the server-minus-device offset in ms for [host]; tests override
/// this provider with a fake so they never open a real socket.
typedef NtpOffsetFetcher = Future<int> Function(
  String host, {
  required Duration timeout,
});

const _ntpPort = 123;

/// [port] exists so a test can point this at a local fake server.
@visibleForTesting
Future<int> fetchNtpOffsetMs(
  String host, {
  required Duration timeout,
  int port = _ntpPort,
}) async {
  final client = NtpClient(
    server: host,
    port: port,
    timeout: timeout.inSeconds,
  );
  final response = await client.query();
  return response.offset.inMilliseconds;
}

/// Blank/whitespace-only input falls back to [defaultNtpServerHost]. Also
/// used by the settings UI so the server field reflects the same
/// normalization `syncNow` applies, instead of showing what the user
/// typed while a different host was actually synced.
String normalizeNtpHost(String host) {
  final trimmed = host.trim();
  return trimmed.isEmpty ? defaultNtpServerHost : trimmed;
}

final ntpOffsetFetcherProvider = Provider<NtpOffsetFetcher>(
  (ref) => fetchNtpOffsetMs,
);

final ntpSyncControllerProvider =
    AsyncNotifierProvider<NtpSyncController, NtpSyncState>(
      NtpSyncController.new,
    );

/// The last successful sync, of this run or an earlier one.
final ntpReferenceProvider = Provider<ClockReference?>(
  (ref) => ref.watch(ntpSyncControllerProvider).value?.reference,
);

/// The correction to apply on top of device time: 0 until the first
/// successful sync ever, and from then on the last successful one (it is kept
/// while a later sync is running or has failed, and across restarts).
///
/// For what is handed to the device and runs on its clock (alarms, widgets).
/// To tell the time, use `correctedNowProvider`, which is exact: this one
/// follows a change of the device clock within about a second while the app is
/// in front (see [NtpSyncController.followDeviceClock]).
///
/// A change also moves the device alarms (`NotificationScheduler` registers
/// them shifted by it), so each change re-registers every pending
/// notification.
final ntpOffsetMsProvider = Provider<int>(
  (ref) => ref.watch(ntpSyncControllerProvider).value?.offsetMs ?? 0,
);

/// Resolves the persisted (or default) NTP server and, on success, makes
/// [ntpOffsetMsProvider] reflect the server-vs-device offset app-wide via
/// `now_provider.dart`. The device's system clock is never touched — the
/// offset only affects the app's own `DateTime` reads.
///
/// [build] deliberately never queries the network itself — only
/// [syncNow] and [syncIfDue] do. What calls those without being asked is
/// `NtpAutoSync`, started from `main()`, so that pumping the widget tree in
/// tests never opens a socket.
class NtpSyncController extends AsyncNotifier<NtpSyncState> {
  /// One query at a time, each with its result applied before the next.
  final SerialQueue _queries = SerialQueue();

  /// Calls of [syncNow] that are not finished.
  int _asked = 0;

  bool _isDueRunning = false;

  /// A [syncIfDue] with `retryNow` came while a query was running: if that one
  /// fails, it was perhaps sent before the network was turned on.
  bool _retryWanted = false;

  /// Time since boot at the last failure, if nothing has succeeded since.
  int? _failedAtMs;

  @override
  Future<NtpSyncState> build() async {
    final prefs = await ref.watch(sharedPreferencesProvider.future);
    if (state.hasValue) return state.value!;
    final host = prefs.getString(ntpServerHostKey) ?? defaultNtpServerHost;
    final saved = await _loadReference();
    if (saved == null) return NtpSyncState(serverHost: host);
    final moved = _followed(saved);
    if (moved != null) unawaited(_saveReference(moved));
    return NtpSyncState(
      serverHost: host,
      status: NtpSyncStatus.restored,
      reference: moved ?? saved,
    );
  }

  /// Null when there is none or it cannot be read: the app then runs on the
  /// device clock until the next sync, as if it had never synced.
  Future<ClockReference?> _loadReference() async {
    try {
      final store = ref.read(clockReferenceStoreProvider);
      final text = await store.read();
      if (text == null) return null;
      return ClockReference.tryDecode(text, bootCount: await store.bootCount());
    } on Object catch (error) {
      debugPrint('NtpSyncController: cannot read the last sync: $error');
      return null;
    }
  }

  /// [reference] moved to where the device clock is now; null while that is
  /// less than a step away.
  ClockReference? _followed(ClockReference reference) {
    final clock = ref.read(deviceClockProvider);
    final offsetMs = reference.offsetAt(
      deviceMs: clock.now().millisecondsSinceEpoch,
      elapsedMs: clock.elapsedMs(),
    );
    if ((offsetMs - reference.offsetMs).abs() < _offsetStepMs) return null;
    return reference.withOffset(offsetMs);
  }

  /// Brings the offset up to date after the device clock was changed, also
  /// for the next boot: a clock that was put right needs no correction then.
  void followDeviceClock() {
    final current = state.value;
    final reference = current?.reference;
    if (current == null || reference == null || state.hasError) return;
    final moved = _followed(reference);
    if (moved == null) return;
    state = AsyncData(current.copyWith(reference: moved));
    unawaited(_saveReference(moved));
  }

  /// Persists [host] regardless of outcome — a failed attempt still
  /// remembers what the user typed, rather than reverting the field.
  /// An unexpected `SharedPreferences` failure (not the NTP fetch itself,
  /// which [_attemptSync] already handles) surfaces as `AsyncError` —
  /// matching `CompletionTimeController`/`FlashPointsController` — rather
  /// than leaving `state` stuck at `syncing` forever.
  Future<void> syncNow(String host) async {
    final targetHost = normalizeNtpHost(host);
    _asked++;
    await _loaded();
    try {
      final prefs = await ref.read(sharedPreferencesProvider.future);
      state = AsyncData(
        _current().copyWith(
          serverHost: targetHost,
          status: NtpSyncStatus.syncing,
        ),
      );
      if (!await prefs.setString(ntpServerHostKey, targetHost)) {
        throw Exception('Failed to persist $ntpServerHostKey');
      }
      await _queries.run(() async {
        state = AsyncData(await _attemptSync(targetHost));
      });
    } on Exception catch (e, st) {
      // Riverpod carries the previous value over to the error, so the last
      // successful offset stays readable (`AsyncValue.value`).
      state = AsyncError(e, st);
    } finally {
      _asked--;
    }
    _retryIfWanted();
  }

  /// Syncs with the saved server if the last sync is [ntpResyncInterval] old,
  /// there has been none since boot, or the last attempt failed. After a
  /// failure it waits for [ntpRetryInterval], unless [retryNow].
  ///
  /// Nobody asked for this one, so it does not report `syncing`: that locks the
  /// server field, which may be in the middle of being edited.
  Future<void> syncIfDue({bool retryNow = false}) async {
    await _loaded();
    if (!ref.mounted) return;
    if (_asked > 0 || _isDueRunning) {
      _retryWanted |= retryNow;
      return;
    }
    if (!_isDue(retryNow: retryNow)) return;
    _isDueRunning = true;
    try {
      await _queries.run(() async {
        final result = await _attemptSync(_current().serverHost);
        if (!ref.mounted) return;
        // One that was asked for meanwhile has its own server and status.
        state = AsyncData(
          _asked > 0
              ? _current().copyWith(reference: result.reference)
              : result,
        );
      });
    } finally {
      _isDueRunning = false;
    }
    _retryIfWanted();
  }

  void _retryIfWanted() {
    if (_asked > 0 || _isDueRunning || !_retryWanted) return;
    _retryWanted = false;
    if (_failedAtMs != null) unawaited(syncIfDue(retryNow: true));
  }

  bool _isDue({required bool retryNow}) {
    final elapsedMs = ref.read(deviceClockProvider).elapsedMs();
    if (_failedAtMs case final failedAtMs?) {
      return retryNow ||
          elapsedMs - failedAtMs >= ntpRetryInterval.inMilliseconds;
    }
    final reference = _current().reference;
    if (reference == null || !reference.isSameBoot) return true;
    final age = elapsedMs - reference.elapsedMs;
    // Negative: the count started over, so it was another boot after all.
    return age < 0 || age >= ntpResyncInterval.inMilliseconds;
  }

  /// Waits for [build], so that a sync that fails still has the saved one to
  /// fall back on. A load that failed must not keep a sync from being tried.
  Future<void> _loaded() async {
    try {
      await future;
    } on Object catch (error) {
      debugPrint('NtpSyncController: syncing after a failed load: $error');
    }
  }

  // `on Object`: whatever the fetch throws, the state must not stay `syncing`.
  Future<NtpSyncState> _attemptSync(String host) async {
    try {
      final reference = await _measure(host);
      await _saveReference(reference);
      _failedAtMs = null;
      return NtpSyncState(
        serverHost: host,
        status: NtpSyncStatus.synced,
        reference: reference,
      );
    } on Object catch (error) {
      debugPrint('NtpSyncController: sync failed: $error');
      _failedAtMs = ref.read(deviceClockProvider).elapsedMs();
      // Keep the last successful offset (and when it was measured): a
      // transient failure — a flaky network on a manual re-sync — must not
      // drop the app back to the raw device clock. The status still reports
      // the failure.
      return _current().copyWith(
        serverHost: host,
        status: NtpSyncStatus.failed,
      );
    }
  }

  /// Throws when the answer cannot be right.
  Future<ClockReference> _measure(String host) async {
    final clock = ref.read(deviceClockProvider);
    final driftBefore = clock.now().millisecondsSinceEpoch - clock.elapsedMs();
    final offsetMs = await ref
        .read(ntpOffsetFetcherProvider)(host, timeout: ntpSyncTimeout)
        .timeout(ntpSyncTotalTimeout);
    final deviceMs = clock.now().millisecondsSinceEpoch;
    final elapsedMs = clock.elapsedMs();
    if ((deviceMs - elapsedMs - driftBefore).abs() > _clockStepToleranceMs) {
      throw StateError('the device clock was set during the sync');
    }
    final serverMs = deviceMs + offsetMs;
    if (serverMs < earliestPlausibleEpochMs) {
      throw StateError('the server reports an impossible time');
    }
    return ClockReference(
      serverMs: serverMs,
      elapsedMs: elapsedMs,
      deviceMs: deviceMs,
      bootCount: await _bootCount(),
      host: host,
    );
  }

  Future<int?> _bootCount() async {
    try {
      return await ref.read(clockReferenceStoreProvider).bootCount();
    } on Object catch (error) {
      debugPrint('NtpSyncController: no boot count: $error');
      return null;
    }
  }

  /// A failure only costs the next start its correction; this run has it.
  Future<void> _saveReference(ClockReference reference) async {
    try {
      await ref.read(clockReferenceStoreProvider).write(reference.encode());
    } on Object catch (error) {
      debugPrint('NtpSyncController: cannot save the sync: $error');
    }
  }

  NtpSyncState _current() =>
      state.value ?? const NtpSyncState(serverHost: defaultNtpServerHost);
}
