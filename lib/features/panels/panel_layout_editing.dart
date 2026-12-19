import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';

/// Pure edits of a [PanelLayout], used by the layout editor. Each returns the
/// edited layout, or null when the edit is not allowed (it would leave the
/// grid, overlap another panel, remove the last panel, or there is no room),
/// so the caller can leave the layout as it is.

/// The size a newly added panel of [kind] asks for, in cells. Taken from the
/// default portrait layout, where the panels were sized to read well.
({int colSpan, int rowSpan}) defaultPanelSize(PanelKind kind) => switch (kind) {
  PanelKind.clock => (colSpan: 4, rowSpan: 3),
  PanelKind.completion => (colSpan: 4, rowSpan: 4),
  PanelKind.targets => (colSpan: 4, rowSpan: 2),
  PanelKind.stopwatch => (colSpan: 4, rowSpan: 5),
  PanelKind.timer => (colSpan: 4, rowSpan: 6),
  PanelKind.flashPoints => (colSpan: 2, rowSpan: 2),
  PanelKind.minutesLater => (colSpan: 4, rowSpan: 5),
  PanelKind.analogClock => (colSpan: 4, rowSpan: 6),
  PanelKind.lineUnread => (colSpan: 4, rowSpan: 4),
};

PanelPlacement? _find(PanelLayout layout, int id) {
  for (final p in layout.placements) {
    if (p.id == id) return p;
  }
  return null;
}

PanelLayout _with(PanelLayout layout, List<PanelPlacement> placements) =>
    PanelLayout(
      columns: layout.columns,
      rows: layout.rows,
      placements: placements,
    );

bool _inside(PanelLayout layout, PanelPlacement p) =>
    p.col >= 0 &&
    p.row >= 0 &&
    p.colSpan >= 1 &&
    p.rowSpan >= 1 &&
    p.col + p.colSpan <= layout.columns &&
    p.row + p.rowSpan <= layout.rows;

/// [layout] with panel [id] replaced by [moved], or null when [moved] leaves
/// the grid or overlaps another panel.
PanelLayout? _replacing(PanelLayout layout, int id, PanelPlacement moved) {
  if (!_inside(layout, moved)) return null;
  final others = [
    for (final p in layout.placements)
      if (p.id != id) p,
  ];
  if (others.any((p) => p.overlaps(moved))) return null;
  return _with(layout, [
    for (final p in layout.placements)
      if (p.id == id) moved else p,
  ]);
}

PanelPlacement _copy(
  PanelPlacement p, {
  int? col,
  int? row,
  int? colSpan,
  int? rowSpan,
}) => PanelPlacement(
  id: p.id,
  kind: p.kind,
  col: col ?? p.col,
  row: row ?? p.row,
  colSpan: colSpan ?? p.colSpan,
  rowSpan: rowSpan ?? p.rowSpan,
);

/// Moves panel [id] so its top-left cell is ([col], [row]).
PanelLayout? movePanel(PanelLayout layout, int id, int col, int row) {
  final panel = _find(layout, id);
  if (panel == null) return null;
  return _replacing(layout, id, _copy(panel, col: col, row: row));
}

/// Resizes panel [id] to [colSpan] × [rowSpan] cells, keeping its top-left.
PanelLayout? resizePanel(
  PanelLayout layout,
  int id,
  int colSpan,
  int rowSpan,
) {
  final panel = _find(layout, id);
  if (panel == null) return null;
  return _replacing(
    layout,
    id,
    _copy(panel, colSpan: colSpan, rowSpan: rowSpan),
  );
}

/// Removes panel [id]. The last panel stays: an empty layout is not valid
/// (nothing could be added back from an empty screen).
PanelLayout? removePanel(PanelLayout layout, int id) {
  if (_find(layout, id) == null || layout.placements.length <= 1) return null;
  return _with(layout, [
    for (final p in layout.placements)
      if (p.id != id) p,
  ]);
}

/// Adds a panel of [kind] at the first free spot (top to bottom, then left to
/// right). It asks for the kind's default size, narrowed to the grid, and
/// settles for a shorter panel (down to half the height) when that is all that
/// is free. Null when there is no room.
PanelLayout? addPanel(PanelLayout layout, PanelKind kind) {
  final size = defaultPanelSize(kind);
  final colSpan = size.colSpan.clamp(1, layout.columns);
  final rowSpan = size.rowSpan.clamp(1, layout.rows);
  final minRowSpan = (rowSpan + 1) ~/ 2;
  final id = layout.placements.fold<int>(0, (m, p) => p.id > m ? p.id : m) + 1;

  for (var rows = rowSpan; rows >= minRowSpan; rows--) {
    for (var row = 0; row + rows <= layout.rows; row++) {
      for (var col = 0; col + colSpan <= layout.columns; col++) {
        final candidate = PanelPlacement(
          id: id,
          kind: kind,
          col: col,
          row: row,
          colSpan: colSpan,
          rowSpan: rows,
        );
        if (layout.placements.any((p) => p.overlaps(candidate))) continue;
        return _with(layout, [...layout.placements, candidate]);
      }
    }
  }
  return null;
}
