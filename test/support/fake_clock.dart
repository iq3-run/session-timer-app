import 'package:session_timer/core/clock/device_clock.dart';
import 'package:timing_store/timing_store.dart';

/// 2027-01-02 12:00 JST.
const fakeClockStartMs = 1798858800000;

/// A device whose clock the test sets, and whose time since boot only moves
/// with [pass].
class FakeDevice {
  int deviceMs = fakeClockStartMs;
  int elapsedMs = 1000000;

  DeviceClock get clock => (
    now: () => DateTime.fromMillisecondsSinceEpoch(deviceMs),
    elapsedMs: () => elapsedMs,
  );

  void pass(Duration time) {
    deviceMs += time.inMilliseconds;
    elapsedMs += time.inMilliseconds;
  }

  void setClockBy(Duration change) => deviceMs += change.inMilliseconds;
}

class FakeClockReferenceStore implements ClockReferenceStore {
  String? text;
  int? boot = 1;
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<int?> bootCount() async => boot;

  /// Runs before each read, to hold it up.
  Future<void> Function()? beforeRead;

  @override
  Future<String?> read() async {
    await beforeRead?.call();
    return failReads ? throw Exception('unreadable') : text;
  }

  @override
  Future<void> write(String text) async {
    if (failWrites) throw Exception('disk full');
    this.text = text;
  }
}
