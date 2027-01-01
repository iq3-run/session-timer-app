import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layout_editing.dart';

PanelPlacement _p(
  int id,
  int col,
  int row,
  int colSpan,
  int rowSpan, [
  PanelKind kind = PanelKind.clock,
]) => PanelPlacement(
  id: id,
  kind: kind,
  col: col,
  row: row,
  colSpan: colSpan,
  rowSpan: rowSpan,
);

PanelLayout _layout(List<PanelPlacement> placements, {int c = 4, int r = 8}) =>
    PanelLayout(columns: c, rows: r, placements: placements);

PanelPlacement _at(PanelLayout l, int id) =>
    l.placements.firstWhere((p) => p.id == id);

void main() {
  group('movePanel', () {
    test('moves to a free spot', () {
      final l = _layout([_p(1, 0, 0, 2, 2), _p(2, 2, 0, 2, 2)]);
      final moved = movePanel(l, 1, 0, 4)!;
      expect(_at(moved, 1).row, 4);
      expect(_at(moved, 2).row, 0);
    });

    test('may overlap its own old cells', () {
      final l = _layout([_p(1, 0, 0, 2, 4)]);
      expect(movePanel(l, 1, 0, 2), isNotNull);
    });

    test('rejects an overlap with another panel', () {
      final l = _layout([_p(1, 0, 0, 2, 2), _p(2, 2, 0, 2, 2)]);
      expect(movePanel(l, 1, 1, 0), isNull);
    });

    test('rejects leaving the grid on every side', () {
      final l = _layout([_p(1, 1, 1, 2, 2)]);
      expect(movePanel(l, 1, -1, 1), isNull);
      expect(movePanel(l, 1, 1, -1), isNull);
      expect(movePanel(l, 1, 3, 1), isNull);
      expect(movePanel(l, 1, 1, 7), isNull);
    });

    test('allows touching the far edges', () {
      final l = _layout([_p(1, 0, 0, 2, 2)]);
      expect(movePanel(l, 1, 2, 6), isNotNull);
    });

    test('rejects an unknown id', () {
      expect(movePanel(_layout([_p(1, 0, 0, 1, 1)]), 9, 1, 1), isNull);
    });
  });

  group('resizePanel', () {
    test('grows into free cells and keeps the top-left', () {
      final l = _layout([_p(1, 1, 1, 1, 1)]);
      final r = resizePanel(l, 1, 3, 2)!;
      expect(_at(r, 1).col, 1);
      expect(_at(r, 1).row, 1);
      expect(_at(r, 1).colSpan, 3);
      expect(_at(r, 1).rowSpan, 2);
    });

    test('shrinks', () {
      final l = _layout([_p(1, 0, 0, 4, 4)]);
      expect(_at(resizePanel(l, 1, 1, 1)!, 1).colSpan, 1);
    });

    test('rejects an overlap', () {
      final l = _layout([_p(1, 0, 0, 1, 1), _p(2, 1, 0, 1, 1)]);
      expect(resizePanel(l, 1, 2, 1), isNull);
    });

    test('rejects leaving the grid', () {
      final l = _layout([_p(1, 2, 0, 1, 1)]);
      expect(resizePanel(l, 1, 3, 1), isNull);
      expect(resizePanel(l, 1, 1, 9), isNull);
    });

    test('rejects a size below one cell', () {
      final l = _layout([_p(1, 0, 0, 2, 2)]);
      expect(resizePanel(l, 1, 0, 2), isNull);
      expect(resizePanel(l, 1, 2, 0), isNull);
    });

    test('rejects an unknown id', () {
      expect(resizePanel(_layout([_p(1, 0, 0, 1, 1)]), 9, 1, 1), isNull);
    });
  });

  group('removePanel', () {
    test('removes one panel and keeps the others', () {
      final l = _layout([_p(1, 0, 0, 2, 2), _p(2, 2, 0, 2, 2)]);
      final r = removePanel(l, 1)!;
      expect(r.placements.map((p) => p.id), [2]);
    });

    test('keeps the last panel', () {
      expect(removePanel(_layout([_p(1, 0, 0, 1, 1)]), 1), isNull);
    });

    test('rejects an unknown id', () {
      final l = _layout([_p(1, 0, 0, 1, 1), _p(2, 1, 0, 1, 1)]);
      expect(removePanel(l, 9), isNull);
    });
  });

  group('addPanel', () {
    test('uses the first free spot, top to bottom then left to right', () {
      final l = _layout([_p(1, 0, 0, 2, 3)], r: 12);
      final r = addPanel(l, PanelKind.flashPoints)!;
      final added = _at(r, 2);
      expect(added.kind, PanelKind.flashPoints);
      expect(added.col, 2);
      expect(added.row, 0);
      expect(added.colSpan, 2);
      expect(added.rowSpan, 2);
    });

    test('gives a new id above every existing one', () {
      final l = _layout([_p(5, 0, 0, 4, 3)], r: 12);
      expect(addPanel(l, PanelKind.clock)!.placements.last.id, 6);
    });

    test('narrows the default size to a small grid', () {
      final l = _layout([_p(1, 0, 0, 1, 1)], c: 2, r: 12);
      final added = _at(addPanel(l, PanelKind.timer)!, 2);
      expect(added.colSpan, 2);
    });

    test('settles for a shorter panel when that is all that is free', () {
      // 8 rows: the first panel leaves 3 free rows below it, the timer asks
      // for 6 and may shrink to 3.
      final l = _layout([_p(1, 0, 0, 4, 5)]);
      final added = _at(addPanel(l, PanelKind.timer)!, 2);
      expect(added.row, 5);
      expect(added.rowSpan, 3);
    });

    test('returns null when there is no room', () {
      final l = _layout([_p(1, 0, 0, 4, 8)]);
      expect(addPanel(l, PanelKind.clock), isNull);
    });

    test('gives a timer the lowest free number, and stops at three', () {
      PanelLayout? layout = const PanelLayout(
        columns: 4,
        rows: 40,
        placements: [
          PanelPlacement(
            id: 1,
            kind: PanelKind.timer,
            col: 0,
            row: 0,
            colSpan: 4,
            rowSpan: 6,
            number: 2,
          ),
        ],
      );
      layout = addPanel(layout, PanelKind.timer);
      layout = addPanel(layout!, PanelKind.timer);
      expect(layout!.placements.map((p) => p.number), [2, 1, 3]);
      expect(layout.nextNumber(PanelKind.timer), isNull);
      expect(addPanel(layout, PanelKind.timer), isNull);
      expect(addPanel(layout, PanelKind.clock), isNotNull);
    });

    test('moving and resizing keep the number', () {
      const layout = PanelLayout(
        columns: 4,
        rows: 4,
        placements: [
          PanelPlacement(
            id: 1,
            kind: PanelKind.timer,
            col: 0,
            row: 0,
            colSpan: 1,
            rowSpan: 1,
            number: 3,
          ),
        ],
      );
      expect(movePanel(layout, 1, 1, 1)!.placements.single.number, 3);
      expect(resizePanel(layout, 1, 2, 2)!.placements.single.number, 3);
    });

    test('never produces an invalid layout', () {
      var l = _layout([_p(1, 0, 0, 1, 1)], r: 26);
      for (final kind in PanelKind.values) {
        l = addPanel(l, kind) ?? l;
        expect(l.isValid, isTrue);
      }
    });

    test('can add to the default layouts until they are full', () {
      var l = defaultPortraitLayout;
      for (var i = 0; i < 40; i++) {
        final next = addPanel(l, PanelKind.flashPoints);
        if (next == null) break;
        l = next;
        expect(l.isValid, isTrue);
      }
    });
  });
}
