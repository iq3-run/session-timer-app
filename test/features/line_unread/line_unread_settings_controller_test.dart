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
    expect(_value(c).chatIds, isEmpty);
    expect(_value(c).includeBody, isFalse);
  });

  test('adds, removes, and persists', () async {
    final c = await _container();
    final n = c.read(lineUnreadSettingsControllerProvider.notifier);
    await n.addChat('a');
    await n.addChat('b');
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
      await n.addChat(id);
    }
    expect(_value(c).chatIds, ['a', 'b', 'c']);
    expect(_value(c).chatIds.length, maxLineUnreadTargets);
  });

  test('corrupt stored data degrades to the defaults', () async {
    for (final raw in ['not json', '[1,2]', '"x"']) {
      final c = await _container({lineUnreadSettingsJsonKey: raw});
      expect(_value(c).chatIds, isEmpty, reason: raw);
      expect(_value(c).includeBody, isFalse, reason: raw);
    }
  });

  test('bad entries are dropped and the rest kept', () async {
    final c = await _container({
      lineUnreadSettingsJsonKey: jsonEncode({
        'chatIds': ['a', 1, '', 'a', 'b', 'c', 'd'],
        'includeBody': true,
      }),
    });
    final s = _value(c);
    expect(s.chatIds, ['a', 'b', 'c']);
    expect(s.includeBody, isTrue);
  });

  test(
    'only ids are stored: a name an earlier build wrote is ignored',
    () async {
      final c = await _container({
        lineUnreadSettingsJsonKey: jsonEncode({
          'chats': [
            {'chatId': 'a', 'name': 'Secret group'},
          ],
          'chatIds': ['a'],
        }),
      });
      expect(_value(c).chatIds, ['a']);
      await c.read(lineUnreadSettingsControllerProvider.notifier).addChat('b');
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(lineUnreadSettingsJsonKey)!;
      expect(stored, isNot(contains('Secret group')));
      expect(jsonDecode(stored), {
        'chatIds': ['a', 'b'],
        'includeBody': false,
        'bodyScope': 'latest',
        'longText': 'truncate',
      });
    },
  );

  test('the display choices default to the latest, cut to one line', () async {
    final c = await _container();
    await c.read(lineUnreadSettingsControllerProvider.future);
    expect(_value(c).bodyScope, LineBodyScope.latest);
    expect(_value(c).longText, LineLongText.truncate);
    expect(_value(c).messageLimit, 1);
  });

  test('the display choices are saved and read back', () async {
    final c = await _container();
    final n = c.read(lineUnreadSettingsControllerProvider.notifier);
    await n.setIncludeBody(includeBody: true);
    await n.setBodyScope(LineBodyScope.all);
    await n.setLongText(LineLongText.full);
    expect(_value(c).messageLimit, maxLineUnreadMessages);

    final prefs = await SharedPreferences.getInstance();
    final again = LineUnreadSettings.fromJson(
      jsonDecode(prefs.getString(lineUnreadSettingsJsonKey)!)
          as Map<String, dynamic>,
    );
    expect(again.bodyScope, LineBodyScope.all);
    expect(again.longText, LineLongText.full);
  });

  test('the whole list is only asked for while the body is on', () {
    const off = LineUnreadSettings(bodyScope: LineBodyScope.all);
    expect(off.messageLimit, 1);
    expect(off.copyWith(includeBody: true).messageLimit, maxLineUnreadMessages);
  });

  test('an unknown display choice falls back to the default', () {
    final s = LineUnreadSettings.fromJson(const {
      'bodyScope': 'everything',
      'longText': 7,
    });
    expect(s.bodyScope, LineBodyScope.latest);
    expect(s.longText, LineLongText.truncate);
  });

  test('the watched conversations are not part of the settings export', () {
    expect(
      transferKeys.map((k) => k.key),
      isNot(contains(lineUnreadSettingsJsonKey)),
    );
  });
}
