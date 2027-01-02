import 'dart:convert';

import 'package:meta/meta.dart';

/// 2026-01-01 UTC, before this app existed: a server that reports an earlier
/// time is wrong. The timing store uses the same date.
const earliestPlausibleEpochMs = 1767225600000;

/// What one successful time sync found, and how to tell the time from it.
///
/// During the same boot the time is the server's plus what the device has
/// counted since, whatever happens to the device clock. After a reboot that
/// count is lost, and [offsetMs] is applied to the device clock until the next
/// sync.
@immutable
class ClockReference {
  const ClockReference({
    required this.serverMs,
    required this.elapsedMs,
    required this.deviceMs,
    required this.bootCount,
    required this.host,
    this.isSameBoot = true,
  });

  /// Null for anything [encode] did not write.
  static ClockReference? tryDecode(String text, {required int? bootCount}) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json
        case {
          'server': final int server,
          'elapsed': final int elapsed,
          'device': final int device,
          'host': final String host,
        }
        when server >= earliestPlausibleEpochMs) {
      final savedBoot = json['bootCount'];
      return ClockReference(
        serverMs: server,
        elapsedMs: elapsed,
        deviceMs: device,
        bootCount: savedBoot is int ? savedBoot : null,
        host: host,
        isSameBoot: bootCount != null && savedBoot == bootCount,
      );
    }
    return null;
  }

  /// The server's time at the sync.
  final int serverMs;

  /// Time since boot, and the device clock, at the same moment (see
  /// [withOffset]).
  final int elapsedMs;
  final int deviceMs;

  /// Null where the device does not count its boots.
  final int? bootCount;
  final String host;

  /// Whether [elapsedMs] can still be compared with the count now.
  final bool isSameBoot;

  int get offsetMs => serverMs - deviceMs;

  /// The same sync, as if the device clock had then been where it was set to
  /// since. What a later boot applies is then the offset of today's clock.
  ClockReference withOffset(int offsetMs) => ClockReference(
    serverMs: serverMs,
    elapsedMs: elapsedMs,
    deviceMs: serverMs - offsetMs,
    bootCount: bootCount,
    host: host,
    isSameBoot: isSameBoot,
  );

  /// What to add to the device clock reading [deviceMs] to get the right time.
  int offsetAt({required int deviceMs, required int elapsedMs}) {
    if (!isSameBoot || elapsedMs < this.elapsedMs) return offsetMs;
    return serverMs + elapsedMs - this.elapsedMs - deviceMs;
  }

  String encode() => jsonEncode({
    'server': serverMs,
    'elapsed': elapsedMs,
    'device': deviceMs,
    'bootCount': ?bootCount,
    'host': host,
  });
}
