import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';

/// Mounted once at the app root. Connects to the LINE unread add-on while the
/// app is in the foreground and lets go when it is backgrounded (`paused`),
/// so the add-on only pushes updates while someone could see them.
///
/// `inactive` (a system dialog, the notification shade) is not treated as
/// leaving the app, same as `KeepScreenOnScheduler`.
class LineUnreadScheduler extends ConsumerStatefulWidget {
  const LineUnreadScheduler({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<LineUnreadScheduler> createState() =>
      _LineUnreadSchedulerState();
}

class _LineUnreadSchedulerState extends ConsumerState<LineUnreadScheduler>
    with WidgetsBindingObserver {
  // Read eagerly: dispose() must not be the first place `ref` is used.
  late final LineUnreadController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = ref.read(lineUnreadControllerProvider.notifier);
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) {
      _controller.activate();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.deactivate();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        _controller.deactivate();
      case AppLifecycleState.resumed:
        _controller.activate();
      case AppLifecycleState.inactive ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // The controller's own listeners (on the settings and on whether the
    // panel is placed) only run while something listens to the controller.
    // The panel widget is not always mounted (it may be on the other
    // orientation's layout, or just have been removed), so this root widget
    // holds the controller: otherwise the app could miss the panel being
    // removed and stay bound to the add-on.
    ref.listen(lineUnreadControllerProvider, (_, _) {});
    return widget.child;
  }
}
