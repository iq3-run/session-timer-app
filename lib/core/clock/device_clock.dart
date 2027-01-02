import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:session_timer/core/timing/timing_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timing_store/timing_store.dart';

const clockReferenceKey = 'ntp_clock_reference';

/// The two clocks of the device: the one the user can set, and the count since
/// boot, which nobody can.
typedef DeviceClock = ({DateTime Function() now, int Function() elapsedMs});

final deviceClockProvider = Provider<DeviceClock>(
  (ref) => (
    now: DateTime.now,
    elapsedMs: ref.watch(timingPlatformProvider).elapsedMs,
  ),
);

final clockReferenceStoreProvider = Provider<ClockReferenceStore>((ref) {
  if (Platform.isAndroid) return const MethodChannelClockReferenceStore();
  return PreferencesClockReferenceStore(
    () => ref.read(sharedPreferencesProvider.future),
  );
});

/// Stands in where there is no native store. Without a boot count, a reference
/// read back only says how far off the device clock was.
final class PreferencesClockReferenceStore implements ClockReferenceStore {
  PreferencesClockReferenceStore(this._preferences);

  final Future<SharedPreferences> Function() _preferences;

  @override
  Future<int?> bootCount() async => null;

  @override
  Future<String?> read() async {
    final stored = (await _preferences()).get(clockReferenceKey);
    return stored is String ? stored : null;
  }

  @override
  Future<void> write(String text) async {
    if (!await (await _preferences()).setString(clockReferenceKey, text)) {
      throw Exception('SharedPreferences failed to persist $clockReferenceKey');
    }
  }
}
