import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_placement.dart';
import 'package:session_timer/features/line_unread/line_unread_scheduler.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

Future<({ProviderContainer container, FakeLineUnreadBridge bridge})> _pump(
  WidgetTester tester, {
  bool withChat = true,
  // false leaves the real layouts (no LINE panel by default) in charge.
  bool placed = true,
  PanelLayouts? layouts,
}) async {
  SharedPreferences.setMockInitialValues({
    if (layouts != null)
      panelLayoutsJsonKey: jsonEncode({
        'version': panelLayoutsVersion,
        'portrait': layouts.portrait.toJson(),
        'landscape': layouts.landscape.toJson(),
      }),
  });
  final bridge = FakeLineUnreadBridge();
  final container = ProviderContainer(
    overrides: [
      lineUnreadBridgeProvider.overrideWithValue(bridge),
      if (placed) lineUnreadPanelPlacedProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  final settings = container.read(
    lineUnreadSettingsControllerProvider.notifier,
  );
  await container.read(lineUnreadSettingsControllerProvider.future);
  if (withChat) {
    await settings.addChat('a');
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const LineUnreadScheduler(child: SizedBox.shrink()),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, bridge: bridge);
}

// Turns the first panel of [layout] into the LINE unread panel.
PanelLayout _withLinePanel(PanelLayout layout) {
  final first = layout.placements.first;
  return PanelLayout(
    columns: layout.columns,
    rows: layout.rows,
    placements: [
      PanelPlacement(
        id: first.id,
        kind: PanelKind.lineUnread,
        col: first.col,
        row: first.row,
        colSpan: first.colSpan,
        rowSpan: first.rowSpan,
      ),
      ...layout.placements.skip(1),
    ],
  );
}

void _background(WidgetTester tester) {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void _foreground(WidgetTester tester) {
  [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void main() {
  group('LineUnreadScheduler', () {
    testWidgets('connects when mounted in the foreground', (tester) async {
      final s = await _pump(tester);
      expect(s.bridge.connects.single.chatIds, ['a']);
    });

    testWidgets('lets go in the background and connects again on return', (
      tester,
    ) async {
      final s = await _pump(tester);
      _background(tester);
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 1);
      _foreground(tester);
      await tester.pumpAndSettle();
      expect(s.bridge.connects, hasLength(2));
    });

    testWidgets('a system dialog (inactive) is not leaving the app', (
      tester,
    ) async {
      final s = await _pump(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 0);
      expect(s.bridge.connects, hasLength(1));
    });

    testWidgets('connects nothing when no conversation is chosen', (
      tester,
    ) async {
      final s = await _pump(tester, withChat: false);
      expect(s.bridge.connects, isEmpty);
    });

    testWidgets('lets go when the app root goes away', (tester) async {
      final s = await _pump(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 1);
    });
  });

  group('follows whether the panel is on a layout', () {
    // Only the scheduler is mounted: no panel widget listens to the
    // controller, which is the situation after the last panel is removed.
    testWidgets('no panel, no connection; adding one connects, removing the '
        'last one lets go', (tester) async {
      final s = await _pump(tester, placed: false);
      expect(s.bridge.connects, isEmpty);
      final layouts = s.container.read(panelLayoutsControllerProvider.notifier);

      await layouts.setLayout(
        PanelOrientation.portrait,
        _withLinePanel(defaultPortraitLayout),
      );
      await tester.pumpAndSettle();
      expect(s.bridge.connects.single.chatIds, ['a']);
      expect(s.bridge.disconnects, 0);

      await layouts.setLayout(
        PanelOrientation.portrait,
        defaultPortraitLayout,
      );
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 1);
    });

    testWidgets('a panel on the landscape layout alone is enough', (
      tester,
    ) async {
      final s = await _pump(tester, placed: false);
      await s.container
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(
            PanelOrientation.landscape,
            _withLinePanel(defaultLandscapeLayout),
          );
      await tester.pumpAndSettle();
      expect(s.bridge.connects.single.chatIds, ['a']);
    });

    testWidgets('a panel that is already there connects at start', (
      tester,
    ) async {
      final s = await _pump(
        tester,
        placed: false,
        layouts: PanelLayouts(
          portrait: _withLinePanel(defaultPortraitLayout),
          landscape: defaultLandscapeLayout,
        ),
      );
      expect(s.bridge.connects.single.chatIds, ['a']);
    });
  });
}
