import 'dart:convert';

import 'package:session_timer/features/panels/panel_kind.dart';

const minPanelGridSize = 1;
const maxPanelGridColumns = 24;
const maxPanelGridRows = 48;

/// One panel on the grid: [kind] drawn over [colSpan] × [rowSpan] cells
/// whose top-left cell is ([col], [row]). [id] tells placements apart (the
/// same kind may be placed more than once).
class PanelPlacement {
  const PanelPlacement({
    required this.id,
    required this.kind,
    required this.col,
    required this.row,
    required this.colSpan,
    required this.rowSpan,
  });

  /// Null for anything malformed, including an unknown kind.
  static PanelPlacement? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final kind = PanelKind.tryFromId(json['kind']);
    final col = json['col'];
    final row = json['row'];
    final colSpan = json['colSpan'];
    final rowSpan = json['rowSpan'];
    if (id is! int || kind == null) return null;
    if (col is! int || row is! int) return null;
    if (colSpan is! int || rowSpan is! int) return null;
    return PanelPlacement(
      id: id,
      kind: kind,
      col: col,
      row: row,
      colSpan: colSpan,
      rowSpan: rowSpan,
    );
  }

  final int id;
  final PanelKind kind;
  final int col;
  final int row;
  final int colSpan;
  final int rowSpan;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.id,
    'col': col,
    'row': row,
    'colSpan': colSpan,
    'rowSpan': rowSpan,
  };

  bool _fitsIn(int columns, int rows) =>
      col >= 0 &&
      row >= 0 &&
      colSpan >= 1 &&
      rowSpan >= 1 &&
      col + colSpan <= columns &&
      row + rowSpan <= rows;

  bool overlaps(PanelPlacement other) =>
      col < other.col + other.colSpan &&
      other.col < col + colSpan &&
      row < other.row + other.rowSpan &&
      other.row < row + rowSpan;
}

/// A [columns] × [rows] grid with the panels placed on it. Panels never
/// overlap and always lie inside the grid — [PanelLayout.tryFromJson] enforces
/// that for anything read from storage.
class PanelLayout {
  const PanelLayout({
    required this.columns,
    required this.rows,
    required this.placements,
  });

  /// Reads a stored layout, keeping what is valid: placements that are
  /// malformed, outside the grid, reuse an earlier id or overlap an earlier
  /// placement are dropped. Null when nothing usable is left (bad size, or no
  /// valid placement), so the caller can fall back to a default.
  static PanelLayout? tryFromJson(Map<String, dynamic> json) {
    final columns = json['columns'];
    final rows = json['rows'];
    final raw = json['placements'];
    if (columns is! int || rows is! int || raw is! List) return null;
    if (columns < minPanelGridSize || columns > maxPanelGridColumns) {
      return null;
    }
    if (rows < minPanelGridSize || rows > maxPanelGridRows) return null;

    final kept = <PanelPlacement>[];
    for (final entry in raw.whereType<Map<String, dynamic>>()) {
      final placement = PanelPlacement.tryFromJson(entry);
      if (placement == null || !placement._fitsIn(columns, rows)) continue;
      if (kept.any((k) => k.id == placement.id || k.overlaps(placement))) {
        continue;
      }
      kept.add(placement);
    }
    if (kept.isEmpty) return null;
    return PanelLayout(columns: columns, rows: rows, placements: kept);
  }

  final int columns;
  final int rows;
  final List<PanelPlacement> placements;

  /// The same layout on a grid twice as wide, every panel as wide as before
  /// on screen (twice the cells). Null when that is more columns than a grid
  /// may have.
  PanelLayout? withDoubledColumns() {
    if (columns * 2 > maxPanelGridColumns) return null;
    return PanelLayout(
      columns: columns * 2,
      rows: rows,
      placements: [
        for (final p in placements)
          PanelPlacement(
            id: p.id,
            kind: p.kind,
            col: p.col * 2,
            row: p.row,
            colSpan: p.colSpan * 2,
            rowSpan: p.rowSpan,
          ),
      ],
    );
  }

  /// Whether this layout would be read back from storage exactly as it is:
  /// a usable grid size, at least one placement, and every placement inside
  /// the grid with a unique id and no overlap. An empty layout is not valid.
  bool get isValid =>
      tryFromJson(toJson())?.placements.length == placements.length;

  /// Whether [other] places the same panels on the same grid, however each
  /// was created (a layout read back from storage is a different object).
  bool sameAs(PanelLayout other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  Map<String, dynamic> toJson() => {
    'columns': columns,
    'rows': rows,
    'placements': [for (final p in placements) p.toJson()],
  };
}

enum PanelOrientation { portrait, landscape }

/// The portrait and landscape layouts, stored side by side.
class PanelLayouts {
  const PanelLayouts({required this.portrait, required this.landscape});

  final PanelLayout portrait;
  final PanelLayout landscape;

  PanelLayout of(PanelOrientation orientation) => switch (orientation) {
    PanelOrientation.portrait => portrait,
    PanelOrientation.landscape => landscape,
  };

  PanelLayouts replacing(PanelOrientation orientation, PanelLayout layout) =>
      switch (orientation) {
        PanelOrientation.portrait => PanelLayouts(
          portrait: layout,
          landscape: landscape,
        ),
        PanelOrientation.landscape => PanelLayouts(
          portrait: portrait,
          landscape: layout,
        ),
      };
}
