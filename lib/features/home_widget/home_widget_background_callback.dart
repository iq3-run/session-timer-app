import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/home_widget/home_widget_sync_service.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// What `home_widget`'s background Dart isolate runs after a widget button
/// tap (registered in `main.dart`). The tap is already recorded in the timing
/// store by `TimingWidgetReceiver.kt`, so [uri] is only a wake-up: whatever
/// is pending gets applied, then the widgets redraw from the store.
///
/// That isolate is a separate `FlutterEngine` from the app's own, with no
/// access to the foreground `ProviderContainer`, so this builds and disposes
/// a throwaway one. Must stay a top-level function annotated with
/// `vm:entry-point`, so that its handle survives AOT tree-shaking.
@pragma('vm:entry-point')
Future<void> homeWidgetBackgroundCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  try {
    await container.read(timingControllerProvider.notifier).refresh();
    await container.read(homeWidgetSyncServiceProvider).redrawTimingWidgets();
  } on Exception catch (e) {
    debugPrint('homeWidgetBackgroundCallback: $uri failed: $e');
  } finally {
    container.dispose();
  }
}
