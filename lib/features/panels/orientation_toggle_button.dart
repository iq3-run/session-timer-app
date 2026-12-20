import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/panels/panel_layout.dart';

/// Turns the app to the other orientation, whatever the system's auto-rotate
/// is set to: portrait becomes landscape and the other way round. The panels
/// then follow the orientation as usual (each has its own layout), so this
/// also lets the other orientation's layout be edited without turning the
/// device.
///
/// The app stays in the chosen orientation until it is toggled again or
/// restarted.
///
/// Meant for phones. From Android 16 (the app's target SDK), the system
/// ignores a request to fix the orientation on a screen at least 600dp wide
/// (tablets, the inner screen of a foldable, desktop windows), so the button
/// may do nothing there; the app still follows the device's own rotation.
class OrientationToggleButton extends StatelessWidget {
  const OrientationToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final current = panelOrientationOf(context);
    final target = switch (current) {
      PanelOrientation.portrait => PanelOrientation.landscape,
      PanelOrientation.landscape => PanelOrientation.portrait,
    };
    return IconButton(
      key: const Key('orientationToggleButton'),
      tooltip: switch (target) {
        PanelOrientation.landscape => '横画面にする',
        PanelOrientation.portrait => '縦画面にする',
      },
      icon: const Icon(
        Icons.screen_rotation_outlined,
        color: SessionTimerColors.muted,
      ),
      onPressed: () => SystemChrome.setPreferredOrientations(
        switch (target) {
          PanelOrientation.landscape => const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
          PanelOrientation.portrait => const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ],
        },
      ),
    );
  }
}
