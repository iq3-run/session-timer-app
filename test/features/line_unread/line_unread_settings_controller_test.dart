import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container([
  Map<String, Object> stored = const {},
]) async {
  SharedPreferences.setMockInitialValues(stored);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await container.read(lineUnreadSettingsControllerProvider.future);
  return container;
}

LineUnreadSettings _value(ProviderContainer c) =>
    c.read(lineUnreadSettingsControllerProvider).value!;

void main() {
  test('defaults to nothing watched and no body', () async {
    final c = await _container();
    expect(_value(c).chats, isEmpty);
    expect(_value(c).includeBody, isFalse);
  });

  test('adds, removes, and persists', () async {
    final c = await _container();
    final n = c.read(lineUnreadSettingsControllerProvider.notifier);
    await n.addChat(const WatchedChat(chatId: 'a', name: 'A'));
    await n.addChat(const WatchedChat(chatId: 'b', name: 'B'));
    await n.setIncludeBody(includeBody: true);
    await n.removeChat('a');
    expect(_value(c).chatIds, ['b']);
    expect(_value(c).includeBody, isTrue);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    final again = await reloaded.read(
      lineUnreadSettingsControllerProvider.future,
    );
    expect(again.chatIds, ['b']);
    expect(again.includeBody, isTrue);
  });

  test('a duplicate is ignored and the limit is enforced', () async {
    final c = await _container();
    final n = c.read(lineUnreadSettingsControllerProvider.notifier);
    for (final id in ['a', 'a', 'b', 'c', 'd']) {
      await n.addChat(WatchedChat(chatId: id, name: id));
    }
    expect(_value(c).chatIds, ['a', 'b', 'c']);
    expect(_value(c).chats.length, maxLineUnreadTargets);
  });

  test('corrupt stored data degrades to the defaults', () async {
    for (final raw in ['not json', '[1,2]', '"x"']) {
      final c = await _container({lineUnreadSettingsJsonKey: raw});
      expect(_value(c).chats, isEmpty, reason: raw);
      expect(_value(c).includeBody, isFalse, reason: raw);
    }
  });

  test('bad entries are dropped and the rest kept', () async {
    final c = await _container({
      lineUnreadSettingsJsonKey: jsonEncode({
        'chats': [
          {'chatId': 'a', 'name': 'A'},
          'junk',
          {'name': 'no id'},
          {'chatId': 'a', 'name': 'dup'},
          {'chatId': 'b'},
          {'chatId': 'c', 'name': 'C'},
          {'chatId': 'd', 'name': 'D'},
        ],
        'includeBody': true,
      }),
    });
    final s = _value(c);
    expect(s.chatIds, ['a', 'b', 'c']);
    expect(s.chats[1].name, '');
    expect(s.includeBody, isTrue);
  });

  test('the watched conversations are not part of the settings export', () {
    expect(
      transferKeys.map((k) => k.key),
      isNot(contains(lineUnreadSettingsJsonKey)),
    );
  });
}
