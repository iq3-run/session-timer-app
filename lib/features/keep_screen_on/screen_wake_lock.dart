import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the device screen from turning off while this app is in the
/// foreground (`enabled: true`), or hands control back to the device
/// (`enabled: false`). A function type so tests can supply a fake instead of
/// reaching the `wakelock_plus` platform channel.
///
/// The platform side only affects this app's own window (Android's
/// `FLAG_KEEP_SCREEN_ON`, iOS's `idleTimerDisabled`): the device's system
/// screen-timeout setting is never rewritten, no permission is needed, and
/// the device's own behavior returns as soon as the app is left or closed.
typedef ScreenWakeLock = Future<void> Function({required bool enabled});

Future<void> _setViaWakelockPlus({required bool enabled}) =>
    WakelockPlus.toggle(enable: enabled);

final screenWakeLockProvider = Provider<ScreenWakeLock>(
  (ref) => _setViaWakelockPlus,
);
