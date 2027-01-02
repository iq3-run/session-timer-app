import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings_sheet.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_sheet.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/timer/timer_name_dialog.dart';

/// Opens the settings of [placement]'s panel, for the kinds that have any (see
/// [PanelKind.hasSettings]); does nothing for the rest.
Future<void> showPanelSettings(
  BuildContext context,
  PanelPlacement placement,
) async {
  switch (placement.kind) {
    case PanelKind.analogClock:
      await AnalogClockSettingsSheet.show(context);
    case PanelKind.lineUnread:
      await LineUnreadSettingsSheet.show(context);
    case PanelKind.timer:
      await TimerNameDialog.show(context, placement.number);
    case PanelKind.clock:
    case PanelKind.completion:
    case PanelKind.targets:
    case PanelKind.stopwatch:
    case PanelKind.flashPoints:
    case PanelKind.minutesLater:
      break;
  }
}
