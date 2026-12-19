import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/analog_clock/analog_clock_panel.dart';
import 'package:session_timer/features/clock/current_time_display.dart';
import 'package:session_timer/features/completion/completion_countdown_section.dart';
import 'package:session_timer/features/flash/flash_points_chip_row.dart';
import 'package:session_timer/features/line_unread/line_unread_panel.dart';
import 'package:session_timer/features/minutes_later/minutes_later_panel.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/stopwatch/stopwatch_section.dart';
import 'package:session_timer/features/targets/time_targets_section.dart';
import 'package:session_timer/features/timer/timer_section.dart';

/// Width every panel is laid out at before it is scaled to its cell: the
/// content width of a phone in portrait. A panel keeps the proportions it
/// has always had and only its overall size follows the cell.
const panelDesignWidth = 350.0;

typedef PanelBuilder = Widget Function(PanelKind kind);

/// The widget for each [PanelKind].
Widget buildPanel(PanelKind kind) => switch (kind) {
  PanelKind.clock => const CurrentTimeDisplay(),
  PanelKind.completion => const CompletionCountdownSection(),
  PanelKind.targets => const TimeTargetsSection(),
  PanelKind.stopwatch => const StopwatchSection(),
  PanelKind.timer => const TimerSection(),
  PanelKind.flashPoints => const FlashPointsChipRow(),
  PanelKind.minutesLater => const MinutesLaterPanel(),
  PanelKind.analogClock => const AnalogClockPanel(),
  PanelKind.lineUnread => const LineUnreadPanel(),
};
