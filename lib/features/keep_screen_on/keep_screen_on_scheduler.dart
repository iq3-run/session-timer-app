import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/keep_screen_on/screen_wake_lock.dart';

/// Mounted once at the app root, alongside `NotificationScheduler` and
/// `HomeWidgetScheduler`. Applies the persisted keep-screen-on setting to
/// the device whenever it is known or changes, releases it when the app
/// goes to the background (`paused`) or the app root goes away, and applies
/// the current setting again when the app comes back (`resumed`) — the OS
/// may have dropped the lock meanwhile.
///
/// `inactive` (a system dialog, the notification shade, split-screen) is
/// deliberately not treated as leaving the app: the screen is still in use
/// there; `hidden` is only the step before `paused`.
///
/// Nothing is applied while the setting is still loading or after a failed
/// save/load (`value` is null then): the last applied state stays, instead
/// of guessing from the default.
class KeepScreenOnScheduler extends ConsumerStatefulWidget {
  const KeepScreenOnScheduler({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<KeepScreenOnScheduler> createState() =>
      _KeepScreenOnSchedulerState();
}

class _KeepScreenOnSchedulerState extends ConsumerState<KeepScreenOnScheduler>
    with WidgetsBindingObserver {
  // Read eagerly: dispose() must not be the first place `ref` is used.
  late final ScreenWakeLock _wakeLock;

  // False only between `paused` and the next `resumed`: while backgrounded
  // the lock must stay released even if the setting changes.
  // Starts from the real state: the root can mount while already paused.
  bool _inForeground =
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wakeLock = ref.read(screenWakeLockProvider);
    // `listenManual` (unlike `ref.listen` in build) can fire immediately,
    // covering a setting that is already loaded when this mounts. Riverpod
    // closes the subscription together with this state.
    ref.listenManual(keepScreenOnControllerProvider, (previous, next) {
      final enabled = next.value;
      if (enabled == null || !_inForeground) return;
      unawaited(_apply(enabled: enabled));
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_apply(enabled: false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        _inForeground = false;
        unawaited(_apply(enabled: false));
      case AppLifecycleState.resumed:
        _inForeground = true;
        final enabled = ref.read(keepScreenOnControllerProvider).value;
        if (enabled != null) unawaited(_apply(enabled: enabled));
      case AppLifecycleState.inactive ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;

  /// A platform failure is a best-effort feature failing, not something the
  /// rest of the UI depends on — same tolerance as `HomeWidgetScheduler`.
  Future<void> _apply({required bool enabled}) async {
    try {
      await _wakeLock(enabled: enabled);
    } on Exception catch (e) {
      debugPrint('KeepScreenOnScheduler: failed to set wake lock: $e');
    }
  }
}
