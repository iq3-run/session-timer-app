import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_names.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_sheet.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

Future<({ProviderContainer container, FakeLineUnreadBridge bridge})> _pump(
  WidgetTester tester, {
  List<String> chats = const [],
  bool includeBody = false,
  Size size = const Size(400, 800),
  FakeLineUnreadBridge? bridge,
}) async {
  SharedPreferences.setMockInitialValues({
    lineUnreadSettingsJsonKey: jsonEncode({
      'chatIds': chats,
      'includeBody': includeBody,
    }),
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = bridge ?? FakeLineUnreadBridge();
  final container = ProviderContainer(
    overrides: [lineUnreadBridgeProvider.overrideWithValue(fake)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const Key('open'),
              onPressed: () => showPanelSettings(
                context,
                const PanelPlacement(
                  id: 1,
                  kind: PanelKind.lineUnread,
                  col: 0,
                  row: 0,
                  colSpan: 1,
                  rowSpan: 1,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
  return (container: container, bridge: fake);
}

LineUnreadSettings _settings(ProviderContainer c) =>
    c.read(lineUnreadSettingsControllerProvider).value!;

void main() {
  testWidgets('opens from the panel gear (lineUnread has settings)', (
    tester,
  ) async {
    expect(PanelKind.lineUnread.hasSettings, isTrue);
    await _pump(tester);
    expect(find.byType(LineUnreadSettingsSheet), findsOneWidget);
    expect(find.byKey(const Key('lineUnreadNoChats')), findsOneWidget);
  });

  testWidgets('lists the watched conversations and removes one', (
    tester,
  ) async {
    final s = await _pump(tester, chats: ['a', 'b']);
    s.container.read(lineUnreadNamesProvider.notifier).learn('a', 'グループA');
    await tester.pumpAndSettle();
    expect(find.text('グループA'), findsOneWidget);
    // No name known: a stand-in made of the id's end, never the id itself.
    expect(find.text('会話 …b'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lineUnreadRemove_a')));
    await tester.pumpAndSettle();
    expect(_settings(s.container).chatIds, ['b']);
    expect(find.byKey(const Key('lineUnreadWatched_a')), findsNothing);
  });

  testWidgets('the body switch is off by default and is saved', (tester) async {
    final s = await _pump(tester);
    final tile = find.byKey(const Key('lineUnreadIncludeBody'));
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(_settings(s.container).includeBody, isTrue);
  });

  testWidgets('the display choices show only while the body is on', (
    tester,
  ) async {
    final off = await _pump(tester);
    expect(find.byKey(const Key('lineUnreadBodyScope')), findsNothing);
    expect(find.byKey(const Key('lineUnreadLongText')), findsNothing);

    await tester.tap(find.byKey(const Key('lineUnreadIncludeBody')));
    await tester.pumpAndSettle();
    expect(_settings(off.container).includeBody, isTrue);
    expect(find.byKey(const Key('lineUnreadBodyScope')), findsOneWidget);
    expect(find.byKey(const Key('lineUnreadLongText')), findsOneWidget);
  });

  testWidgets('the display choices are saved', (tester) async {
    final s = await _pump(tester, includeBody: true);
    expect(_settings(s.container).bodyScope, LineBodyScope.latest);

    await tester.tap(find.text('すべて（新しい順）'));
    await tester.pumpAndSettle();
    expect(_settings(s.container).bodyScope, LineBodyScope.all);

    await tester.tap(find.text('すべて出す'));
    await tester.pumpAndSettle();
    expect(_settings(s.container).longText, LineLongText.full);

    await tester.tap(find.text('最新だけ'));
    await tester.pumpAndSettle();
    expect(_settings(s.container).bodyScope, LineBodyScope.latest);
  });

  testWidgets('adding picks from what the add-on has seen', (tester) async {
    final bridge = FakeLineUnreadBridge()
      ..candidates = const [
        LineCandidate(chatId: 'a', title: 'グループA', count: 2),
        LineCandidate(chatId: 'b', title: 'グループB'),
      ];
    final s = await _pump(tester, chats: ['a'], bridge: bridge);

    await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
    await tester.pumpAndSettle();
    // Already watched: not offered again.
    expect(find.byKey(const Key('lineUnreadCandidate_a')), findsNothing);
    expect(find.byKey(const Key('lineUnreadCandidate_b')), findsOneWidget);

    await tester.tap(find.byKey(const Key('lineUnreadCandidate_b')));
    await tester.pumpAndSettle();
    expect(_settings(s.container).chatIds, ['a', 'b']);
    // The name is kept in memory for the panel, and only there.
    expect(s.container.read(lineUnreadNamesProvider)['b'], 'グループB');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(lineUnreadSettingsJsonKey),
      isNot(contains('グループB')),
    );
    expect(find.text('グループB'), findsOneWidget);
  });

  testWidgets('the add button is off at the limit', (tester) async {
    await _pump(tester, chats: ['a', 'b', 'c']);
    final button = tester.widget<OutlinedButton>(
      find.byKey(const Key('lineUnreadAddButton')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('says so when nothing has been seen yet', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lineUnreadCandidatesEmpty')), findsOneWidget);
  });

  testWidgets('says so when everything seen is already watched', (
    tester,
  ) async {
    final bridge = FakeLineUnreadBridge()
      ..candidates = const [LineCandidate(chatId: 'a', title: 'A')];
    await _pump(tester, chats: ['a'], bridge: bridge);
    await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
    await tester.pumpAndSettle();
    expect(find.text('追加できる会話がありません'), findsOneWidget);
  });

  testWidgets('cancelling the picker changes nothing', (tester) async {
    final bridge = FakeLineUnreadBridge()
      ..candidates = const [LineCandidate(chatId: 'b', title: 'B')];
    final s = await _pump(tester, bridge: bridge);
    await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lineUnreadCandidatesCancel')));
    await tester.pumpAndSettle();
    expect(_settings(s.container).chatIds, isEmpty);
  });

  group('when the add-on cannot be asked', () {
    for (final entry in {
      'addonNotInstalled': 'LINE 未読アドオンが入っていません',
      'accessNotGranted': 'アドオンを開いて、通知へのアクセスを許可してください',
      'incompatible': 'アドオンのバージョンが合いません。アドオンを更新してください',
      'timeout': 'アドオンから返事がありません',
      'unreachable': 'アドオンにつながりませんでした',
    }.entries) {
      testWidgets('${entry.key} is explained', (tester) async {
        final bridge = FakeLineUnreadBridge()
          ..candidatesError = PlatformException(code: entry.key);
        await _pump(tester, bridge: bridge);
        await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
        expect(find.byKey(const Key('lineUnreadCandidatesRetry')), findsOne);
      });
    }

    testWidgets('an error that is not a platform one still gets a message', (
      tester,
    ) async {
      final bridge = FakeLineUnreadBridge()
        ..candidatesError = Exception('boom');
      await _pump(tester, bridge: bridge);
      await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
      await tester.pumpAndSettle();
      expect(find.text('アドオンにつながりませんでした'), findsOneWidget);
    });

    testWidgets('trying again asks the add-on again', (tester) async {
      final bridge = FakeLineUnreadBridge()
        ..candidatesError = PlatformException(code: 'timeout');
      await _pump(tester, bridge: bridge);
      await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lineUnreadCandidatesError')), findsOne);

      bridge
        ..candidatesError = null
        ..candidates = const [LineCandidate(chatId: 'b', title: 'B')];
      await tester.tap(find.byKey(const Key('lineUnreadCandidatesRetry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lineUnreadCandidate_b')), findsOneWidget);
    });
  });

  testWidgets('fits a short landscape screen', (tester) async {
    final bridge = FakeLineUnreadBridge()
      ..candidates = [
        for (var i = 0; i < 6; i++)
          LineCandidate(chatId: 'c$i', title: '長い名前のグループ' * 5),
      ];
    await _pump(
      tester,
      chats: ['a', 'b'],
      size: const Size(800, 360),
      bridge: bridge,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('lineUnreadAddButton')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lineUnreadCandidate_c0')), findsOneWidget);
  });

  test('conversation labels', () {
    expect(lineUnreadChatLabel('abcdef', title: 'T'), 'T');
    expect(lineUnreadChatLabel('abcdef'), '会話 …cdef');
    expect(lineUnreadChatLabel('ab'), '会話 …ab');
    expect(lineUnreadChatLabel('abcdef', title: ''), '会話 …cdef');
  });

  test('names are only learned when there is something to learn', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final names = c.read(lineUnreadNamesProvider.notifier)
      ..learn('a', null)
      ..learn('a', '')
      ..learnRows(const [LineUnreadRow(chatId: 'b')]);
    expect(c.read(lineUnreadNamesProvider), isEmpty);
    names
      ..learn('a', 'A')
      ..learnRows(const [LineUnreadRow(chatId: 'b', title: 'B')]);
    expect(c.read(lineUnreadNamesProvider), {'a': 'A', 'b': 'B'});
  });
}
