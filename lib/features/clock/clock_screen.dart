import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/clock_drift/clock_drift_notice.dart';
import 'package:session_timer/features/flash/flash_overlay.dart';
import 'package:session_timer/features/panels/orientation_toggle_button.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_edit_toolbar.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/schedule/session_schedule_entry_button.dart';
import 'package:session_timer/features/session_plan/session_plan_entry_button.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';

/// Enough for the longest notice at the normal text size.
const _minNoticeWidth = 320.0;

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
                child: LayoutBuilder(
                  builder: (context, constraints) => _content(
                    editing: editing,
                    noticeFitsBeside:
                        constraints.maxWidth - _ScreenButtons.width >=
                        _minNoticeWidth,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The notice goes beside the buttons where there is room, i.e. in
  /// landscape, which has no height to spare for a line of its own.
  Widget _content({required bool editing, required bool noticeFitsBeside}) =>
      Column(
        children: [
          if (editing)
            const SizedBox(
              height: kMinInteractiveDimension,
              child: PanelEditToolbar(),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: noticeFitsBeside
                      ? const ClockDriftNotice()
                      : const SizedBox.shrink(),
                ),
                const _ScreenButtons(),
              ],
            ),
            if (!noticeFitsBeside) const ClockDriftNotice(),
          ],
          const Expanded(child: PanelGrid()),
        ],
      );
}

class _ScreenButtons extends StatelessWidget {
  const _ScreenButtons();

  static const List<Widget> _buttons = [
    OrientationToggleButton(),
    PanelEditButton(),
    SessionPlanEntryButton(),
    SessionScheduleEntryButton(),
    SettingsGearButton(),
  ];

  static final double width = _buttons.length * kMinInteractiveDimension;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final button in _buttons)
        SizedBox(width: kMinInteractiveDimension, child: button),
    ],
  );
}
