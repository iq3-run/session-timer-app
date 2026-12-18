import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/keep_screen_on/screen_wake_lock.dart';

/// Mounted once at the app root, alongside `NotificationScheduler` and
/// `HomeWidgetScheduler`. Applies the persisted keep-screen-on setting to
/// the device whenever it is known or changes, and releases it when the
/// app root goes away.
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

class _KeepScreenOnSchedulerState extends ConsumerState<KeepScreenOnScheduler> {
  // Read eagerly: dispose() must not be the first place `ref` is used.
  late final ScreenWakeLock _wakeLock;

  @override
  void initState() {
    super.initState();
    _wakeLock = ref.read(screenWakeLockProvider);
    // `listenManual` (unlike `ref.listen` in build) can fire immediately,
    // covering a setting that is already loaded when this mounts. Riverpod
    // closes the subscription together with this state.
    ref.listenManual(keepScreenOnControllerProvider, (previous, next) {
      final enabled = next.value;
      if (enabled == null) return;
      unawaited(_apply(enabled: enabled));
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    unawaited(_apply(enabled: false));
    super.dispose();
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
