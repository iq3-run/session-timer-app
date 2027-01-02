import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_transfer_dialogs.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/timing.dart';

String? _clipboard;

void _mockClipboard(WidgetTester tester) {
  _clipboard = null;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        _clipboard = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': _clipboard};
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<void> _open(
  WidgetTester tester,
  Widget dialog, {
  Size size = const Size(800, 1200),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(home: Scaffold(body: dialog)),
    ),
  );
  await tester.pumpAndSettle();
}

String _previewText(WidgetTester tester) => tester
    .widget<SelectableText>(
      find.descendant(
        of: find.byKey(const Key('exportPreview')),
        matching: find.byType(SelectableText),
      ),
    )
    .data!;

void main() {
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'keep_screen_on': false,
      'time_targets_json': '[{"epochMs":4102444800000,"title":"本番"}]',
    }),
  );

  group('ExportSettingsDialog', () {
    testWidgets('holds both groups at first', (tester) async {
      await _open(tester, const ExportSettingsDialog());

      final text = _previewText(tester);
      expect(text, contains('"settings"'));
      expect(text, contains('"data"'));
    });

    testWidgets('can write the data alone', (tester) async {
      _mockClipboard(tester);
      await _open(tester, const ExportSettingsDialog());

      await tester.tap(find.byKey(const Key('exportGroup_settings')));
      await tester.pumpAndSettle();

      final text = _previewText(tester);
      expect(text, isNot(contains('"settings"')));
      expect(text, contains('"data"'));
      expect(text, contains('本番'));

      await tester.tap(find.byKey(const Key('exportCopyButton')));
      await tester.pumpAndSettle();
      expect(_clipboard, text);
      expect(find.byKey(const Key('exportCopied')), findsOneWidget);
    });

    testWidgets('can write the settings alone', (tester) async {
      await _open(tester, const ExportSettingsDialog());

      await tester.tap(find.byKey(const Key('exportGroup_data')));
      await tester.pumpAndSettle();

      final text = _previewText(tester);
      expect(text, contains('"settings"'));
      expect(text, isNot(contains('"data"')));
      expect(text, isNot(contains('本番')));
    });

    testWidgets('asks for a choice when both are off', (tester) async {
      await _open(tester, const ExportSettingsDialog());

      await tester.tap(find.byKey(const Key('exportGroup_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exportGroup_data')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('exportNothingSelected')), findsOneWidget);
      expect(find.byKey(const Key('exportPreview')), findsNothing);
      final copy = tester.widget<FilledButton>(
        find.byKey(const Key('exportCopyButton')),
      );
      expect(copy.onPressed, isNull);
    });

    testWidgets('fits a short landscape screen', (tester) async {
      await _open(
        tester,
        const ExportSettingsDialog(),
        size: const Size(640, 320),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('ImportSettingsDialog', () {
    testWidgets('previews, then applies a data-only bundle', (tester) async {
      _mockClipboard(tester);
      await _open(tester, const ImportSettingsDialog());

      await tester.enterText(
        find.byKey(const Key('importTextField')),
        '{"app":"session-timer","format":1,"data":{"time_targets_json":[]}}',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('importCheckButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('importGroup_data')), findsOneWidget);
      expect(find.byKey(const Key('importGroup_settings')), findsNothing);

      await tester.tap(find.byKey(const Key('importApplyButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('importDone')), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      // The data was replaced; the settings, not in the bundle, stay.
      expect(prefs.getString('time_targets_json'), '[]');
      expect(prefs.getBool('keep_screen_on'), isFalse);
    });

    testWidgets('says which running timers the layout stops, and stops them', (
      tester,
    ) async {
      final running = TimerState(
        targetEpochMs: DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      );
      const timer2 = PanelPlacement(
        id: 1,
        kind: PanelKind.timer,
        col: 0,
        row: 0,
        colSpan: 1,
        rowSpan: 1,
        number: 2,
      );
      const layout = PanelLayout(columns: 1, rows: 1, placements: [timer2]);
      SharedPreferences.setMockInitialValues({
        ...timingPrefs(others: {1: running, 2: running}),
        timerNamesJsonKey: '{"2":"休憩"}',
        panelLayoutsJsonKey: jsonEncode({
          'version': panelLayoutsVersion,
          'portrait': layout.toJson(),
          'landscape': layout.toJson(),
        }),
      });
      await _open(tester, const ImportSettingsDialog());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ImportSettingsDialog)),
      );
      await container.read(panelLayoutsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);

      await tester.enterText(
        find.byKey(const Key('importTextField')),
        '{"app":"session-timer","format":1,"settings":{},"data":{}}',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('importCheckButton')));
      await tester.pumpAndSettle();
      final note = find.byKey(const Key('importStopsTimersNote'));
      expect(tester.widget<Text>(note).data, contains('「休憩」'));

      // Without the settings the layout stays, and so does the timer.
      await tester.tap(find.byKey(const Key('importGroup_settings')));
      await tester.pumpAndSettle();
      expect(note, findsNothing);
      await tester.tap(find.byKey(const Key('importGroup_settings')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('importApplyButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('importDone')), findsOneWidget);
      final state = container.read(timingControllerProvider).value!.state;
      expect(state.timer(2).isSet, isFalse);
      // It had no panel before either, so the import did not take it away.
      expect(state.timer(1).isSet, isTrue);
    });

    testWidgets('refuses text that is not a bundle', (tester) async {
      await _open(tester, const ImportSettingsDialog());

      await tester.enterText(
        find.byKey(const Key('importTextField')),
        'こんにちは',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('importCheckButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('importError')), findsOneWidget);
      expect(find.byKey(const Key('importApplyButton')), findsNothing);
    });

    testWidgets('fits a short landscape screen after a preview', (
      tester,
    ) async {
      await _open(
        tester,
        const ImportSettingsDialog(),
        size: const Size(640, 320),
      );
      await tester.enterText(
        find.byKey(const Key('importTextField')),
        '{"app":"session-timer","format":1,"settings":{},"data":{}}',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('importCheckButton')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
