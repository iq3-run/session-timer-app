import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const method = MethodChannel(lineUnreadMethodChannelName);
  const events = EventChannel(lineUnreadEventChannelName);

  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(method, null)
        ..setMockStreamHandler(events, null);
    });
  });

  void answer(Object? Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      return handler(call);
    });
  }

  test('connect sends the conversations and the body choice', () async {
    answer((_) => null);
    await MethodChannelLineUnreadBridge().connect(
      chatIds: ['a', 'b'],
      includeBody: true,
    );
    expect(calls.single.method, 'connect');
    expect(calls.single.arguments, {
      'chatIds': ['a', 'b'],
      'includeBody': true,
      'messageLimit': 1,
    });
  });

  test('connect sends how many messages to ask for', () async {
    answer((_) => null);
    await MethodChannelLineUnreadBridge().connect(
      chatIds: ['a'],
      includeBody: true,
      messageLimit: 20,
    );
    expect(calls.single.arguments, containsPair('messageLimit', 20));
  });

  test('disconnect and isAddonInstalled call through', () async {
    answer((call) => call.method == 'isAddonInstalled' ? true : null);
    final bridge = MethodChannelLineUnreadBridge();
    expect(await bridge.isAddonInstalled(), isTrue);
    await bridge.disconnect();
    expect(calls.map((c) => c.method), ['isAddonInstalled', 'disconnect']);
  });

  test('a missing answer for isAddonInstalled means not installed', () async {
    answer((_) => null);
    expect(await MethodChannelLineUnreadBridge().isAddonInstalled(), isFalse);
  });

  test('listCandidates decodes the list and drops bad entries', () async {
    answer(
      (_) => [
        {'chatId': 'a', 'title': 'A', 'count': 2},
        'junk',
        {'title': 'no id'},
        {'chatId': 'b'},
      ],
    );
    final list = await MethodChannelLineUnreadBridge().listCandidates();
    expect(list.map((c) => c.chatId), ['a', 'b']);
    expect(list.first.title, 'A');
    expect(list.first.count, 2);
  });

  test('listCandidates passes a platform error on', () async {
    answer((_) => throw PlatformException(code: 'unreachable'));
    await expectLater(
      MethodChannelLineUnreadBridge().listCandidates(),
      throwsA(isA<PlatformException>()),
    );
  });

  test('openChat sends the chat id and decodes the answer', () async {
    Object? sent;
    for (final (raw, expected) in [
      ('chat', LineOpenResult.chat),
      ('app', LineOpenResult.app),
      ('unavailable', LineOpenResult.unavailable),
      ('something new', LineOpenResult.unavailable),
    ]) {
      answer((call) {
        expect(call.method, 'openChat');
        sent = call.arguments;
        return raw;
      });
      expect(await MethodChannelLineUnreadBridge().openChat('c1'), expected);
      expect(sent, {'chatId': 'c1'});
    }
  });

  test('openChat never throws: a failure is "unavailable"', () async {
    answer((_) => throw PlatformException(code: 'boom'));
    expect(
      await MethodChannelLineUnreadBridge().openChat('c1'),
      LineOpenResult.unavailable,
    );
    answer((_) => null);
    expect(
      await MethodChannelLineUnreadBridge().openChat('c1'),
      LineOpenResult.unavailable,
    );
  });

  test('snapshots decodes what the platform sends', () async {
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, sink) {
          sink
            ..success({
              'status': 'ready',
              'rows': [
                {'chatId': 'a', 'count': 4},
              ],
            })
            ..success('not a map')
            ..success({'status': 'accessNotGranted'});
        },
      ),
    );
    final snapshots = await MethodChannelLineUnreadBridge().snapshots
        .take(3)
        .toList();
    expect(snapshots[0].status, LineUnreadStatus.ready);
    expect(snapshots[0].rowFor('a')!.count, 4);
    expect(snapshots[1].status, LineUnreadStatus.notConnected);
    expect(snapshots[2].status, LineUnreadStatus.accessNotGranted);
  });

  test('the unsupported bridge does nothing and reports unsupported', () async {
    const bridge = UnsupportedLineUnreadBridge();
    expect(bridge.isSupported, isFalse);
    expect(await bridge.isAddonInstalled(), isFalse);
    expect(await bridge.listCandidates(), isEmpty);
    await bridge.connect(chatIds: ['a'], includeBody: false);
    await bridge.disconnect();
    expect(await bridge.openChat('a'), LineOpenResult.unavailable);
    expect(await bridge.snapshots.isEmpty, isTrue);
  });
}
