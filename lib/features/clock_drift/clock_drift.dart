import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';

/// Less than this is not worth a word: part of it may be the network's.
const clockDriftThreshold = Duration(seconds: 2);

/// For how long a sync says how far off the device clock is. Without another
/// one the device may have been put right, or have drifted on.
const clockDriftMaxAge = Duration(hours: 24);

/// How far the device clock is ahead of the right time (negative: behind), if
/// that is known and worth telling.
final clockDriftProvider = Provider<Duration?>((ref) {
  // In this state the clock being put right is not followed, so the drift
  // could be one that is long gone.
  if (ref.watch(ntpSyncControllerProvider.select((s) => s.hasError))) {
    return null;
  }
  final reference = ref.watch(ntpReferenceProvider);
  if (reference == null || !reference.isSameBoot) return null;
  // The saved offset rather than the exact one of this moment: it only moves
  // with a sync or when the clock is set, so nothing flickers at the threshold.
  final drift = Duration(milliseconds: -reference.offsetMs);
  if (drift.abs() < clockDriftThreshold) return null;
  // For the age.
  ref.watch(nowProvider);
  final ageMs = ref.read(deviceClockProvider).elapsedMs() - reference.elapsedMs;
  if (ageMs < 0 || ageMs > clockDriftMaxAge.inMilliseconds) return null;
  return drift;
});

/// Whether the notice was closed. Not stored: it may show again the next time
/// the app is started.
final clockDriftDismissedProvider = NotifierProvider<ClockDriftDismissed, bool>(
  ClockDriftDismissed.new,
);

class ClockDriftDismissed extends Notifier<bool> {
  @override
  bool build() => false;

  void dismiss() => state = true;
}

String clockDriftMessage(Duration drift) =>
    '端末の時計が約${_rough(drift.abs())}'
    '${drift.isNegative ? '遅れて' : '進んで'}います';

/// To the second below ten minutes, to the minute below a day.
String _rough(Duration length) {
  final seconds = (length.inMilliseconds / 1000).round();
  if (seconds < 60) return '$seconds秒';
  if (seconds < 600) return _parts(seconds ~/ 60, '分', seconds % 60, '秒');
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '$minutes分';
  if (minutes < 1440) return _parts(minutes ~/ 60, '時間', minutes % 60, '分');
  final hours = (minutes / 60).round();
  return _parts(hours ~/ 24, '日', hours % 24, '時間');
}

String _parts(int large, String largeUnit, int small, String smallUnit) =>
    small == 0 ? '$large$largeUnit' : '$large$largeUnit$small$smallUnit';
