import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_edit_toolbar.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

PanelPlacement _p(int id, PanelKind kind, int c, int r, int cs, int rs) =>
    PanelPlacement(
      id: id,
      kind: kind,
      col: c,
      row: r,
      colSpan: cs,
      rowSpan: rs,
    );

Future<void> _pump(
  WidgetTester tester, {
  PanelLayout? layout,
  Size size = const Size(400, 800),
}) async {
  SharedPreferences.setMockInitialValues({
    if (layout != null)
      panelLayoutsJsonKey: jsonEncode({
        'version': 1,
        'portrait': layout.toJson(),
        'landscape': layout.toJson(),
      }),
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const ProviderScope(
      child: MaterialApp(home: Scaffold(body: PanelEditToolbar())),
    ),
  );
  await tester.pumpAndSettle();
}

Future<PanelLayout> _savedPortrait() async {
  final prefs = await SharedPreferences.getInstance();
  final json = jsonDecode(prefs.getString(panelLayoutsJsonKey)!) as Map;
  return PanelLayout.tryFromJson(json['portrait'] as Map<String, dynamic>)!;
}

void main() {
  testWidgets('offers the LINE unread panel on Android', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const Key('panelAddButton')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('panelAddOption_lineUnread'), skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('does not offer the LINE unread panel where the add-on cannot '
      'run, but offers everything else', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pump(tester);
    await tester.tap(find.byKey(const Key('panelAddButton')));
    await tester.pumpAndSettle();
    for (final kind in PanelKind.values) {
      expect(
        find.byKey(Key('panelAddOption_${kind.id}'), skipOffstage: false),
        kind == PanelKind.lineUnread ? findsNothing : findsOneWidget,
        reason: kind.id,
      );
    }
  });

  test('only the LINE unread panel is limited to Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // Nothing to set up there, so no gear on a panel that cannot run.
    expect(PanelKind.lineUnread.hasSettings, isFalse);
    expect(PanelKind.analogClock.hasSettings, isTrue);
    expect(
      PanelKind.values.where((k) => !k.isAvailableHere),
      [PanelKind.lineUnread],
    );
  });

  testWidgets('says which orientation is being edited', (tester) async {
    await _pump(tester);
    expect(find.text('縦画面の配置を編集中'), findsOneWidget);
  });

  testWidgets('says landscape when the screen is wide', (tester) async {
    await _pump(tester, size: const Size(800, 400));
    expect(find.text('横画面の配置を編集中'), findsOneWidget);
  });

  testWidgets('add lists every kind and places the chosen one', (tester) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 12,
      placements: [_p(1, PanelKind.clock, 0, 0, 4, 3)],
    );
    await _pump(tester, layout: layout);

    await tester.tap(find.byKey(const Key('panelAddButton')));
    await tester.pumpAndSettle();
    for (final kind in PanelKind.values) {
      expect(find.byKey(Key('panelAddOption_${kind.id}')), findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('panelAddOption_flashPoints')));
    await tester.pumpAndSettle();

    final saved = await _savedPortrait();
    expect(saved.placements, hasLength(2));
    final added = saved.placements.last;
    expect(added.kind, PanelKind.flashPoints);
    expect(added.id, 2);
    expect(added.row, 3);
  });

  testWidgets('adding with no room says so and changes nothing', (
    tester,
  ) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 4,
      placements: [_p(1, PanelKind.clock, 0, 0, 4, 4)],
    );
    await _pump(tester, layout: layout);

    await tester.tap(find.byKey(const Key('panelAddButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panelAddOption_timer')));
    await tester.pumpAndSettle();

    expect(find.textContaining('空きがありません'), findsOneWidget);
    expect((await _savedPortrait()).placements, hasLength(1));
  });

  testWidgets('dismissing the add sheet adds nothing', (tester) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 12,
      placements: [_p(1, PanelKind.clock, 0, 0, 4, 3)],
    );
    await _pump(tester, layout: layout);

    await tester.tap(find.byKey(const Key('panelAddButton')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    expect((await _savedPortrait()).placements, hasLength(1));
  });

  testWidgets('the standard preset restores the default layout', (
    tester,
  ) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 4,
      placements: [_p(1, PanelKind.clock, 0, 0, 1, 1)],
    );
    await _pump(tester, layout: layout);

    await tester.tap(find.byKey(const Key('panelPresetButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panelPresetStandard')));
    await tester.pumpAndSettle();

    expect((await _savedPortrait()).sameAs(defaultPortraitLayout), isTrue);
  });

  testWidgets('the analog preset puts the dial in', (tester) async {
    await _pump(tester);

    await tester.tap(find.byKey(const Key('panelPresetButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panelPresetAnalog')));
    await tester.pumpAndSettle();

    final saved = await _savedPortrait();
    expect(saved.sameAs(defaultPortraitAnalogLayout), isTrue);
    expect(
      saved.placements.any((p) => p.kind == PanelKind.analogClock),
      isTrue,
    );
  });

  testWidgets('dismissing the preset dialog changes nothing', (tester) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 4,
      placements: [_p(1, PanelKind.clock, 0, 0, 1, 1)],
    );
    await _pump(tester, layout: layout);

    await tester.tap(find.byKey(const Key('panelPresetButton')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect((await _savedPortrait()).placements, hasLength(1));
  });
}
