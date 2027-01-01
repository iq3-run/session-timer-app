import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/home_widget/home_widget_gateway.dart';
import 'package:session_timer/features/home_widget/home_widget_sync_service.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// Called by `home_widget`'s background Dart isolate when the stopwatch
/// widget's toggle/reset button is tapped (see `StopwatchWidgetProvider.kt`
/// and the `HomeWidget.registerInteractivityCallback` call in `main.dart`).
/// That isolate is a separate `FlutterEngine` from the app's own — it has no
/// access to the foreground `ProviderContainer`, so this builds and disposes
/// a throwaway one for the single call.
///
/// Must stay a top-level function annotated with `vm:entry-point`: the
/// plugin resolves it via `PluginUtilities.getCallbackHandle`, which needs a
/// stable handle that survives AOT tree-shaking in release builds.
@pragma('vm:entry-point')
Future<void> stopwatchWidgetBackgroundCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  try {
    await _applyAction(container, uri);
    await _pushUpdatedStateToWidget(container);
  } finally {
    container.dispose();
  }
}

Future<void> _applyAction(ProviderContainer container, Uri? uri) async {
  final notifier = container.read(timingControllerProvider.notifier);
  // Whatever the URI says, pick up what is pending and load the state.
  await notifier.refresh();
  // For "homewidget://stopwatch/toggle", the action is the first *path*
  // segment ("toggle"), not `uri.host` (which is "stopwatch" — the
  // authority component of this URI, not the action).
  final action = uri?.pathSegments.isNotEmpty ?? false
      ? uri!.pathSegments.first
      : null;
  switch (action) {
    case 'toggle':
      await notifier.toggleStopwatch();
    case 'reset':
      await notifier.resetStopwatch();
  }
}

/// Pushes the just-changed state straight to the widgets' own data store,
/// rather than waiting for the app to next come to the foreground. The timer
/// is pushed too, as resetting the stopwatch resets it.
///
/// The NTP offset is read back from the widget's own store (kept current while
/// the app runs): in a fresh isolate `ntpOffsetMsProvider` is still unsynced.
Future<void> _pushUpdatedStateToWidget(ProviderContainer container) async {
  final view = container.read(timingControllerProvider).value;
  if (view == null) return;
  final gateway = container.read(homeWidgetGatewayProvider);
  final rawOffsetMs = await gateway.getWidgetData(ntpOffsetMsKey);
  final ntpOffsetMs = int.tryParse(rawOffsetMs ?? '') ?? 0;
  final syncService = container.read(homeWidgetSyncServiceProvider);
  final now = DateTime.now();
  await syncService.syncStopwatch(view.stopwatchAt(now), ntpOffsetMs);
  await syncService.syncTimer(view.timerAt(now), ntpOffsetMs);
}
