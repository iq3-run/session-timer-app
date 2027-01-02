import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';

/// Whether the corrected time rests on a sync made since the device started.
/// Before that it is a guess: the device clock, or an old correction of it,
/// and either may have been changed since. Once true it stays true.
final clockIsCertainProvider = Provider<bool>(
  (ref) => ref.watch(ntpReferenceProvider)?.isSameBoot ?? false,
);

/// The moment something was read from storage, to judge what had passed by
/// then. A later sync can correct [time], not the moment itself.
class LoadMoment {
  LoadMoment._(this._ref)
    : _elapsedMs = _ref.read(deviceClockProvider).elapsedMs(),
      wasCertain = _ref.read(clockIsCertainProvider);

  final Ref _ref;
  final int _elapsedMs;

  /// Whether the clock could be relied on at that moment. If not, nothing may
  /// be given up for having passed until [clockIsCertainProvider] is true.
  final bool wasCertain;

  /// The moment, by what is known about the clock now.
  DateTime get time {
    final since = _ref.read(deviceClockProvider).elapsedMs() - _elapsedMs;
    return _ref
        .read(correctedNowProvider)()
        .subtract(Duration(milliseconds: since));
  }
}

/// Takes the [LoadMoment] of now, once the last sync has been read back.
final loadMomentProvider = Provider<Future<LoadMoment> Function()>(
  (ref) => () async {
    try {
      await ref.read(ntpSyncControllerProvider.future);
    } on Object catch (error) {
      debugPrint('LoadMoment: judging without the last sync: $error');
    }
    return LoadMoment._(ref);
  },
);
