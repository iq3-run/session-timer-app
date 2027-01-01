import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Linux `CLOCK_BOOTTIME`: monotonic and counting while the device sleeps, the
/// same clock as Android's `SystemClock.elapsedRealtime`.
const _clockBoottime = 7;

const _nanosPerMilli = 1000000;

final class _Timespec extends Struct {
  @Long()
  external int seconds;

  @Long()
  external int nanoseconds;
}

final int Function(int, Pointer<_Timespec>) _clockGettime =
    DynamicLibrary.process().lookupFunction<
      Int32 Function(Int32, Pointer<_Timespec>),
      int Function(int, Pointer<_Timespec>)
    >('clock_gettime');

/// `elapsedRealtime` in milliseconds, without a platform channel round trip.
/// Android only.
int boottimeMillis() {
  final spec = calloc<_Timespec>();
  try {
    if (_clockGettime(_clockBoottime, spec) != 0) {
      throw StateError('clock_gettime(CLOCK_BOOTTIME) failed');
    }
    return spec.ref.seconds * Duration.millisecondsPerSecond +
        spec.ref.nanoseconds ~/ _nanosPerMilli;
  } finally {
    calloc.free(spec);
  }
}
