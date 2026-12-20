import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/flash/flash_overlay.dart';
import 'package:session_timer/features/panels/orientation_toggle_button.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_edit_toolbar.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/schedule/session_schedule_entry_button.dart';
import 'package:session_timer/features/session_plan/session_plan_entry_button.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';

/// The main screen: the buttons that open the other screens along the top,
/// and the panels (see `PanelGrid`) filling the rest.
class ClockScreen extends ConsumerWidget {
  const ClockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = ref.watch(panelEditModeProvider);
    // Back ends editing first instead of leaving the app with the layout
    // half-edited.
    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          ref.read(panelEditModeProvider.notifier).set(editing: false);
        }
      },
      child: Scaffold(
        backgroundColor: SessionTimerColors.background,
        body: SafeArea(
          child: Stack(
            children: [
              // Drawn first (behind the content below) so a flash only
              // washes the background — it must never obscure the text on
              // top of it.
              const FlashOverlay(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    if (editing)
                      const SizedBox(
                        height: kMinInteractiveDimension,
                        child: PanelEditToolbar(),
                      )
                    else
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          SizedBox(
                            width: kMinInteractiveDimension,
                            child: OrientationToggleButton(),
                          ),
                          SizedBox(
                            width: kMinInteractiveDimension,
                            child: PanelEditButton(),
                          ),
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
                    const Expanded(child: PanelGrid()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
