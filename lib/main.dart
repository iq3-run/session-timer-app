import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/app.dart';
import 'package:session_timer/core/clock/ntp_auto_sync.dart';
import 'package:session_timer/core/licenses/android_licenses.dart';
import 'package:session_timer/core/persistence/legacy_timing_cleanup.dart';
import 'package:session_timer/features/home_widget/home_widget_background_callback.dart';
import 'package:session_timer/features/home_widget/home_widget_gateway.dart';

void main() {
  // runApp() normally calls WidgetsFlutterBinding.ensureInitialized() as its
  // first line — but the NTP auto-sync below can hit a platform
  // channel (SharedPreferences) before runApp() executes, so init explicitly.
  WidgetsFlutterBinding.ensureInitialized();
  registerAndroidLicenses();
  final container = ProviderContainer();
  NtpAutoSync(container).start();
  unawaited(_registerHomeWidgetBackgroundCallback());
  unawaited(
    removeLegacyTimingState(container.read(homeWidgetGatewayProvider)),
  );
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const SessionTimerApp(),
    ),
  );
}

/// Registers the Dart function `home_widget`'s background isolate runs after
/// a widget button tap. Must run at every app launch: the native side only
/// remembers the callback handle, which can change across app updates.
///
/// Best-effort: this app doesn't support these widgets on iOS, so a
/// platform-channel failure here is expected there and must not block startup.
Future<void> _registerHomeWidgetBackgroundCallback() async {
  try {
    await HomeWidget.registerInteractivityCallback(
      homeWidgetBackgroundCallback,
    );
  } on Exception {
    // Fall through silently — the widgets' buttons simply won't do
    // anything until the next successful registration.
  }
}
