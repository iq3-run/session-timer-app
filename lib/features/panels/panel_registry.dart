import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/analog_clock/analog_clock_panel.dart';
import 'package:session_timer/features/clock/current_time_display.dart';
import 'package:session_timer/features/completion/completion_countdown_section.dart';
import 'package:session_timer/features/flash/flash_points_chip_row.dart';
import 'package:session_timer/features/line_unread/line_unread_panel.dart';
import 'package:session_timer/features/minutes_later/minutes_later_panel.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/stopwatch/stopwatch_section.dart';
import 'package:session_timer/features/targets/time_targets_section.dart';
import 'package:session_timer/features/timer/timer_section.dart';

/// Width every panel is laid out at before it is scaled to its cell: the
/// content width of a phone in portrait. A panel keeps the proportions it
/// has always had and only its overall size follows the cell.
const panelDesignWidth = 350.0;

/// The narrowest width a panel is laid out at. Below it the panel is laid out
/// at this width and scaled down to fit instead.
const minPanelDesignWidth = 220.0;

/// The width to lay a panel out at when its cell is [cellWidth] wide: the
/// cell's own width when that is between [minPanelDesignWidth] and
/// [panelDesignWidth] (so a narrow cell gets a panel drawn at full size, not a
/// wide one scaled down), [panelDesignWidth] when the cell is wider (the
/// panel is scaled up).
double panelDesignWidthFor(double cellWidth) =>
    cellWidth.clamp(minPanelDesignWidth, panelDesignWidth);

typedef PanelBuilder = Widget Function(PanelPlacement placement);

/// The widget for each [PanelKind].
Widget buildPanel(PanelPlacement placement) => switch (placement.kind) {
  PanelKind.clock => const CurrentTimeDisplay(),
  PanelKind.completion => const CompletionCountdownSection(),
  PanelKind.targets => const TimeTargetsSection(),
  PanelKind.stopwatch => const StopwatchSection(),
  PanelKind.timer => TimerSection(number: placement.number),
  PanelKind.flashPoints => const FlashPointsChipRow(),
  PanelKind.minutesLater => MinutesLaterPanel(number: placement.number),
  PanelKind.analogClock => const AnalogClockPanel(),
  PanelKind.lineUnread => const LineUnreadPanel(),
};
