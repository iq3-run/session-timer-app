import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';

/// Portrait: one column of panels in the order the screen has always had,
/// each about as tall as its content.
const defaultPortraitLayout = PanelLayout(
  columns: 4,
  rows: 20,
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
      rowSpan: 3,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 0,
      row: 10,
      colSpan: 4,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 0,
      row: 14,
      colSpan: 4,
      rowSpan: 4,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 0,
      row: 18,
      colSpan: 4,
      rowSpan: 2,
    ),
  ],
);

/// Landscape: three columns, so everything fits without scrolling.
const defaultLandscapeLayout = PanelLayout(
  columns: 6,
  rows: 4,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.clock,
      col: 0,
      row: 0,
      colSpan: 2,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.completion,
      col: 0,
      row: 2,
      colSpan: 2,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 4,
      kind: PanelKind.stopwatch,
      col: 2,
      row: 0,
      colSpan: 2,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 5,
      kind: PanelKind.timer,
      col: 2,
      row: 2,
      colSpan: 2,
      rowSpan: 2,
    ),
    PanelPlacement(
      id: 3,
      kind: PanelKind.targets,
      col: 4,
      row: 0,
      colSpan: 2,
      rowSpan: 3,
    ),
    PanelPlacement(
      id: 6,
      kind: PanelKind.flashPoints,
      col: 4,
      row: 3,
      colSpan: 2,
      rowSpan: 1,
    ),
  ],
);

const defaultPanelLayouts = PanelLayouts(
  portrait: defaultPortraitLayout,
  landscape: defaultLandscapeLayout,
);
