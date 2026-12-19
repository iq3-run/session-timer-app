import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/flash/flash_overlay.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/schedule/session_schedule_entry_button.dart';
import 'package:session_timer/features/session_plan/session_plan_entry_button.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';

/// The main screen: the buttons that open the other screens along the top,
/// and the panels (see `PanelGrid`) filling the rest.
class ClockScreen extends StatelessWidget {
  const ClockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: SessionTimerColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Drawn first (behind the content below) so a flash only
            // washes the background — it must never obscure the text on
            // top of it.
            FlashOverlay(),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: kMinInteractiveDimension,
                        child: SessionPlanEntryButton(),
                      ),
                      SizedBox(
                        width: kMinInteractiveDimension,
                        child: SessionScheduleEntryButton(),
                      ),
                      SizedBox(
                        width: kMinInteractiveDimension,
                        child: SettingsGearButton(),
                      ),
                    ],
                  ),
                  Expanded(child: PanelGrid()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
