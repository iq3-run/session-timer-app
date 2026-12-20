import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';

void main() {
  group('LineUnreadSnapshot.fromMap', () {
    test('decodes a ready state with rows', () {
      final s = LineUnreadSnapshot.fromMap(const {
        'status': 'ready',
        'rows': [
          {
            'chatId': 'a',
            'title': 'グループA',
            'count': 3,
            'countIsLowerBound': true,
            'latestSender': '送信者',
            'latestText': '本文',
            'latestAtMs': 1000,
          },
          {'chatId': 'b', 'count': 0},
        ],
      });
      expect(s.status, LineUnreadStatus.ready);
      expect(s.rows, hasLength(2));
      final a = s.rowFor('a')!;
      expect(a.title, 'グループA');
      expect(a.count, 3);
      expect(a.countIsLowerBound, isTrue);
      expect(a.latestSender, '送信者');
      expect(a.latestText, '本文');
      expect(
        a.latestAt,
        DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );
      final b = s.rowFor('b')!;
      expect(b.title, isNull);
      expect(b.count, 0);
      expect(b.latestAt, isNull);
      expect(s.rowFor('zzz'), isNull);
    });

    test('maps each status name', () {
      const names = {
        'unsupported': LineUnreadStatus.unsupported,
        'addonNotInstalled': LineUnreadStatus.addonNotInstalled,
        'notConnected': LineUnreadStatus.notConnected,
        'incompatible': LineUnreadStatus.incompatible,
        'accessNotGranted': LineUnreadStatus.accessNotGranted,
        'noTargets': LineUnreadStatus.noTargets,
        'ready': LineUnreadStatus.ready,
      };
      for (final e in names.entries) {
        expect(
          LineUnreadSnapshot.fromMap({'status': e.key}).status,
          e.value,
          reason: e.key,
        );
      }
    });

    test('an unknown or missing status is not connected', () {
      expect(
        LineUnreadSnapshot.fromMap(const {'status': 'weird'}).status,
        LineUnreadStatus.notConnected,
      );
      expect(
        LineUnreadSnapshot.fromMap(const {}).status,
        LineUnreadStatus.notConnected,
      );
    });

    test('rows are only kept for a ready state', () {
      final s = LineUnreadSnapshot.fromMap(const {
        'status': 'accessNotGranted',
        'rows': [
          {'chatId': 'a', 'count': 5},
        ],
      });
      expect(s.rows, isEmpty);
    });

    test('bad rows are dropped and bad fields fall back', () {
      final s = LineUnreadSnapshot.fromMap(const {
        'status': 'ready',
        'rows': [
          'not a map',
          {'count': 2},
          {'chatId': '', 'count': 2},
          {'chatId': 'ok', 'count': -4, 'title': '', 'latestAtMs': 'x'},
        ],
      });
      expect(s.rows, hasLength(1));
      final row = s.rows.single;
      expect(row.chatId, 'ok');
      expect(row.count, 0);
      expect(row.title, isNull);
      expect(row.latestAt, isNull);
    });
  });

  test('snapshots compare by value', () {
    LineUnreadSnapshot make(int count) => LineUnreadSnapshot(
      LineUnreadStatus.ready,
      [LineUnreadRow(chatId: 'a', count: count)],
    );
    expect(make(1), make(1));
    expect(make(1), isNot(make(2)));
    expect(make(1).hashCode, make(1).hashCode);
  });

  group('LineCandidate.fromMap', () {
    test('decodes and rejects a missing id', () {
      final c = LineCandidate.fromMap({
        'chatId': 'x',
        'title': 'T',
        'count': 2,
      })!;
      expect((c.chatId, c.title, c.count), ('x', 'T', 2));
      expect(LineCandidate.fromMap({'title': 'T'}), isNull);
    });
  });

  group('messages', () {
    test('a row reads its message list, oldest first', () {
      final row = LineUnreadRow.fromMap({
        'chatId': 'a',
        'messages': [
          {'sender': 'x', 'text': 'one', 'atMs': 1000},
          {'sender': 'y', 'text': 'two', 'atMs': 2000},
        ],
      })!;
      expect(row.messages.map((m) => m.line), ['x: one', 'y: two']);
      expect(row.messages.first.at, DateTime.utc(1970, 1, 1, 0, 0, 1));
    });

    test('a malformed or empty message is skipped, not fatal', () {
      final row = LineUnreadRow.fromMap({
        'chatId': 'a',
        'messages': [
          'nope',
          {'sender': '', 'text': ''},
          {'text': 'kept'},
        ],
      })!;
      expect(row.messages.map((m) => m.line), ['kept']);
    });

    test('a row with no list has none', () {
      expect(LineUnreadRow.fromMap({'chatId': 'a'})!.messages, isEmpty);
    });

    test('withoutBody drops the messages too, and hasBody sees them', () {
      const snapshot = LineUnreadSnapshot(LineUnreadStatus.ready, [
        LineUnreadRow(
          chatId: 'a',
          count: 2,
          messages: [LineMessage(sender: 'x', text: 'one')],
        ),
      ]);
      expect(snapshot.hasBody, isTrue);
      final stripped = snapshot.withoutBody();
      expect(stripped.hasBody, isFalse);
      expect(stripped.rows.single.messages, isEmpty);
      expect(stripped.rows.single.count, 2);
    });

    test('rows with different messages are different', () {
      const a = LineUnreadRow(
        chatId: 'a',
        messages: [LineMessage(text: '1')],
      );
      const b = LineUnreadRow(
        chatId: 'a',
        messages: [LineMessage(text: '2')],
      );
      expect(a, isNot(b));
      expect(
        a,
        const LineUnreadRow(
          chatId: 'a',
          messages: [LineMessage(text: '1')],
        ),
      );
    });
  });
}
