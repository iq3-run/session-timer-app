import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_names.dart';
import 'package:session_timer/features/line_unread/line_unread_placement.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

const _a = 'a';
const _b = 'b';

LineUnreadSnapshot _ready(int count, {String chat = 'a'}) => LineUnreadSnapshot(
  LineUnreadStatus.ready,
  [LineUnreadRow(chatId: chat, count: count)],
);

Future<({ProviderContainer container, FakeLineUnreadBridge bridge})> _setup({
  FakeLineUnreadBridge? bridge,
  List<String> chats = const [],
  bool includeBody = false,
}) async {
  final fake = bridge ?? FakeLineUnreadBridge();
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    overrides: [
      lineUnreadBridgeProvider.overrideWithValue(fake),
      lineUnreadPanelPlacedProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  final settings = container.read(
    lineUnreadSettingsControllerProvider.notifier,
  );
  await container.read(lineUnreadSettingsControllerProvider.future);
  for (final chat in chats) {
    await settings.addChat(chat);
  }
  if (includeBody) await settings.setIncludeBody(includeBody: true);
  // Build the controller (it subscribes to the bridge).
  container.read(lineUnreadControllerProvider);
  return (container: container, bridge: fake);
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

LineUnreadController _controller(ProviderContainer c) =>
    c.read(lineUnreadControllerProvider.notifier);

LineUnreadSnapshot _state(ProviderContainer c) =>
    c.read(lineUnreadControllerProvider);

void main() {
  test(
    'where the add-on cannot run, the state says so and nothing connects',
    () async {
      final s = await _setup(
        bridge: FakeLineUnreadBridge(supported: false),
        chats: [_a],
      );
      expect(_state(s.container).status, LineUnreadStatus.unsupported);
      _controller(s.container).activate();
      await _settle();
      expect(s.bridge.connects, isEmpty);
      expect(_state(s.container).status, LineUnreadStatus.unsupported);
    },
  );

  test('with nothing chosen, nothing is connected', () async {
    final s = await _setup();
    _controller(s.container).activate();
    await _settle();
    expect(s.bridge.connects, isEmpty);
    expect(_state(s.container).status, LineUnreadStatus.noTargets);
  });

  test(
    'activating registers the chosen conversations and the body choice',
    () async {
      final s = await _setup(chats: [_a, _b], includeBody: true);
      _controller(s.container).activate();
      await _settle();
      expect(s.bridge.connects, hasLength(1));
      expect(s.bridge.connects.single.chatIds, ['a', 'b']);
      expect(s.bridge.connects.single.includeBody, isTrue);
    },
  );

  test('the add-on is asked for one message, or for all it kept', () async {
    final s = await _setup(chats: [_a], includeBody: true);
    _controller(s.container).activate();
    await _settle();
    expect(s.bridge.messageLimits, [1]);

    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .setBodyScope(LineBodyScope.all);
    await _settle();
    expect(s.bridge.messageLimits, [1, maxLineUnreadMessages]);

    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .setBodyScope(LineBodyScope.latest);
    await _settle();
    expect(s.bridge.messageLimits.last, 1);
  });

  test('snapshots from the add-on become the state', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container).activate();
    await _settle();
    s.bridge.push(_ready(2));
    await _settle();
    expect(_state(s.container).rowFor('a')!.count, 2);
    s.bridge.push(_ready(5));
    await _settle();
    expect(_state(s.container).rowFor('a')!.count, 5);
    s.bridge.push(const LineUnreadSnapshot(LineUnreadStatus.accessNotGranted));
    await _settle();
    expect(_state(s.container).status, LineUnreadStatus.accessNotGranted);
  });

  test(
    'a snapshot while not active, or with nothing chosen, is ignored',
    () async {
      final s = await _setup(chats: [_a]);
      s.bridge.push(_ready(9));
      await _settle();
      expect(_state(s.container).rowFor('a'), isNull);

      final empty = await _setup();
      _controller(empty.container).activate();
      await _settle();
      empty.bridge.push(_ready(9));
      await _settle();
      expect(_state(empty.container).status, LineUnreadStatus.noTargets);
    },
  );

  test('changing the choice while active registers again', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container).activate();
    await _settle();
    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .addChat(_b);
    await _settle();
    expect(s.bridge.connects.map((c) => c.chatIds), [
      ['a'],
      ['a', 'b'],
    ]);
    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .setIncludeBody(includeBody: true);
    await _settle();
    expect(s.bridge.connects.last.includeBody, isTrue);
  });

  test('changing the choice while not active does not connect', () async {
    final s = await _setup(chats: [_a]);
    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .addChat(_b);
    await _settle();
    expect(s.bridge.connects, isEmpty);
  });

  test(
    'removing the last conversation disconnects and says no targets',
    () async {
      final s = await _setup(chats: [_a]);
      _controller(s.container).activate();
      await _settle();
      s.bridge.push(_ready(3));
      await _settle();
      await s.container
          .read(lineUnreadSettingsControllerProvider.notifier)
          .removeChat('a');
      await _settle();
      expect(s.bridge.disconnects, 1);
      expect(_state(s.container).status, LineUnreadStatus.noTargets);
      expect(_state(s.container).rows, isEmpty);
    },
  );

  test('deactivating disconnects and later snapshots are ignored', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container).activate();
    await _settle();
    s.bridge.push(_ready(2));
    await _settle();
    _controller(s.container).deactivate();
    await _settle();
    expect(s.bridge.disconnects, 1);
    s.bridge.push(_ready(7));
    await _settle();
    // The last counts stay until the next activation replaces them.
    expect(_state(s.container).rowFor('a')!.count, 2);
  });

  test('activating again after deactivating connects again', () async {
    final s = await _setup(chats: [_a]);
    final c = _controller(s.container)..activate();
    await _settle();
    c.deactivate();
    await _settle();
    c.activate();
    await _settle();
    expect(s.bridge.connects, hasLength(2));
  });

  test('deactivating without activating does nothing', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container).deactivate();
    await _settle();
    expect(s.bridge.disconnects, 0);
  });

  test('a failed connect is shown as not connected', () async {
    final fake = FakeLineUnreadBridge()..connectError = Exception('refused');
    final s = await _setup(bridge: fake, chats: [_a]);
    _controller(s.container).activate();
    await _settle();
    expect(_state(s.container).status, LineUnreadStatus.notConnected);
  });

  test('a stream error is shown as not connected', () async {
    final bridge = FakeLineUnreadBridge();
    final s = await _setup(bridge: bridge, chats: [_a]);
    _controller(s.container).activate();
    await _settle();
    bridge.pushError(Exception('boom'));
    await _settle();
    expect(_state(s.container).status, LineUnreadStatus.notConnected);
  });

  test('connect and disconnect run in the order they were asked', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container)
      ..activate()
      ..deactivate()
      ..activate();
    await _settle();
    await _settle();
    expect(s.bridge.order, ['connect', 'disconnect', 'connect']);
  });

  test('a task that fails with an Error does not stop the next one', () async {
    final fake = FakeLineUnreadBridge()..connectError = StateError('bug');
    final s = await _setup(bridge: fake, chats: [_a]);
    final c = _controller(s.container)..activate();
    await _settle();
    fake.connectError = null;
    c
      ..deactivate()
      ..activate();
    await _settle();
    await _settle();
    expect(fake.connects, hasLength(2));
    expect(fake.order.last, 'connect');
  });

  test('activating twice connects once', () async {
    final s = await _setup(chats: [_a]);
    _controller(s.container)
      ..activate()
      ..activate();
    await _settle();
    expect(s.bridge.connects, hasLength(1));
  });

  test(
    'activating before the settings are loaded connects once they are',
    () async {
      SharedPreferences.setMockInitialValues({
        lineUnreadSettingsJsonKey: jsonEncode({
          'chatIds': ['a'],
        }),
      });
      final fake = FakeLineUnreadBridge();
      final container = ProviderContainer(
        overrides: [
          lineUnreadBridgeProvider.overrideWithValue(fake),
          lineUnreadPanelPlacedProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      // Nothing has loaded the settings yet.
      _controller(container).activate();
      await container.read(lineUnreadSettingsControllerProvider.future);
      await _settle();
      await _settle();
      expect(fake.connects.single.chatIds, ['a']);
    },
  );

  test('switching the body off drops the text already received', () async {
    final s = await _setup(chats: [_a], includeBody: true);
    _controller(s.container).activate();
    await _settle();
    s.bridge.push(
      const LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(
          chatId: 'a',
          count: 2,
          latestSender: '送信者',
          latestText: '本文',
        ),
      ]),
    );
    await _settle();
    expect(_state(s.container).rowFor('a')!.latestText, '本文');
    await s.container
        .read(lineUnreadSettingsControllerProvider.notifier)
        .setIncludeBody(includeBody: false);
    await _settle();
    final row = _state(s.container).rowFor('a')!;
    expect(row.count, 2);
    expect(row.latestText, isNull);
    expect(row.latestSender, isNull);
  });

  test(
    'nothing connects, or touches the state, after the provider is disposed',
    () async {
      final s = await _setup(chats: [_a]);
      _controller(s.container).activate();
      s.container.dispose();
      await _settle();
      await _settle();
      expect(s.bridge.order.last, 'disconnect');
      // A snapshot arriving now must not throw.
      s.bridge.push(_ready(1));
      await _settle();
    },
  );

  test('candidates come from the add-on', () async {
    final fake = FakeLineUnreadBridge()
      ..candidates = const [LineCandidate(chatId: 'x', title: 'X', count: 1)];
    final s = await _setup(bridge: fake);
    // The provider disposes itself when unwatched, so keep it listened to.
    final keep = s.container.listen(lineUnreadCandidatesProvider, (_, _) {});
    addTearDown(keep.close);
    final list = await s.container.read(lineUnreadCandidatesProvider.future);
    expect(list.single.chatId, 'x');
  });

  test(
    'an unreachable add-on is an error for the reader of candidates',
    () async {
      final fake = FakeLineUnreadBridge()
        ..candidatesError = Exception('unreachable');
      final s = await _setup(bridge: fake);
      final keep = s.container.listen(lineUnreadCandidatesProvider, (_, _) {});
      addTearDown(keep.close);
      await expectLater(
        s.container.read(lineUnreadCandidatesProvider.future),
        throwsException,
      );
    },
  );

  test(
    'a snapshot that still has text is stripped when the body is off',
    () async {
      final s = await _setup(chats: [_a]);
      _controller(s.container).activate();
      await _settle();
      s.bridge.push(
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(chatId: 'a', count: 1, latestText: '遅れて届いた本文'),
        ]),
      );
      await _settle();
      expect(_state(s.container).rowFor('a')!.latestText, isNull);
      expect(_state(s.container).rowFor('a')!.count, 1);
    },
  );

  test('coming back to the app tries a broken link again', () async {
    final fake = FakeLineUnreadBridge()..connectError = Exception('refused');
    final s = await _setup(bridge: fake, chats: [_a]);
    final c = _controller(s.container)..activate();
    await _settle();
    expect(_state(s.container).status, LineUnreadStatus.notConnected);
    fake.connectError = null;
    // Still active (e.g. back from a dialog): a broken link is retried.
    c.activate();
    await _settle();
    expect(fake.connects, hasLength(2));
  });

  test('coming back to a working link does not register again', () async {
    final s = await _setup(chats: [_a]);
    final c = _controller(s.container)..activate();
    await _settle();
    s.bridge.push(_ready(1));
    await _settle();
    c.activate();
    await _settle();
    expect(s.bridge.connects, hasLength(1));
  });

  group('only while the app is in the foreground', () {
    test(
      'nothing connects before the app comes to the foreground',
      () async {
        final s = await _setup(chats: [_a]);
        await _settle();
        expect(s.bridge.connects, isEmpty);
      },
    );
  });

  group('names', () {
    test("a watched conversation's title is remembered in memory", () async {
      final s = await _setup(chats: [_a]);
      _controller(s.container).activate();
      await _settle();
      s.bridge.push(
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(chatId: 'a', title: 'Group A', count: 1),
        ]),
      );
      await _settle();
      expect(s.container.read(lineUnreadNamesProvider), {'a': 'Group A'});
    });

    test('a name is never written to storage', () async {
      final s = await _setup(chats: [_a]);
      _controller(s.container).activate();
      await _settle();
      s.bridge.push(
        const LineUnreadSnapshot(LineUnreadStatus.ready, [
          LineUnreadRow(chatId: 'a', title: 'Group A', count: 1),
        ]),
      );
      await _settle();
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect(prefs.get(key).toString(), isNot(contains('Group A')));
      }
    });
  });
}
