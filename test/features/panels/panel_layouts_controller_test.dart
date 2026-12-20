import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

const _custom = PanelLayout(
  columns: 2,
  rows: 2,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.timer,
      col: 0,
      row: 0,
      colSpan: 2,
      rowSpan: 2,
    ),
  ],
);

void main() {
  group('PanelLayoutsController', () {
    test('uses the defaults when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();

      final layouts = await container.read(
        panelLayoutsControllerProvider.future,
      );

      expect(layouts.portrait, same(defaultPortraitLayout));
      expect(layouts.landscape, same(defaultLandscapeLayout));
    });

    test('falls back to the defaults for garbage in storage', () async {
      for (final raw in <Object>['not json', '[1,2]', '{"portrait": 3}', 5]) {
        SharedPreferences.setMockInitialValues({panelLayoutsJsonKey: raw});
        final container = _container();

        final layouts = await container.read(
          panelLayoutsControllerProvider.future,
        );

        expect(layouts.portrait, same(defaultPortraitLayout), reason: '$raw');
        expect(layouts.landscape, same(defaultLandscapeLayout), reason: '$raw');
      }
    });

    test('falls back per orientation, keeping the one that is valid', () async {
      SharedPreferences.setMockInitialValues({
        panelLayoutsJsonKey: jsonEncode({
          'portrait': _custom.toJson(),
          'landscape': {'columns': 0},
        }),
      });
      final container = _container();

      final layouts = await container.read(
        panelLayoutsControllerProvider.future,
      );

      expect(layouts.portrait.toJson(), _custom.toJson());
      expect(layouts.landscape, same(defaultLandscapeLayout));
    });

    test(
      'an unknown newer version is not half-read: defaults are used',
      () async {
        SharedPreferences.setMockInitialValues({
          panelLayoutsJsonKey: jsonEncode({
            'version': panelLayoutsVersion + 1,
            'portrait': _custom.toJson(),
            'landscape': _custom.toJson(),
          }),
        });
        final container = _container();

        final layouts = await container.read(
          panelLayoutsControllerProvider.future,
        );

        expect(layouts.portrait, same(defaultPortraitLayout));
        expect(layouts.landscape, same(defaultLandscapeLayout));
      },
    );

    test('data stored without a version is still read', () async {
      SharedPreferences.setMockInitialValues({
        panelLayoutsJsonKey: jsonEncode({'portrait': _custom.toJson()}),
      });
      final container = _container();

      final layouts = await container.read(
        panelLayoutsControllerProvider.future,
      );

      expect(layouts.portrait.toJson(), _custom.toJson());
    });

    test(
      'a version 1 landscape layout is widened and keeps its look',
      () async {
        // Version 1 had six landscape cells across: every panel doubles in
        // columns and width, so it covers the same part of the screen.
        SharedPreferences.setMockInitialValues({
          panelLayoutsJsonKey: jsonEncode({
            'version': 1,
            'portrait': _custom.toJson(),
            'landscape': _custom.toJson(),
          }),
        });
        final container = _container();

        final layouts = await container.read(
          panelLayoutsControllerProvider.future,
        );

        expect(
          layouts.portrait.toJson(),
          _custom.toJson(),
          reason: 'unchanged',
        );
        expect(layouts.landscape.columns, 4);
        expect(layouts.landscape.rows, 2);
        final p = layouts.landscape.placements.single;
        expect((p.col, p.colSpan, p.row, p.rowSpan), (0, 4, 0, 2));
      },
    );

    test(
      'a version 1 landscape layout too wide to double is replaced',
      () async {
        SharedPreferences.setMockInitialValues({
          panelLayoutsJsonKey: jsonEncode({
            'version': 1,
            'landscape': {
              'columns': maxPanelGridColumns,
              'rows': 1,
              'placements': [
                {
                  'id': 1,
                  'kind': 'timer',
                  'col': 0,
                  'row': 0,
                  'colSpan': maxPanelGridColumns,
                  'rowSpan': 1,
                },
              ],
            },
          }),
        });
        final container = _container();

        final layouts = await container.read(
          panelLayoutsControllerProvider.future,
        );

        expect(layouts.landscape, same(defaultLandscapeLayout));
      },
    );

    test('a widened layout is not widened again after it is saved', () async {
      SharedPreferences.setMockInitialValues({
        panelLayoutsJsonKey: jsonEncode({
          'version': 1,
          'landscape': _custom.toJson(),
        }),
      });
      final first = _container();
      await first.read(panelLayoutsControllerProvider.future);
      // Any save writes the (widened) layouts back as the current version.
      await first
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(PanelOrientation.portrait, _custom);

      final second = _container();
      final layouts = await second.read(panelLayoutsControllerProvider.future);

      expect(layouts.landscape.columns, 4);
      expect(layouts.landscape.placements.single.colSpan, 4);
    });

    test('a current landscape layout is read as it is', () async {
      SharedPreferences.setMockInitialValues({
        panelLayoutsJsonKey: jsonEncode({
          'version': panelLayoutsVersion,
          'landscape': _custom.toJson(),
        }),
      });
      final container = _container();

      final layouts = await container.read(
        panelLayoutsControllerProvider.future,
      );

      expect(layouts.landscape.toJson(), _custom.toJson());
    });

    test('setLayout ignores an empty layout', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(panelLayoutsControllerProvider.future);

      await container
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(
            PanelOrientation.portrait,
            const PanelLayout(columns: 2, rows: 2, placements: []),
          );

      expect(
        container.read(panelLayoutsControllerProvider).value!.portrait,
        same(defaultPortraitLayout),
      );
    });

    test('setLayout updates one orientation and persists both', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(panelLayoutsControllerProvider.future);

      await container
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(PanelOrientation.landscape, _custom);

      final state = container.read(panelLayoutsControllerProvider).value!;
      expect(state.landscape.toJson(), _custom.toJson());
      expect(state.portrait, same(defaultPortraitLayout));

      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(
        prefs.getString(panelLayoutsJsonKey)!,
      ) as Map<String, dynamic>;
      expect(stored['version'], panelLayoutsVersion);
      expect(stored['landscape'], _custom.toJson());
      expect(stored['portrait'], defaultPortraitLayout.toJson());
    });

    test('a saved layout is read back by a new container', () async {
      SharedPreferences.setMockInitialValues({});
      final first = _container();
      await first.read(panelLayoutsControllerProvider.future);
      await first
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(PanelOrientation.portrait, _custom);

      final second = _container();
      final layouts = await second.read(panelLayoutsControllerProvider.future);

      expect(layouts.portrait.toJson(), _custom.toJson());
    });

    test(
      'setLayout ignores a layout that would not survive a restart',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = _container();
        await container.read(panelLayoutsControllerProvider.future);
        const overlapping = PanelLayout(
          columns: 2,
          rows: 2,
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
              kind: PanelKind.timer,
              col: 1,
              row: 1,
              colSpan: 1,
              rowSpan: 1,
            ),
          ],
        );

        await container
            .read(panelLayoutsControllerProvider.notifier)
            .setLayout(PanelOrientation.portrait, overlapping);

        expect(
          container.read(panelLayoutsControllerProvider).value!.portrait,
          same(defaultPortraitLayout),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(panelLayoutsJsonKey), isNull);
      },
    );
  });
}
