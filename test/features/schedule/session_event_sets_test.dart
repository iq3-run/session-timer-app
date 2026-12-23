import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/schedule/session_schedule_book.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'read_events.dart';

Future<SessionScheduleBook> _book(ProviderContainer c) =>
    c.read(sessionEventControllerProvider.future);

final _oldEvent =
    '{"id":"old","type":"orientation",'
    '"epochMs":${DateTime.utc(2026, 8, 7).millisecondsSinceEpoch}}';

void main() {
  ProviderContainer makeContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  group('SessionEventController 組', () {
    test('starts with a single empty #1', () async {
      SharedPreferences.setMockInitialValues({});
      final book = await _book(makeContainer());

      expect(book.sets.single.name, '#1');
      expect(book.active.events, isEmpty);
    });

    test(
      'a pre-組 list becomes #1 and is not rewritten under the old key',
      () async {
        SharedPreferences.setMockInitialValues({
          sessionEventsJsonKey: '[$_oldEvent]',
        });
        final container = makeContainer();

        final book = await _book(container);
        expect(book.sets.single.name, '#1');
        expect(book.active.events.single.id, 'old');

        await container
            .read(sessionEventControllerProvider.notifier)
            .addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(sessionEventsJsonKey), '[$_oldEvent]');
        expect(prefs.getString(sessionEventsBookJsonKey), contains('"old"'));
        expect(await readEvents(container), hasLength(2));
      },
    );

    test(
      'addSet creates a named 組, makes it active and keeps the others',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = makeContainer();
        await _book(container);
        final notifier = container.read(
          sessionEventControllerProvider.notifier,
        );
        await notifier.addEvent(
          SessionEventType.orientation,
          DateTime(2026, 8, 7),
        );

        await notifier.addSet(name: '  春期  ');
        final book = await _book(container);

        expect(book.sets.map((s) => s.name), ['#1', '春期']);
        expect(book.active.name, '春期');
        expect(book.active.events, isEmpty);
        expect(book.sets.first.events, hasLength(1));
      },
    );

    test('addSet without a name picks the first unused #N', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      await _book(container);
      final notifier = container.read(sessionEventControllerProvider.notifier);

      await notifier.addSet(name: '#2');
      await notifier.addSet();
      await notifier.addSet(name: '   ');
      final book = await _book(container);

      expect(book.sets.map((s) => s.name), ['#1', '#2', '#3', '#4']);
    });

    test('events are added to, and read from, the active 組 only', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      final first = (await _book(container)).activeId;
      final notifier = container.read(sessionEventControllerProvider.notifier);
      await notifier.addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      await notifier.addSet(name: 'B');
      await notifier.addEvent(SessionEventType.weekend, DateTime(2026, 9, 4));
      await notifier.addEvent(SessionEventType.workday, DateTime(2026, 9, 12));

      expect((await readEvents(container)).map((e) => e.type), [
        SessionEventType.weekend,
        SessionEventType.workday,
      ]);

      await notifier.selectSet(first);
      final events = await readEvents(container);
      expect(events.single.date, DateTime(2026, 8, 21));
    });

    test('the provider the screens read follows the active 組', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      await _book(container);
      final notifier = container.read(sessionEventControllerProvider.notifier);
      await notifier.addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      expect(container.read(sessionEventsProvider).value, hasLength(1));

      await notifier.addSet(name: 'B');

      expect(container.read(sessionEventsProvider).value, isEmpty);
    });

    test('OR and CS stay singletons within one 組, not across 組', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      await _book(container);
      final notifier = container.read(sessionEventControllerProvider.notifier);
      await notifier.addEvent(
        SessionEventType.orientation,
        DateTime(2026, 8, 7),
      );
      await notifier.addEvent(
        SessionEventType.orientation,
        DateTime(2026, 8, 8),
      );
      expect(await readEvents(container), hasLength(1));

      await notifier.addSet(name: 'B');
      await notifier.addEvent(
        SessionEventType.orientation,
        DateTime(2026, 9, 7),
      );

      expect(await readEvents(container), hasLength(1));
    });

    test(
      'removeEvent, setDate and setVisible touch only the active 組',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = makeContainer();
        final firstId = (await _book(container)).activeId;
        final notifier = container.read(
          sessionEventControllerProvider.notifier,
        );
        await notifier.addEvent(
          SessionEventType.weekend,
          DateTime(2026, 8, 21),
        );
        final eventId = (await readEvents(container)).single.id;
        await notifier.addSet(name: 'B');

        // The id belongs to another 組, so nothing happens here.
        await notifier.removeEvent(eventId);
        await notifier.setDate(eventId, DateTime(2030, 1, 2));
        await notifier.setVisible(eventId, visible: false);

        await notifier.selectSet(firstId);
        final event = (await readEvents(container)).single;
        expect(event.date, DateTime(2026, 8, 21));
        expect(event.visible, isTrue);
      },
    );

    test('the active 組 survives a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final first = makeContainer();
      await _book(first);
      await first
          .read(sessionEventControllerProvider.notifier)
          .addSet(name: 'B');

      final book = await _book(makeContainer());

      expect(book.active.name, 'B');
      expect(book.sets, hasLength(2));
    });

    test(
      'a default name fills the lowest free number after a deletion',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = makeContainer();
        await _book(container);
        final notifier = container.read(
          sessionEventControllerProvider.notifier,
        );
        await notifier.addSet();
        final secondId = (await _book(container)).activeId;
        await notifier.addSet();

        await notifier.removeSet(secondId);
        await notifier.addSet();

        expect((await _book(container)).sets.map((s) => s.name), [
          '#1',
          '#3',
          '#2',
        ]);
      },
    );

    test('renameSet renames, trims and ignores a blank name', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      final id = (await _book(container)).activeId;
      final notifier = container.read(sessionEventControllerProvider.notifier);

      await notifier.renameSet(id, '  春期  ');
      expect((await _book(container)).active.name, '春期');

      await notifier.renameSet(id, '   ');
      expect((await _book(container)).active.name, '春期');
    });

    test('names are never cut inside an emoji and are re-trimmed', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      final notifier = container.read(sessionEventControllerProvider.notifier);

      await notifier.addSet(name: '😀' * 20);
      expect((await _book(container)).active.name, '😀' * 12);

      await notifier.addSet(name: 'abc defghijk lm');
      expect((await _book(container)).active.name, 'abc defghijk');
    });

    test(
      'removeSet activates the previous 組; the last one cannot go',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = makeContainer();
        final firstId = (await _book(container)).activeId;
        final notifier = container.read(
          sessionEventControllerProvider.notifier,
        );
        await notifier.addSet(name: 'B');
        await notifier.addSet(name: 'C');
        final cId = (await _book(container)).activeId;

        await notifier.removeSet(cId);
        var book = await _book(container);
        expect(book.sets.map((s) => s.name), ['#1', 'B']);
        expect(book.active.name, 'B');

        // Removing a non-active 組 leaves the active one alone.
        await notifier.removeSet(firstId);
        book = await _book(container);
        expect(book.sets.map((s) => s.name), ['B']);
        expect(book.active.name, 'B');

        await notifier.removeSet(book.activeId);
        expect((await _book(container)).sets, hasLength(1));
      },
    );

    test('selectSet ignores an unknown id', () async {
      SharedPreferences.setMockInitialValues({});
      final container = makeContainer();
      final id = (await _book(container)).activeId;

      await container
          .read(sessionEventControllerProvider.notifier)
          .selectSet('nope');

      expect((await _book(container)).activeId, id);
    });

    test('duplicate set ids in stored data are collapsed', () async {
      SharedPreferences.setMockInitialValues({
        sessionEventsBookJsonKey:
            '{"activeId":"a","sets":['
            '{"id":"a","name":"A","events":[]},'
            '{"id":"a","name":"A2","events":[]}]}',
      });

      final book = await _book(makeContainer());

      expect(book.sets.map((s) => s.name), ['A']);
    });

    test('a corrupt book falls back to the legacy list', () async {
      SharedPreferences.setMockInitialValues({
        sessionEventsBookJsonKey: '{not json',
        sessionEventsJsonKey: '[$_oldEvent]',
      });

      final book = await _book(makeContainer());

      expect(book.sets.single.name, '#1');
      expect(book.active.events.single.id, 'old');
    });

    test('an unknown activeId falls back to the first 組 and one bad event '
        'only drops itself', () async {
      SharedPreferences.setMockInitialValues({
        sessionEventsBookJsonKey:
            '{"activeId":"gone","sets":['
            '{"id":"a","name":"A","events":[$_oldEvent,'
            '{"id":"bad","type":"nope","epochMs":0}]},'
            '{"id":"b","name":"B","events":[]}]}',
      });

      final book = await _book(makeContainer());

      expect(book.active.id, 'a');
      expect(book.active.events.map((e) => e.id), ['old']);
    });
  });
}
