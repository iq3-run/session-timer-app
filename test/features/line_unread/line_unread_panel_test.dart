import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_panel.dart';
import 'package:session_timer/features/line_unread/line_unread_placement.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

Future<FakeLineUnreadBridge> _pump(
  WidgetTester tester, {
  List<String> chats = const [],
  bool includeBody = false,
  String bodyScope = 'latest',
  String longText = 'truncate',
  bool supported = true,
  double width = 350,
  // The real panel sits in a scrolling cell (see PanelStack).
  bool scroll = false,
}) async {
  SharedPreferences.setMockInitialValues({
    lineUnreadSettingsJsonKey: jsonEncode({
      'chatIds': chats,
      'includeBody': includeBody,
      'bodyScope': bodyScope,
      'longText': longText,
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
            child: SizedBox(
              width: width,
              child: scroll
                  ? const SingleChildScrollView(child: LineUnreadPanel())
                  : const LineUnreadPanel(),
            ),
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

  group('messages', () {
    const three = LineUnreadSnapshot(LineUnreadStatus.ready, [
      LineUnreadRow(
        chatId: 'a',
        title: 'A',
        count: 3,
        messages: [
          LineMessage(sender: 'x', text: 'first'),
          LineMessage(sender: 'y', text: 'second'),
          LineMessage(sender: 'z', text: 'third'),
        ],
      ),
    ]);

    testWidgets('latest only: just the newest message', (tester) async {
      final bridge = await _pump(tester, chats: ['a'], includeBody: true);
      await _push(tester, bridge, three);
      expect(find.text('z: third'), findsOneWidget);
      expect(find.text('y: second'), findsNothing);
      expect(find.text('x: first'), findsNothing);
    });

    testWidgets('all: every message, newest first', (tester) async {
      final bridge = await _pump(
        tester,
        chats: ['a'],
        includeBody: true,
        bodyScope: 'all',
      );
      await _push(tester, bridge, three);
      final order = [
        for (final key in [
          'lineUnreadBody_a',
          'lineUnreadBody_a_1',
          'lineUnreadBody_a_2',
        ])
          tester.widget<Text>(find.byKey(Key(key))).data,
      ];
      expect(order, ['z: third', 'y: second', 'x: first']);
    });

    testWidgets('all, with the body off, shows nothing', (tester) async {
      final bridge = await _pump(tester, chats: ['a'], bodyScope: 'all');
      await _push(tester, bridge, three);
      expect(find.textContaining('third'), findsNothing);
    });

    testWidgets('a row with only the latest sender and text still shows', (
      tester,
    ) async {
      final bridge = await _pump(
        tester,
        chats: ['a'],
        includeBody: true,
        bodyScope: 'all',
      );
      await _push(
        tester,
        bridge,
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(
            chatId: 'a',
            count: 1,
            latestSender: 's',
            latestText: 't',
          ),
        ]),
      );
      expect(find.text('s: t'), findsOneWidget);
    });

    final longMessage = 'とても長いメッセージ' * 30;
    LineUnreadSnapshot withLong() => LineUnreadSnapshot(
      LineUnreadStatus.ready,
      [
        LineUnreadRow(
          chatId: 'a',
          title: 'A',
          count: 1,
          messages: [LineMessage(sender: 'x', text: longMessage)],
        ),
      ],
    );

    testWidgets('a long text is cut to one line by default', (tester) async {
      final bridge = await _pump(tester, chats: ['a'], includeBody: true);
      await _push(tester, bridge, withLong());
      final text = tester.widget<Text>(
        find.byKey(const Key('lineUnreadBody_a')),
      );
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(
        tester.getSize(find.byKey(const Key('lineUnreadBody_a'))).height,
        lessThan(30),
      );
    });

    testWidgets('a long text is shown whole when asked', (tester) async {
      final bridge = await _pump(
        tester,
        chats: ['a'],
        includeBody: true,
        longText: 'full',
      );
      await _push(tester, bridge, withLong());
      final text = tester.widget<Text>(
        find.byKey(const Key('lineUnreadBody_a')),
      );
      expect(text.maxLines, isNull);
      // Many lines tall, and no overflow error.
      expect(
        tester.getSize(find.byKey(const Key('lineUnreadBody_a'))).height,
        greaterThan(100),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('all messages in full fit a narrow panel without overflow', (
      tester,
    ) async {
      final bridge = await _pump(
        tester,
        chats: ['a'],
        includeBody: true,
        bodyScope: 'all',
        longText: 'full',
        width: 220,
        scroll: true,
      );
      await _push(
        tester,
        bridge,
        LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(
            chatId: 'a',
            title: 'A',
            count: 20,
            messages: [
              for (var i = 0; i < 20; i++)
                LineMessage(sender: '送信者$i', text: 'とても長い文' * 40),
            ],
          ),
        ]),
      );
      expect(tester.takeException(), isNull);
      // The last of the twenty is there, below the fold: scrolling reaches it.
      final last = find.byKey(const Key('lineUnreadBody_a_19'));
      await tester.scrollUntilVisible(last, 300);
      expect(last, findsOneWidget);
    });

    testWidgets('lineUnreadBodyLines picks by scope', (tester) async {
      const row = LineUnreadRow(
        chatId: 'a',
        messages: [
          LineMessage(text: '1'),
          LineMessage(text: '2'),
        ],
      );
      expect(
        lineUnreadBodyLines(row, const LineUnreadSettings(includeBody: true)),
        ['2'],
      );
      expect(
        lineUnreadBodyLines(
          row,
          const LineUnreadSettings(
            includeBody: true,
            bodyScope: LineBodyScope.all,
          ),
        ),
        ['2', '1'],
      );
      expect(lineUnreadBodyLines(null, const LineUnreadSettings()), isEmpty);
    });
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

  group('tapping a conversation', () {
    const ready = LineUnreadSnapshot(LineUnreadStatus.ready, [
      LineUnreadRow(chatId: 'a', title: 'グループA', count: 3),
      LineUnreadRow(chatId: 'b', title: 'グループB', count: 1),
    ]);

    testWidgets('opens that conversation in LINE', (tester) async {
      final bridge = await _pump(tester, chats: ['a', 'b']);
      await _push(tester, bridge, ready);
      await tester.tap(find.byKey(const Key('lineUnreadRow_b')));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['b']);
      // Opening LINE is what takes the conversation as read.
      expect(bridge.markedRead, ['b']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a conversation with nothing unread opens too', (
      tester,
    ) async {
      final bridge = await _pump(tester, chats: ['a']);
      await _push(
        tester,
        bridge,
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(chatId: 'a', title: 'グループA'),
        ]),
      );
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['a']);
    });

    testWidgets('LINE itself opening is not an error', (tester) async {
      final bridge = await _pump(tester, chats: ['a'])
        ..openResult = LineOpenResult.app;
      await _push(tester, bridge, ready);
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['a']);
      expect(bridge.markedRead, ['a']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says so when nothing could be opened', (tester) async {
      final bridge = await _pump(tester, chats: ['a'])
        ..openResult = LineOpenResult.unavailable;
      await _push(tester, bridge, ready);
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pumpAndSettle();
      expect(find.text('LINE を開けませんでした'), findsOneWidget);
      // LINE was not opened, so nothing was read.
      expect(bridge.markedRead, isEmpty);
    });

    testWidgets('a long press takes it as read without opening LINE', (
      tester,
    ) async {
      final bridge = await _pump(tester, chats: ['a', 'b']);
      await _push(tester, bridge, ready);
      await tester.longPress(find.byKey(const Key('lineUnreadRow_b')));
      await tester.pump();
      expect(bridge.markedRead, ['b']);
      expect(bridge.opened, isEmpty);
      expect(find.text('既読にしました'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('a second tap while one is pending does not open twice', (
      tester,
    ) async {
      final bridge = await _pump(tester, chats: ['a']);
      final gate = Completer<void>();
      bridge.openGate = gate.future;
      await _push(tester, bridge, ready);
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pump();
      expect(bridge.opened, ['a']);
      gate.complete();
      await tester.pumpAndSettle();
      // Once it has finished, the next tap opens again.
      bridge.openGate = null;
      await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['a', 'a']);
    });

    testWidgets(
      'leaving before LINE answers shows nothing and does not throw',
      (
        tester,
      ) async {
        final bridge = await _pump(tester, chats: ['a'])
          ..openResult = LineOpenResult.unavailable;
        final gate = Completer<void>();
        bridge.openGate = gate.future;
        await _push(tester, bridge, ready);
        await tester.tap(find.byKey(const Key('lineUnreadRow_a')));
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        gate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the row is announced as a button that opens LINE', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final bridge = await _pump(tester, chats: ['a']);
      await _push(tester, bridge, ready);
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('グループA.*約 3 件', dotAll: true)),
      );
      expect(node.hint, 'LINE を開く。長押しで既読にする');
      expect(node.flagsCollection.isButton, isTrue);
      handle.dispose();
    });

    testWidgets('the status message is not tappable', (tester) async {
      final bridge = await _pump(tester, chats: ['a']);
      await _push(
        tester,
        bridge,
        const LineUnreadSnapshot(LineUnreadStatus.notConnected),
      );
      await tester.tap(find.byKey(const Key('lineUnreadStatusMessage')));
      await tester.pumpAndSettle();
      expect(bridge.opened, isEmpty);
    });

    testWidgets('a long, scrolling panel still opens from a message line', (
      tester,
    ) async {
      final bridge = await _pump(
        tester,
        chats: ['a'],
        includeBody: true,
        scroll: true,
      );
      await _push(
        tester,
        bridge,
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(
            chatId: 'a',
            title: 'グループA',
            count: 1,
            latestSender: '投稿者',
            latestText: 'メッセージ',
          ),
        ]),
      );
      await tester.tap(find.byKey(const Key('lineUnreadBody_a')));
      await tester.pumpAndSettle();
      expect(bridge.opened, ['a']);
    });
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
