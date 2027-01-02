import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/aligned_ticks.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';

/// The NTP-corrected time, once at the start and then on every whole second
/// of that corrected clock (see [alignedSecondTicks]), so the seconds shown
/// change on the second.
final nowProvider = StreamProvider<DateTime>((ref) {
  // Started over when the offset moves, to show the new time at once rather
  // than at the next tick.
  ref.watch(ntpOffsetMsProvider);
  return alignedSecondTicks(now: () => _correctedNow(ref));
});

/// The current NTP-corrected time, read on demand with
/// `ref.read(correctedNowProvider)()`.
///
/// For absolute times (a target's moment, whether a session has started or a
/// stored time has passed). Elapsed time — the stopwatch and the countdown
/// timer — stays on the device clock instead: it only compares the device
/// clock with itself, and correcting it would make it jump at every sync.
/// The offset is read at each call, so a later sync is picked up without
/// rebuilding anything that holds this function. Load-time cleanups that use
/// it (dropping stored targets that have passed) run before the first sync
/// lands, so they are best effort: anything they miss is still treated as
/// past by every later check.
final correctedNowProvider = Provider<DateTime Function()>(
  (ref) =>
      () => _correctedNow(ref),
);

/// What [correctedNowProvider] adds to the device clock at this moment.
///
/// For turning a corrected time back into the device's: [ntpOffsetMsProvider]
/// can be up to a second off, or a tick behind a change of the device clock.
final currentNtpOffsetMsProvider = Provider<int Function()>(
  (ref) =>
      () => _offsetAt(ref, ref.read(deviceClockProvider).now()),
);

DateTime _correctedNow(Ref ref) {
  final now = ref.read(deviceClockProvider).now();
  return now.add(Duration(milliseconds: _offsetAt(ref, now)));
}

/// Worked out from the last sync on every call, so that a change of the device
/// clock never shows, not even until [ntpOffsetMsProvider] has followed it.
int _offsetAt(Ref ref, DateTime deviceNow) =>
    ref
        .read(ntpReferenceProvider)
        ?.offsetAt(
          deviceMs: deviceNow.millisecondsSinceEpoch,
          elapsedMs: ref.read(deviceClockProvider).elapsedMs(),
        ) ??
    ref.read(ntpOffsetMsProvider);

/// The latest tick from [nowProvider], falling back to [DateTime.now] before
/// the stream's first event has arrived.
DateTime watchNow(WidgetRef ref) =>
    ref.watch(nowProvider).value ?? DateTime.now();
