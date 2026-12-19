import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';

/// Dims this app's screen (`dimmed: true`) or hands brightness back to the
/// device (`dimmed: false`). A function type so tests can supply a fake
/// instead of reaching the `screen_brightness` platform channel.
///
/// Android changes only this app's window and needs no permission. iOS has
/// no per-app brightness: the whole device's brightness changes, which is
/// why every path out of the app must call it with `dimmed: false`.
typedef ScreenDimmer = Future<void> Function({required bool dimmed});

Future<void> _setViaScreenBrightness({required bool dimmed}) => dimmed
    ? ScreenBrightness.instance.setApplicationScreenBrightness(dimmedBrightness)
    : ScreenBrightness.instance.resetApplicationScreenBrightness();

final screenDimmerProvider = Provider<ScreenDimmer>(
  (ref) => _setViaScreenBrightness,
);
