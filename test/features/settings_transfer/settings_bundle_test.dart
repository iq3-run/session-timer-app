import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/session_plan/session_plan_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';

final _now = DateTime.utc(2026, 12, 19, 9, 30);

Map<String, Object?> _stored() => {
  panelLayoutsJsonKey: jsonEncode({
    'version': 1,
    'portrait': {'cells': 1},
  }),
  keepScreenOnKey: false,
  sessionEventsBookJsonKey: jsonEncode({
    'sets': List.generate(2, (i) => {'id': i}),
  }),
  timeTargetsJsonKey: jsonEncode([
    {'id': 't'},
  ]),
  sessionPlanBookJsonKey: jsonEncode({
    'sets': List.generate(3, (i) => {'id': i}),
  }),
};

String _encode(Map<String, Object?> stored, {bool includeData = true}) =>
    encodeBundle(
      read: stored.get,
      now: _now,
      groups: {
        TransferGroup.settings,
        if (includeData) TransferGroup.data,
      },
    );

String _encodeOnly(Map<String, Object?> stored, Set<TransferGroup> groups) =>
    encodeBundle(read: stored.get, now: _now, groups: groups);

extension on Map<String, Object?> {
  Object? get(String key) => this[key];
}

Map<String, dynamic> _json(String text) =>
    jsonDecode(text) as Map<String, dynamic>;

void main() {
  group('encodeBundle', () {
    test('writes the header, settings and data as readable JSON', () {
      final out = _json(_encode(_stored()));

      expect(out['app'], settingsBundleApp);
      expect(out['format'], settingsBundleFormat);
      expect(out['exportedAt'], '2026-12-19T09:30:00.000Z');
      final settings = out['settings'] as Map<String, dynamic>;
      expect(settings[keepScreenOnKey], false);
      // Stored as a string, exported as the document itself.
      expect(settings[panelLayoutsJsonKey], isA<Map<String, dynamic>>());
      final data = out['data'] as Map<String, dynamic>;
      expect((data[sessionEventsBookJsonKey] as Map)['sets'], hasLength(2));
    });

    test('leaves the data group out when asked, but keeps the settings', () {
      final out = _json(_encode(_stored(), includeData: false));

      expect(out.containsKey('data'), isFalse);
      expect(out.containsKey('settings'), isTrue);
    });

    test('can write the data group alone', () {
      final out = _json(_encodeOnly(_stored(), {TransferGroup.data}));

      expect(out.containsKey('settings'), isFalse);
      expect(out.containsKey('data'), isTrue);
      final parsed = parseBundle(_encodeOnly(_stored(), {TransferGroup.data}));
      expect(parsed.error, isNull);
      expect(parsed.bundle!.has(TransferGroup.settings), isFalse);
      expect(parsed.bundle!.has(TransferGroup.data), isTrue);
    });

    test('never carries running state', () {
      final out = _encode({
        ..._stored(),
        'stopwatch_state_json': '{"accumulatedMs":5}',
        'timer_state_json': '{"targetEpochMs":1}',
        'completion_time_epoch_ms': 123,
      });

      expect(out, isNot(contains('stopwatch_state_json')));
      expect(out, isNot(contains('timer_state_json')));
      expect(out, isNot(contains('completion_time_epoch_ms')));
    });

    test('skips a stored string that is not JSON, and a value of the wrong '
        'type', () {
      final out = _json(
        _encode({
          panelLayoutsJsonKey: 'not json {',
          keepScreenOnKey: 'yes',
          timeTargetsJsonKey: '"just a string"',
        }),
      );

      expect(out['settings'], isEmpty);
      expect(out['data'], isEmpty);
    });
  });

  group('parseBundle', () {
    test('reads what encodeBundle wrote', () {
      final result = parseBundle(_encode(_stored()));

      expect(result.error, isNull);
      final bundle = result.bundle!;
      expect(bundle.exportedAt, _now.toLocal());
      expect(bundle.settings![keepScreenOnKey], false);
      expect(
        bundle.settings![panelLayoutsJsonKey],
        isA<Map<String, dynamic>>(),
      );
      expect(bundle.data![timeTargetsJsonKey], hasLength(1));
      expect(bundle.has(TransferGroup.data), isTrue);
    });

    test('a bundle without the data group has none, not an empty one', () {
      final bundle = parseBundle(_encode(_stored(), includeData: false))
          .bundle!;

      expect(bundle.has(TransferGroup.data), isFalse);
      expect(bundle.has(TransferGroup.settings), isTrue);
    });

    test('an empty settings group is a real answer: all defaults', () {
      final bundle = parseBundle(_encode(const {})).bundle!;

      expect(bundle.settings, isEmpty);
      expect(describeGroup(bundle, TransferGroup.settings), ['（すべて初期値）']);
    });

    test('refuses text that is empty, not JSON, or not this app’s', () {
      expect(parseBundle('   ').error, contains('空'));
      expect(parseBundle('{oops').error, contains('読み込めません'));
      expect(parseBundle('[1,2]').error, contains('書き出しではありません'));
      expect(
        parseBundle('{"app":"other","format":1,"settings":{}}').error,
        contains('書き出しではありません'),
      );
    });

    test('refuses a newer or unknown format whole', () {
      final newer = parseBundle(
        '{"app":"session-timer","format":2,"settings":{}}',
      );
      expect(newer.error, contains('新しいバージョン'));
      expect(newer.bundle, isNull);

      expect(
        parseBundle('{"app":"session-timer","settings":{}}').error,
        contains('対応していない'),
      );
    });

    test('refuses a bundle with neither group', () {
      expect(
        parseBundle('{"app":"session-timer","format":1}').error,
        contains('取り込める項目がありません'),
      );
    });

    test('refuses a value of the wrong type instead of half-reading', () {
      final bad = parseBundle(
        jsonEncode({
          'app': settingsBundleApp,
          'format': settingsBundleFormat,
          'settings': {
            keepScreenOnKey: 'no',
            panelLayoutsJsonKey: {'version': 1},
          },
        }),
      );
      expect(bad.error, contains('画面を消灯しない設定'));
      expect(bad.bundle, isNull);

      final notAGroup = parseBundle(
        jsonEncode({
          'app': settingsBundleApp,
          'format': settingsBundleFormat,
          'settings': ['x'],
        }),
      );
      expect(notAGroup.error, contains('設定'));
    });

    test('ignores keys it does not know and keys of the other group', () {
      final bundle = parseBundle(
        jsonEncode({
          'app': settingsBundleApp,
          'format': settingsBundleFormat,
          'settings': {
            'future_setting_json': {'x': 1},
            // A data key in the settings group is not read as one.
            timeTargetsJsonKey: [1],
            keepScreenOnKey: true,
          },
        }),
      ).bundle!;

      expect(bundle.settings!.keys, [keepScreenOnKey]);
    });

    test('a missing or bad exportedAt is just unknown', () {
      final bundle = parseBundle(
        '{"app":"session-timer","format":1,"settings":{},"exportedAt":5}',
      ).bundle!;

      expect(bundle.exportedAt, isNull);
    });
  });

  group('describeGroup', () {
    test('lists what is held, with counts for the lists', () {
      final bundle = parseBundle(_encode(_stored())).bundle!;

      expect(describeGroup(bundle, TransferGroup.data), [
        'セッションスケジュール（2 件）',
        'セッション計画（3 件）',
        '指定時刻（1 件）',
      ]);
      expect(describeGroup(bundle, TransferGroup.settings), [
        'パネルの配置',
        '画面を消灯しない設定',
      ]);
    });

    test('a pre-組 schedule is listed apart from the 組 book', () {
      final bundle = parseBundle(
        _encode({
          sessionEventsJsonKey: jsonEncode([
            {'a': 1},
          ]),
        }),
      ).bundle!;

      expect(describeGroup(bundle, TransferGroup.data), [
        'セッションスケジュール（旧形式）（1 件）',
      ]);
    });

    test('is empty for a group the bundle does not have', () {
      final bundle = parseBundle(_encode(_stored(), includeData: false))
          .bundle!;

      expect(describeGroup(bundle, TransferGroup.data), isEmpty);
    });
  });

  group('parseBundle guards', () {
    test('refuses a paste that is too large', () {
      final big =
          '{"app":"session-timer","format":1,"settings":{},'
          '"pad":"${'x' * maxBundleLength}"}';
      expect(parseBundle(big).error, isNotNull);
    });

    test('refuses entry lists that hold something other than objects', () {
      final r = parseBundle(
        '{"app":"session-timer","format":1,'
        '"data":{"session_events_json":[1,2,3]}}',
      );
      expect(r.error, contains('セッションスケジュール'));
    });

    test('refuses a plan book that is not an object', () {
      final r = parseBundle(
        '{"app":"session-timer","format":1,'
        '"data":{"session_plan_book_json":[]}}',
      );
      expect(r.error, isNotNull);
    });

    test('warns that an empty data group clears the device', () {
      final b = parseBundle(
        '{"app":"session-timer","format":1,"data":{}}',
      ).bundle!;
      expect(
        describeGroup(b, TransferGroup.data).single,
        contains('消えます'),
      );
    });
  });
}
