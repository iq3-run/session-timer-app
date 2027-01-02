import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';

/// How often a sync can come due while the app is in front.
const _checkInterval = Duration(minutes: 1);

/// Syncs the time at launch, when the app is returned to and, while it stays
/// in front, every [ntpResyncInterval].
///
/// Started from `main()` only, not from a provider or a widget: those run in
/// widget tests too, which would then open a real socket.
class NtpAutoSync with WidgetsBindingObserver {
  NtpAutoSync(this._container);

  final ProviderContainer _container;
  Timer? _timer;

  /// The app was really left since the last check, rather than merely covered
  /// by the notification shade or a system dialog.
  bool _wasLeft = false;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_checkInterval, (_) {
      if (_isVisible) unawaited(_syncIfDue());
    });
    unawaited(_syncAtLaunch());
  }

  /// Also without the focus, e.g. beside another app on a split screen.
  bool get _isVisible => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  @visibleForTesting
  void stop() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _wasLeft = true;
    if (state != AppLifecycleState.resumed || !_wasLeft) return;
    _wasLeft = false;
    // Perhaps to turn the network on: no reason to wait after a failure.
    unawaited(_syncIfDue(retryNow: true));
  }

  /// A sync that fails is a state of the controller. Anything else that goes
  /// wrong must not become an unhandled error either: the app keeps the time it
  /// had.
  Future<void> _syncAtLaunch() async {
    try {
      final initial = await _container.read(ntpSyncControllerProvider.future);
      await _container
          .read(ntpSyncControllerProvider.notifier)
          .syncNow(initial.serverHost);
    } on Exception catch (error) {
      debugPrint('NtpAutoSync: no sync at launch: $error');
    }
  }

  Future<void> _syncIfDue({bool retryNow = false}) => _container
      .read(ntpSyncControllerProvider.notifier)
      .syncIfDue(retryNow: retryNow);
}
