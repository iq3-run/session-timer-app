import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/notifications/advance_notification_events.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/schedule/session_event.dart';

SessionEvent _event(
  String id,
  SessionEventType type,
  DateTime date, {
  SessionTrack track = SessionTrack.common,
}) => SessionEvent(id: id, type: type, date: date, track: track);

final _now = DateTime(2026, 1, 1, 8);

AdvanceNotificationSettings _settings({
  Set<SessionEventType> types = const {SessionEventType.weekend},
  List<int> days = const [7],
  int hour = 9,
  int minute = 0,
}) => AdvanceNotificationSettings(
  types: types,
  daysBefore: days,
  hour: hour,
  minute: minute,
);

void main() {
  test('notifies N days before at the configured time', () {
    final events = advanceNotificationEvents(
      [_event('a', SessionEventType.weekend, DateTime(2026, 2, 14))],
      _settings(hour: 20, minute: 30),
      _now,
    );

    expect(events, hasLength(1));
    expect(events.single.instant, DateTime(2026, 2, 7, 20, 30));
    expect(events.single.label, '7日後: 1WE（2/14(土)）');
    expect(events.single.kind, FlashEventKind.advance);
  });

  test('one notification per day count', () {
    final events = advanceNotificationEvents(
      [_event('a', SessionEventType.weekend, DateTime(2026, 2, 14))],
      _settings(days: [1, 7]),
      _now,
    );

    expect(
      events.map((e) => e.instant),
      unorderedEquals([DateTime(2026, 2, 7, 9), DateTime(2026, 2, 13, 9)]),
    );
    expect(events.map((e) => e.id).toSet(), hasLength(2));
  });

  test('skips types that are not enabled', () {
    final events = advanceNotificationEvents(
      [
        _event('a', SessionEventType.weekend, DateTime(2026, 2, 14)),
        _event('b', SessionEventType.classroom, DateTime(2026, 2, 20)),
      ],
      _settings(),
      _now,
    );

    expect(events.map((e) => e.label), ['7日後: 1WE（2/14(土)）']);
  });

  test('nothing without a day count or without a type', () {
    final schedule = [
      _event('a', SessionEventType.weekend, DateTime(2026, 2, 14)),
    ];

    expect(
      advanceNotificationEvents(schedule, _settings(days: []), _now),
      isEmpty,
    );
    expect(
      advanceNotificationEvents(schedule, _settings(types: {}), _now),
      isEmpty,
    );
  });

  test('leaves out an instant that is already past', () {
    final events = advanceNotificationEvents(
      [_event('a', SessionEventType.weekend, DateTime(2026, 1, 5))],
      _settings(days: [1, 7]),
      _now,
    );

    expect(events.single.instant, DateTime(2026, 1, 4, 9));
  });

  test('marks A and B events, and leaves a common event unmarked', () {
    final events = advanceNotificationEvents(
      [
        _event(
          'a',
          SessionEventType.weekend,
          DateTime(2026, 2, 14),
          track: SessionTrack.a,
        ),
        _event(
          'b',
          SessionEventType.weekend,
          DateTime(2026, 2, 15),
          track: SessionTrack.b,
        ),
        _event('c', SessionEventType.weekend, DateTime(2026, 3, 14)),
      ],
      _settings(),
      _now,
    );

    expect(events.map((e) => e.label), [
      '7日後: [A] 1WE（2/14(土)）',
      '7日後: [B] 1WE（2/15(日)）',
      '7日後: 2WE（3/14(土)）',
    ]);
  });

  test('ids change when the event is moved to another date', () {
    String id(DateTime date) => advanceNotificationEvents(
      [_event('a', SessionEventType.weekend, date)],
      _settings(),
      _now,
    ).single.id;

    expect(id(DateTime(2026, 2, 14)), isNot(id(DateTime(2026, 2, 21))));
  });

  test('keeps the wall-clock time across a daylight-saving change', () {
    // Only meaningful on a device timezone with DST; elsewhere it still
    // checks that the time of day is exactly the configured one.
    final events = advanceNotificationEvents(
      [_event('a', SessionEventType.weekend, DateTime(2026, 3, 15))],
      _settings(days: [10]),
      _now,
    );

    final instant = events.single.instant;
    expect([instant.month, instant.day, instant.hour], [3, 5, 9]);
  });
}
