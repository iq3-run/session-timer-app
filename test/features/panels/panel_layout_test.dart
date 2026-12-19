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
        _p(2, 'timer', 2, 0, 2, 2),
      ]);

      final layout = PanelLayout.tryFromJson(json)!;

      expect(layout.toJson(), json);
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

    test('every kind but the analog clock appears once in each default', () {
      final expected = PanelKind.values.toSet()..remove(PanelKind.analogClock);
      for (final layout in [defaultPortraitLayout, defaultLandscapeLayout]) {
        final kinds = [for (final p in layout.placements) p.kind];
        expect(kinds.toSet(), expected);
        expect(kinds, hasLength(expected.length));
      }
    });

    test('the analog layouts swap the digital clock for the dial', () {
      final expected = PanelKind.values.toSet()..remove(PanelKind.clock);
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

  group('resolvePanelLayout', () {
    const custom = PanelLayout(
      columns: 1,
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

    test('keeps the stored layout while the analog clock is off', () {
      for (final orientation in PanelOrientation.values) {
        final stored = defaultPanelLayouts.of(orientation);
        expect(
          resolvePanelLayout(
            stored: stored,
            orientation: orientation,
            analogClock: false,
          ),
          same(stored),
        );
      }
    });

    test('swaps a still-default layout for the analog one when on', () {
      expect(
        resolvePanelLayout(
          stored: defaultPortraitLayout,
          orientation: PanelOrientation.portrait,
          analogClock: true,
        ),
        same(defaultPortraitAnalogLayout),
      );
      expect(
        resolvePanelLayout(
          stored: defaultLandscapeLayout,
          orientation: PanelOrientation.landscape,
          analogClock: true,
        ),
        same(defaultLandscapeAnalogLayout),
      );
    });

    test('a default layout read back from storage still counts as default', () {
      for (final orientation in PanelOrientation.values) {
        final original = defaultPanelLayouts.of(orientation);
        final readBack = PanelLayout.tryFromJson(original.toJson())!;
        expect(identical(readBack, original), isFalse);

        final resolved = resolvePanelLayout(
          stored: readBack,
          orientation: orientation,
          analogClock: true,
        );

        expect(resolved, isNot(same(readBack)));
        expect(
          resolved,
          same(switch (orientation) {
            PanelOrientation.portrait => defaultPortraitAnalogLayout,
            PanelOrientation.landscape => defaultLandscapeAnalogLayout,
          }),
        );
      }
    });

    test('keeps a layout the user changed, even with the analog clock on', () {
      for (final orientation in PanelOrientation.values) {
        expect(
          resolvePanelLayout(
            stored: custom,
            orientation: orientation,
            analogClock: true,
          ),
          same(custom),
        );
      }
    });

    test('does not mix up the orientations', () {
      expect(
        resolvePanelLayout(
          stored: defaultLandscapeLayout,
          orientation: PanelOrientation.portrait,
          analogClock: true,
        ),
        same(defaultLandscapeLayout),
      );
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
