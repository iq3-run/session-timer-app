import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';
import 'package:ntp_dart/ntp_dart.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';

const ntpServerHostKey = 'ntp_server_host';
const defaultNtpServerHost = 'ntp.nict.jp';
const ntpSyncTimeout = Duration(seconds: 5);

enum NtpSyncStatus { unsynced, syncing, synced, failed }

class NtpSyncState {
  const NtpSyncState({
    required this.serverHost,
    this.status = NtpSyncStatus.unsynced,
    this.offsetMs = 0,
    this.lastSyncedAt,
  });

  final String serverHost;
  final NtpSyncStatus status;
  final int offsetMs;
  final DateTime? lastSyncedAt;

  NtpSyncState copyWith({String? serverHost, NtpSyncStatus? status}) {
    return NtpSyncState(
      serverHost: serverHost ?? this.serverHost,
      status: status ?? this.status,
      offsetMs: offsetMs,
      lastSyncedAt: lastSyncedAt,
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

/// The correction to apply on top of device time: 0 until the first
/// successful sync, and from then on the last successful one (it is kept
/// while a later sync is running or has failed). Read by `now_provider.dart`.
///
/// The kept offset is not aged: if the device clock itself is corrected
/// afterwards (system time sync, a manual change), a failed re-sync keeps
/// applying the old offset until a sync succeeds.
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
/// [syncNow] does. The real "sync automatically on app launch" behavior
/// lives in `main()`, not here, so that pumping the widget tree in tests
/// never opens a socket.
class NtpSyncController extends AsyncNotifier<NtpSyncState> {
  @override
  Future<NtpSyncState> build() async {
    final prefs = await ref.watch(sharedPreferencesProvider.future);
    if (state.hasValue) return state.value!;
    final host = prefs.getString(ntpServerHostKey) ?? defaultNtpServerHost;
    return NtpSyncState(serverHost: host);
  }

  /// Persists [host] regardless of outcome — a failed attempt still
  /// remembers what the user typed, rather than reverting the field.
  /// No mutation queue: the settings UI disables the sync control while
  /// `status == syncing` (or the provider is still loading its initial
  /// persisted host), so at most one call is ever in flight.
  ///
  /// An unexpected `SharedPreferences` failure (not the NTP fetch itself,
  /// which [_attemptSync] already handles) surfaces as `AsyncError` —
  /// matching `CompletionTimeController`/`FlashPointsController` — rather
  /// than leaving `state` stuck at `syncing` forever.
  Future<void> syncNow(String host) async {
    final targetHost = normalizeNtpHost(host);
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
      state = AsyncData(await _attemptSync(targetHost));
    } on Exception catch (e, st) {
      // Riverpod carries the previous value over to the error, so the last
      // successful offset stays readable (`AsyncValue.value`).
      state = AsyncError(e, st);
    }
  }

  // `on Object`: whatever the fetch throws, the state must not stay `syncing`.
  Future<NtpSyncState> _attemptSync(String host) async {
    try {
      final offsetMs = await ref.read(ntpOffsetFetcherProvider)(
        host,
        timeout: ntpSyncTimeout,
      );
      return NtpSyncState(
        serverHost: host,
        status: NtpSyncStatus.synced,
        offsetMs: offsetMs,
        // NTP-corrected, not raw device time — matches what `nowProvider`
        // would report at this same instant once this offset takes effect.
        lastSyncedAt: DateTime.now().add(Duration(milliseconds: offsetMs)),
      );
    } on Object {
      // Keep the last successful offset (and when it was measured): a
      // transient failure — a flaky network on a manual re-sync — must not
      // drop the app back to the raw device clock. The status still reports
      // the failure. `_current()` is the `syncing` state set just before,
      // which carries that offset.
      return _current().copyWith(
        serverHost: host,
        status: NtpSyncStatus.failed,
      );
    }
  }

  NtpSyncState _current() =>
      state.value ?? const NtpSyncState(serverHost: defaultNtpServerHost);
}
