import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';

/// Portrait: one column of panels in the order the screen has always had
/// (with "○分後の時刻" after the timer), each about as tall as its content.
const defaultPortraitLayout = PanelLayout(
  columns: 4,
  rows: 26,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.clock,
      col: 0,
      row: 0,
      colSpan: 4,
      rowSpan: 3,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.completion,
      col: 0,
      row: 3,
      colSpan: 4,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 3,
      kind: PanelKind.targets,
      col: 0,
      row: 7,
      colSpan: 4,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 0,
      row: 9,
      colSpan: 4,
      rowSpan: 5,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 0,
      row: 14,
      colSpan: 4,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 7,
      kind: PanelKind.minutesLater,
      col: 0,
      row: 20,
      colSpan: 4,
      rowSpan: 5,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 0,
      row: 25,
      colSpan: 4,
      rowSpan: 1,
    ),
  ],
);

/// Landscape: three columns, so everything fits without scrolling.
const defaultLandscapeLayout = PanelLayout(
  columns: 6,
  rows: 12,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.clock,
      col: 0,
      row: 0,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.completion,
      col: 0,
      row: 6,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 2,
      row: 0,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 2,
      row: 6,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 3,
      kind: PanelKind.targets,
      col: 4,
      row: 0,
      colSpan: 2,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 7,
      kind: PanelKind.minutesLater,
      col: 4,
      row: 4,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 4,
      row: 10,
      colSpan: 2,
      rowSpan: 2,
    ),
  ],
);

/// Portrait with the analog dial in place of the digital clock. Used instead
/// of [defaultPortraitLayout] while the analog clock is turned on (see
/// `resolvePanelLayout`). The dial is square, so it gets a tall cell, and
/// everything else is a little smaller to make room.
const defaultPortraitAnalogLayout = PanelLayout(
  columns: 4,
  rows: 32,
  placements: [
    PanelPlacement(
      id: 8,
      kind: PanelKind.analogClock,
      col: 0,
      row: 0,
      colSpan: 4,
      rowSpan: 8,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.completion,
      col: 0,
      row: 8,
      colSpan: 4,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 3,
      kind: PanelKind.targets,
      col: 0,
      row: 12,
      colSpan: 4,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 0,
      row: 14,
      colSpan: 4,
      rowSpan: 5,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 0,
      row: 19,
      colSpan: 4,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 7,
      kind: PanelKind.minutesLater,
      col: 0,
      row: 25,
      colSpan: 4,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 0,
      row: 31,
      colSpan: 4,
      rowSpan: 1,
    ),
  ],
);

/// Landscape with the analog dial in place of the digital clock, above the
/// completion countdown.
const defaultLandscapeAnalogLayout = PanelLayout(
  columns: 6,
  rows: 12,
  placements: [
    PanelPlacement(
      id: 8,
      kind: PanelKind.analogClock,
      col: 0,
      row: 0,
      colSpan: 2,
      rowSpan: 8,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.completion,
      col: 0,
      row: 8,
      colSpan: 2,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 2,
      row: 0,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 2,
      row: 6,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 3,
      kind: PanelKind.targets,
      col: 4,
      row: 0,
      colSpan: 2,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 7,
      kind: PanelKind.minutesLater,
      col: 4,
      row: 4,
      colSpan: 2,
      rowSpan: 6,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 4,
      row: 10,
      colSpan: 2,
      rowSpan: 2,
    ),
  ],
);

/// The layout to show for [stored] (what is saved, or the plain default when
/// nothing is): with the analog clock on, a layout that is still the plain
/// default (compared by content, so one saved unchanged and read back counts)
/// becomes its analog counterpart, while one the user has changed is kept as
/// it is.
PanelLayout resolvePanelLayout({
  required PanelLayout stored,
  required PanelOrientation orientation,
  required bool analogClock,
}) {
  if (!analogClock) return stored;
  return switch (orientation) {
    PanelOrientation.portrait =>
      stored.sameAs(defaultPortraitLayout)
          ? defaultPortraitAnalogLayout
          : stored,
    PanelOrientation.landscape =>
      stored.sameAs(defaultLandscapeLayout)
          ? defaultLandscapeAnalogLayout
          : stored,
  };
}

const defaultPanelLayouts = PanelLayouts(
  portrait: defaultPortraitLayout,
  landscape: defaultLandscapeLayout,
);
