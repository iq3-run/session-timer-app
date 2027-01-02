import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';

Map<String, dynamic> _p(
  int id,
  String kind,
  int col,
  int row,
  int colSpan,
  int rowSpan,
) => {
  'id': id,
  'kind': kind,
  'col': col,
  'row': row,
  'colSpan': colSpan,
  'rowSpan': rowSpan,
};

Map<String, dynamic> _layout(
  List<Map<String, dynamic>> placements, {
  int columns = 4,
  int rows = 4,
}) => {'columns': columns, 'rows': rows, 'placements': placements};

void main() {
  group('PanelKind.tryFromId', () {
    test('round-trips every kind', () {
      for (final kind in PanelKind.values) {
        expect(PanelKind.tryFromId(kind.id), kind);
      }
    });

    test('is null for an unknown or non-string id', () {
      expect(PanelKind.tryFromId('nope'), isNull);
      expect(PanelKind.tryFromId(3), isNull);
      expect(PanelKind.tryFromId(null), isNull);
    });
  });

  group('PanelLayout.tryFromJson', () {
    test('round-trips a valid layout', () {
      final json = _layout([
        _p(1, 'clock', 0, 0, 2, 1),
        {..._p(2, 'timer', 2, 0, 2, 2), 'number': 2},
      ]);

      final layout = PanelLayout.tryFromJson(json)!;

      expect(layout.toJson(), json);
    });

    List<(int, int)>? numbersOf(List<Map<String, dynamic>> placements) =>
        PanelLayout.tryFromJson(
          _layout(placements),
        )?.placements.map((p) => (p.id, p.number)).toList();

    test('numbers timers saved without one in order, up to three', () {
      expect(
        numbersOf([
          for (var i = 0; i < 4; i++) _p(10 + i, 'timer', i, 0, 1, 1),
          _p(20, 'clock', 0, 1, 1, 1),
        ]),
        [(10, 1), (11, 2), (12, 3), (20, 1)],
      );
    });

    test('each numbered kind is numbered on its own', () {
      expect(
        numbersOf([
          _p(1, 'minutesLater', 0, 0, 1, 1),
          _p(2, 'timer', 1, 0, 1, 1),
          _p(3, 'minutesLater', 2, 0, 1, 1),
          {..._p(4, 'minutesLater', 3, 0, 1, 1), 'number': 4},
        ]),
        [(1, 1), (2, 1), (3, 2)],
      );
    });

    test('a timer without a number takes one that no other has', () {
      expect(
        numbersOf([
          _p(1, 'timer', 0, 0, 1, 1),
          {..._p(2, 'timer', 1, 0, 1, 1), 'number': 1},
          _p(3, 'timer', 2, 0, 1, 1),
        ]),
        [(1, 2), (2, 1), (3, 3)],
      );
    });

    test('drops a number that is repeated, out of range or not a number', () {
      expect(
        numbersOf([
          {..._p(1, 'timer', 0, 0, 1, 1), 'number': 2},
          {..._p(2, 'timer', 1, 0, 1, 1), 'number': 2},
          {..._p(3, 'timer', 2, 0, 1, 1), 'number': 4},
          {..._p(4, 'timer', 3, 0, 1, 1), 'number': 0},
          {..._p(5, 'timer', 0, 1, 1, 1), 'number': '1'},
        ]),
        [(1, 2)],
      );
    });

    test('the built-in defaults survive a round-trip unchanged', () {
      for (final layout in [defaultPortraitLayout, defaultLandscapeLayout]) {
        final back = PanelLayout.tryFromJson(layout.toJson())!;
        expect(back.placements.length, layout.placements.length);
      }
    });

    test('rejects a grid size outside the allowed range', () {
      final one = [_p(1, 'clock', 0, 0, 1, 1)];
      expect(PanelLayout.tryFromJson(_layout(one, columns: 0)), isNull);
      expect(
        PanelLayout.tryFromJson(
          _layout(one, columns: maxPanelGridColumns + 1),
        ),
        isNull,
      );
      expect(PanelLayout.tryFromJson(_layout(one, rows: 0)), isNull);
      expect(
        PanelLayout.tryFromJson(_layout(one, rows: maxPanelGridRows + 1)),
        isNull,
      );
    });

    test('is null when the shape is wrong', () {
      expect(PanelLayout.tryFromJson({}), isNull);
      expect(
        PanelLayout.tryFromJson({'columns': 4, 'rows': 4, 'placements': 'x'}),
        isNull,
      );
    });

    test('is null when no placement is left', () {
      expect(PanelLayout.tryFromJson(_layout([])), isNull);
      expect(
        PanelLayout.tryFromJson(_layout([_p(1, 'bogus', 0, 0, 1, 1)])),
        isNull,
      );
    });

    test('drops placements that are malformed or outside the grid', () {
      final layout = PanelLayout.tryFromJson(
        _layout([
          _p(1, 'clock', 0, 0, 1, 1),
          _p(2, 'bogus', 1, 0, 1, 1), // unknown kind
          _p(3, 'timer', 3, 3, 2, 1), // sticks out to the right
          _p(4, 'timer', 0, 3, 1, 2), // sticks out the bottom
          _p(5, 'timer', -1, 0, 1, 1), // negative origin
          _p(6, 'timer', 1, 1, 0, 1), // empty
          {'id': 7, 'kind': 'timer'}, // missing fields
        ]),
      )!;

      expect([for (final p in layout.placements) p.id], [1]);
    });

    test('drops a placement that overlaps an earlier one', () {
      final layout = PanelLayout.tryFromJson(
        _layout([
          _p(1, 'clock', 0, 0, 2, 2),
          _p(2, 'timer', 1, 1, 2, 2), // overlaps #1
          _p(3, 'stopwatch', 2, 0, 2, 1), // touches but doesn't overlap
        ]),
      )!;

      expect([for (final p in layout.placements) p.id], [1, 3]);
    });

    test('drops a placement that reuses an earlier id', () {
      final layout = PanelLayout.tryFromJson(
        _layout([
          _p(1, 'clock', 0, 0, 1, 1),
          _p(1, 'timer', 2, 2, 1, 1),
        ]),
      )!;

      expect(layout.placements.single.kind, PanelKind.clock);
    });

    test('the same kind may be placed twice under different ids', () {
      final layout = PanelLayout.tryFromJson(
        _layout([
          _p(1, 'timer', 0, 0, 1, 1),
          _p(2, 'timer', 1, 0, 1, 1),
        ]),
      )!;

      expect(layout.placements, hasLength(2));
    });
  });

  group('PanelLayout.withDoubledColumns', () {
    test('doubles the columns, cols and widths, leaving rows alone', () {
      final doubled = defaultPortraitLayout.withDoubledColumns()!;
      expect(doubled.columns, defaultPortraitLayout.columns * 2);
      expect(doubled.rows, defaultPortraitLayout.rows);
      for (final (i, p) in doubled.placements.indexed) {
        final was = defaultPortraitLayout.placements[i];
        expect((p.id, p.kind), (was.id, was.kind));
        expect((p.col, p.colSpan), (was.col * 2, was.colSpan * 2));
        expect((p.row, p.rowSpan), (was.row, was.rowSpan));
      }
      expect(doubled.isValid, isTrue);
    });

    test('is null when the grid would get too wide', () {
      const wide = PanelLayout(
        columns: maxPanelGridColumns,
        rows: 1,
        placements: [
          PanelPlacement(
            id: 1,
            kind: PanelKind.timer,
            col: 0,
            row: 0,
            colSpan: 1,
            rowSpan: 1,
          ),
        ],
      );
      expect(wide.withDoubledColumns(), isNull);
    });
  });

  group('landscape defaults', () {
    test(
      'are twelve cells across: three columns of panels, four cells wide',
      () {
        for (final layout in [
          defaultLandscapeLayout,
          defaultLandscapeAnalogLayout,
        ]) {
          expect(layout.columns, 12);
          expect(
            {for (final p in layout.placements) p.col},
            {0, 4, 8},
          );
          expect({for (final p in layout.placements) p.colSpan}, {4});
        }
      },
    );
  });

  group('PanelLayout.isValid', () {
    test('is true for a good layout and for both defaults', () {
      expect(defaultPortraitLayout.isValid, isTrue);
      expect(defaultLandscapeLayout.isValid, isTrue);
    });

    test('is false for an empty, overlapping or out-of-grid layout', () {
      const empty = PanelLayout(columns: 2, rows: 2, placements: []);
      const sticksOut = PanelLayout(
        columns: 2,
        rows: 2,
        placements: [
          PanelPlacement(
            id: 1,
            kind: PanelKind.clock,
            col: 1,
            row: 0,
            colSpan: 2,
            rowSpan: 1,
          ),
        ],
      );
      expect(empty.isValid, isFalse);
      expect(sticksOut.isValid, isFalse);
    });
  });

  group('built-in defaults', () {
    test('every default placement is valid and none overlap', () {
      for (final layout in [defaultPortraitLayout, defaultLandscapeLayout]) {
        final parsed = PanelLayout.tryFromJson(layout.toJson())!;
        expect(parsed.placements, hasLength(layout.placements.length));
      }
    });

    test(
      'every kind but the analog clock and the add-on one is in each default',
      () {
        // The LINE unread panel needs a separate app; it is added by choice.
        final expected = PanelKind.values.toSet()
          ..remove(PanelKind.analogClock)
          ..remove(PanelKind.lineUnread);
        for (final layout in [defaultPortraitLayout, defaultLandscapeLayout]) {
          final kinds = [for (final p in layout.placements) p.kind];
          expect(kinds.toSet(), expected);
          expect(kinds, hasLength(expected.length));
        }
      },
    );

    test('the analog layouts swap the digital clock for the dial', () {
      final expected = PanelKind.values.toSet()
        ..remove(PanelKind.clock)
        ..remove(PanelKind.lineUnread);
      for (final layout in [
        defaultPortraitAnalogLayout,
        defaultLandscapeAnalogLayout,
      ]) {
        final kinds = [for (final p in layout.placements) p.kind];
        expect(kinds.toSet(), expected);
        expect(kinds, hasLength(expected.length));
        expect(layout.isValid, isTrue);
      }
    });
  });

  group('PanelLayouts', () {
    test('of() picks by orientation and replacing() swaps only that one', () {
      const portrait = PanelLayout(columns: 1, rows: 1, placements: []);
      final swapped = defaultPanelLayouts.replacing(
        PanelOrientation.portrait,
        portrait,
      );

      expect(swapped.of(PanelOrientation.portrait), same(portrait));
      expect(
        swapped.of(PanelOrientation.landscape),
        same(defaultPanelLayouts.landscape),
      );
    });
  });
}
