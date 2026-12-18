import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/auto_dim/auto_dim_controller.dart';
import 'package:session_timer/features/auto_dim/screen_dimmer.dart';

/// Mounted above the `Navigator` (see `SessionTimerApp`) so it sees every
/// touch, including those on sheets and dialogs. It
/// - applies the dimmed state to the screen,
/// - counts any touch as activity, and
/// - while dimmed, covers the whole screen with a transparent layer: the
///   first touch only brightens the screen and reaches nothing underneath,
///   so a stray tap can't start the stopwatch or press a button unseen. For
///   screen readers the content underneath is hidden meanwhile and the layer
///   is a single "画面を明るくする" button, so a double-tap can't reach it
///   either.
///
/// The dimming is undone whenever the app goes to the background and when
/// this is removed (iOS changes the device's brightness, so it must be put
/// back); returning to the app counts as activity.
class AutoDimScheduler extends ConsumerStatefulWidget {
  const AutoDimScheduler({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AutoDimScheduler> createState() => _AutoDimSchedulerState();
}

class _AutoDimSchedulerState extends ConsumerState<AutoDimScheduler>
    with WidgetsBindingObserver {
  late final ScreenDimmer _dimmer;
  bool _inForeground =
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dimmer = ref.read(screenDimmerProvider);
    ref.listenManual(autoDimControllerProvider, (previous, next) {
      // Nothing to undo at startup while the feature is not dimming.
      if (!_inForeground || (previous == null && !next)) return;
      unawaited(_apply(dimmed: next));
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_apply(dimmed: false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        _inForeground = false;
        unawaited(_apply(dimmed: false));
      case AppLifecycleState.resumed:
        _inForeground = true;
        ref.read(autoDimControllerProvider.notifier).recordActivity();
        unawaited(_apply(dimmed: false));
      case AppLifecycleState.inactive ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimmed = ref.watch(autoDimControllerProvider);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _recordActivity(),
      // A held drag or scroll is activity too, or it would dim mid-gesture.
      onPointerMove: (_) => _recordActivity(),
      child: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(excluding: dimmed, child: widget.child),
          ),
          if (dimmed)
            Positioned.fill(
              child: Semantics(
                button: true,
                label: '画面を明るくする',
                onTap: _recordActivity,
                child: const AbsorbPointer(child: SizedBox.expand()),
              ),
            ),
        ],
      ),
    );
  }

  void _recordActivity() =>
      ref.read(autoDimControllerProvider.notifier).recordActivity();

  /// A platform failure is a best-effort feature failing, not something the
  /// rest of the UI depends on — same tolerance as `KeepScreenOnScheduler`.
  Future<void> _apply({required bool dimmed}) async {
    try {
      await _dimmer(dimmed: dimmed);
    } on Exception catch (e) {
      debugPrint('AutoDimScheduler: failed to set brightness: $e');
    }
  }
}
