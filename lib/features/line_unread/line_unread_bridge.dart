import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';

/// The link to the LINE unread add-on, a separate Android app. A type so
/// tests can supply a fake instead of reaching the platform channel.
///
/// [connect] binds to the add-on and registers what to watch; the platform
/// side re-registers by itself if the add-on's service is restarted. While
/// connected, [snapshots] carries every change.
abstract interface class LineUnreadBridge {
  /// False where the add-on cannot run at all (anything but Android).
  bool get isSupported;

  Stream<LineUnreadSnapshot> get snapshots;

  /// Whether the add-on is installed. Needs no connection.
  Future<bool> isAddonInstalled();

  /// Binds to the add-on (if not already) and registers [chatIds] (at most
  /// three). With [includeBody], each row carries up to [messageLimit] of the
  /// newest messages. Calling it again replaces the registration.
  Future<void> connect({
    required List<String> chatIds,
    required bool includeBody,
    int messageLimit = 1,
  });

  /// Unregisters and unbinds. Safe to call when not connected.
  Future<void> disconnect();

  /// The conversations the add-on has seen. Throws if it cannot be reached
  /// (not installed, access refused, no answer in time).
  Future<List<LineCandidate>> listCandidates();
}

const lineUnreadMethodChannelName = 'session_timer/line_unread';
const lineUnreadEventChannelName = 'session_timer/line_unread/snapshots';

/// Talks to `LineUnreadBridge.kt` in the Android app.
class MethodChannelLineUnreadBridge implements LineUnreadBridge {
  MethodChannelLineUnreadBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _method =
           methodChannel ?? const MethodChannel(lineUnreadMethodChannelName),
       _events = eventChannel ?? const EventChannel(lineUnreadEventChannelName);

  final MethodChannel _method;
  final EventChannel _events;

  @override
  bool get isSupported => true;

  @override
  Stream<LineUnreadSnapshot> get snapshots =>
      _events.receiveBroadcastStream().map(
        (event) => event is Map
            ? LineUnreadSnapshot.fromMap(event)
            : const LineUnreadSnapshot(LineUnreadStatus.notConnected),
      );

  @override
  Future<bool> isAddonInstalled() async =>
      await _method.invokeMethod<bool>('isAddonInstalled') ?? false;

  @override
  Future<void> connect({
    required List<String> chatIds,
    required bool includeBody,
    int messageLimit = 1,
  }) => _method.invokeMethod<void>('connect', <String, Object>{
    'chatIds': chatIds,
    'includeBody': includeBody,
    'messageLimit': messageLimit,
  });

  @override
  Future<void> disconnect() => _method.invokeMethod<void>('disconnect');

  @override
  Future<List<LineCandidate>> listCandidates() async {
    final raw = await _method.invokeMethod<List<Object?>>('listCandidates');
    return [
      for (final item in raw ?? const <Object?>[])
        if (item is Map) ?LineCandidate.fromMap(item),
    ];
  }
}

/// Everywhere the add-on cannot run: always reports it as unsupported.
class UnsupportedLineUnreadBridge implements LineUnreadBridge {
  const UnsupportedLineUnreadBridge();

  @override
  bool get isSupported => false;

  @override
  Stream<LineUnreadSnapshot> get snapshots => const Stream.empty();

  @override
  Future<bool> isAddonInstalled() async => false;

  @override
  Future<void> connect({
    required List<String> chatIds,
    required bool includeBody,
    int messageLimit = 1,
  }) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<List<LineCandidate>> listCandidates() async => const [];
}

final lineUnreadBridgeProvider = Provider<LineUnreadBridge>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? MethodChannelLineUnreadBridge()
      : const UnsupportedLineUnreadBridge(),
);
