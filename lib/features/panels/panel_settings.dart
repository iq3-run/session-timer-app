import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings_sheet.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_sheet.dart';
import 'package:session_timer/features/panels/panel_kind.dart';

/// Opens the settings of [kind]'s panel, for the kinds that have any (see
/// [PanelKind.hasSettings]); does nothing for the rest.
Future<void> showPanelSettings(BuildContext context, PanelKind kind) async {
  switch (kind) {
    case PanelKind.analogClock:
      await AnalogClockSettingsSheet.show(context);
    case PanelKind.lineUnread:
      await LineUnreadSettingsSheet.show(context);
    case PanelKind.clock:
    case PanelKind.completion:
    case PanelKind.targets:
    case PanelKind.stopwatch:
    case PanelKind.timer:
    case PanelKind.flashPoints:
    case PanelKind.minutesLater:
      break;
  }
}
