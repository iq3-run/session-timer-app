import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_panel.dart';
import 'package:session_timer/features/line_unread/line_unread_placement.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

Future<FakeLineUnreadBridge> _pump(
  WidgetTester tester, {
  List<String> chats = const [],
  bool includeBody = false,
  bool supported = true,
  double width = 350,
}) async {
  SharedPreferences.setMockInitialValues({
    lineUnreadSettingsJsonKey: jsonEncode({
      'chatIds': chats,
      'includeBody': includeBody,
    }),
  });
  final bridge = FakeLineUnreadBridge(supported: supported);
  final container = ProviderContainer(
    overrides: [
      lineUnreadBridgeProvider.overrideWithValue(bridge),
      lineUnreadPanelPlacedProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  container.read(lineUnreadControllerProvider.notifier).activate();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: const LineUnreadPanel()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return bridge;
}

Future<void> _push(
  WidgetTester tester,
  FakeLineUnreadBridge bridge,
  LineUnreadSnapshot snapshot,
) async {
  bridge.push(snapshot);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('says to choose a conversation when none is chosen', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      find.text(lineUnreadStatusMessage(LineUnreadStatus.noTargets)),
      findsOneWidget,
    );
  });

  testWidgets('with a conversation chosen, it never says none is chosen', (
    tester,
  ) async {
    // Before the add-on has answered, the state is still the initial one.
    await _pump(tester, chats: ['a']);
    expect(find.text('つないでいます…'), findsOneWidget);
    expect(
      find.text(lineUnreadStatusMessage(LineUnreadStatus.noTargets)),
      findsNothing,
    );
  });

  testWidgets('a conversation and its count are read as one thing', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final bridge = await _pump(tester, chats: ['a']);
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(chatId: 'a', title: 'グループA', count: 3),
      ]),
    );
    expect(
      find.bySemanticsLabel(RegExp('グループA.*約 3 件', dotAll: true)),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('where the add-on cannot run, it says Android only', (
    tester,
  ) async {
    await _pump(tester, supported: false);
    expect(find.textContaining('Android'), findsOneWidget);
  });

  for (final status in [
    LineUnreadStatus.addonNotInstalled,
    LineUnreadStatus.notConnected,
    LineUnreadStatus.incompatible,
    LineUnreadStatus.accessNotGranted,
  ]) {
    testWidgets('explains the $status state', (tester) async {
      final bridge = await _pump(tester, chats: ['a']);
      await _push(tester, bridge, LineUnreadSnapshot(status));
      expect(find.byKey(const Key('lineUnreadStatusMessage')), findsOneWidget);
      expect(find.text(lineUnreadStatusMessage(status)), findsOneWidget);
      expect(find.byKey(const Key('lineUnreadRow_a')), findsNothing);
    });
  }

  testWidgets('shows a name and a count for each watched conversation', (
    tester,
  ) async {
    final bridge = await _pump(tester, chats: ['a', 'b', 'c']);
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(chatId: 'a', title: 'グループA', count: 3),
        LineUnreadRow(
          chatId: 'b',
          title: 'グループB',
          count: 2,
          countIsLowerBound: true,
        ),
      ]),
    );
    expect(find.text('グループA'), findsOneWidget);
    expect(find.text('約 3 件'), findsOneWidget);
    expect(find.text('グループB'), findsOneWidget);
    expect(find.text('2 件以上'), findsOneWidget);
    // Watched but not reported: no messages, and no name known yet.
    expect(find.text('会話 …c'), findsOneWidget);
    expect(find.text('なし'), findsOneWidget);
  });

  testWidgets('a zero count reads as none', (tester) async {
    final bridge = await _pump(tester, chats: ['a']);
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(chatId: 'a', title: 'A'),
      ]),
    );
    expect(find.text('なし'), findsOneWidget);
  });

  testWidgets('a name heard once is still shown when a later row has none', (
    tester,
  ) async {
    final bridge = await _pump(tester, chats: ['a']);
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(chatId: 'a', title: 'グループA', count: 1),
      ]),
    );
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(chatId: 'a', count: 2),
      ]),
    );
    expect(find.text('グループA'), findsOneWidget);
    expect(find.text('約 2 件'), findsOneWidget);
  });

  testWidgets('the latest message shows only when the body is on', (
    tester,
  ) async {
    const snapshot = LineUnreadSnapshot(LineUnreadStatus.ready, [
      LineUnreadRow(
        chatId: 'a',
        title: 'A',
        count: 1,
        latestSender: '投稿者',
        latestText: 'こんにちは',
      ),
    ]);
    final off = await _pump(tester, chats: ['a']);
    await _push(tester, off, snapshot);
    expect(find.byKey(const Key('lineUnreadBody_a')), findsNothing);
    expect(find.textContaining('こんにちは'), findsNothing);
  });

  testWidgets('with the body on, the sender and text are shown', (
    tester,
  ) async {
    final bridge = await _pump(tester, chats: ['a'], includeBody: true);
    await _push(
      tester,
      bridge,
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(
          chatId: 'a',
          title: 'A',
          count: 1,
          latestSender: '投稿者',
          latestText: 'こんにちは',
        ),
      ]),
    );
    expect(find.text('投稿者: こんにちは'), findsOneWidget);
  });

  testWidgets('long names and messages do not overflow a narrow panel', (
    tester,
  ) async {
    final bridge = await _pump(
      tester,
      chats: ['a', 'b', 'c'],
      includeBody: true,
      width: 220,
    );
    final long = 'とても長い名前' * 12;
    await _push(
      tester,
      bridge,
      LineUnreadSnapshot(LineUnreadStatus.ready, [
        for (final id in ['a', 'b', 'c'])
          LineUnreadRow(
            chatId: id,
            title: long,
            count: 123,
            countIsLowerBound: true,
            latestSender: long,
            latestText: long,
          ),
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('every state fits the design width', (tester) async {
    final bridge = await _pump(tester, chats: ['a']);
    for (final status in LineUnreadStatus.values) {
      await _push(tester, bridge, LineUnreadSnapshot(status));
      expect(tester.takeException(), isNull, reason: '$status');
    }
  });

  test('count text', () {
    expect(lineUnreadCountText(null), 'なし');
    expect(lineUnreadCountText(const LineUnreadRow(chatId: 'a')), 'なし');
    expect(
      lineUnreadCountText(const LineUnreadRow(chatId: 'a', count: 4)),
      '約 4 件',
    );
    expect(
      lineUnreadCountText(
        const LineUnreadRow(chatId: 'a', count: 4, countIsLowerBound: true),
      ),
      '4 件以上',
    );
  });
}
