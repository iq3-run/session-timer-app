import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:timing_store/timing_store.dart';

/// The store, and the clock its `T` is measured on (`T = elapsed + base`).
class TimingPlatform {
  const TimingPlatform({required this.store, required this.elapsedMs});

  final TimingStore store;
  final int Function() elapsedMs;
}

final timingPlatformProvider = Provider<TimingPlatform>((ref) {
  if (Platform.isAndroid) {
    return const TimingPlatform(
      store: MethodChannelTimingStore(),
      elapsedMs: boottimeMillis,
    );
  }
  int wallMs() => DateTime.now().millisecondsSinceEpoch;
  return TimingPlatform(
    store: PreferencesTimingStore(wallMs),
    elapsedMs: wallMs,
  );
});
