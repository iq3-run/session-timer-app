import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_schedule_book.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pre-組 storage: a bare JSON list of events. Only read (as 組 #1) when
/// [sessionEventsBookJsonKey] is absent; never written.
const sessionEventsJsonKey = 'session_events_json';

/// Current storage: every 組 plus the active one's id.
const sessionEventsBookJsonKey = 'session_events_book_json';

final sessionEventControllerProvider =
    AsyncNotifierProvider<SessionEventController, SessionScheduleBook>(
      SessionEventController.new,
    );

/// The events of the active 組 — what the schedule screen, the home widget
/// and the day counts read. Loading and error states follow the controller.
final sessionEventsProvider = Provider<AsyncValue<List<SessionEvent>>>((ref) {
  final state = ref.watch(sessionEventControllerProvider);
  // A failed save leaves the controller in AsyncError *with* the last good
  // book; `whenData` would drop that value and blank the screens and the
  // home widget, so a present value always wins.
  final book = state.value;
  if (book != null) return AsyncData(book.active.events);
  return state.whenData((book) => book.active.events);
});

/// Persists the full session schedule (OR/WE/WD/CR/SS/CS) of every 組 and
/// which 組 is active. Unlike `TimeTargetsController`, past events are never
/// dropped — the chain gap and "直前から" calculations need the full history
/// to stay accurate.
///
/// The event operations (add / remove / set…) always act on the active 組.
/// A schedule saved before 組 existed (a bare list under
/// [sessionEventsJsonKey]) is read as a single 組 #1; it is only ever
/// written back under [sessionEventsBookJsonKey], so the old key stays as it
/// was.
class SessionEventController
    extends MutationQueueNotifier<SessionScheduleBook> {
  @override
  @protected
  SessionScheduleBook get initialValue => SessionScheduleBook.initial();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $sessionEventsBookJsonKey';

  @override
  @protected
  Future<SessionScheduleBook> loadInitial(SharedPreferences prefs) async =>
      _readPersisted(prefs);

  /// No-op if [type] is OR or CS and one already exists — those two are
  /// singletons. [manualNumber], when given, overrides the auto-assigned
  /// sequence number in this event's label (see `SessionEvent.manualNumber`).
  Future<void> addEvent(
    SessionEventType type,
    DateTime date, {
    int? manualNumber,
    SessionTrack track = SessionTrack.common,
  }) => addEvents(type, [date], manualNumber: manualNumber, track: track);

  /// Adds one [type] event per calendar day in [dates] in a single
  /// persisted write (a failed save can't leave only some of them added).
  /// Days repeated within [dates] are added once. For a singleton type
  /// (OR/CS) only the earliest day is used, and nothing is added if one
  /// already exists. [manualNumber] is meant for a single event — it is
  /// applied to every added one, so callers pass it only with one date.
  Future<void> addEvents(
    SessionEventType type,
    Iterable<DateTime> dates, {
    int? manualNumber,
    SessionTrack track = SessionTrack.common,
  }) {
    final days = {
      for (final d in dates) DateTime(d.year, d.month, d.day),
    }.toList()..sort();
    return _mutateActive((events) {
      final isSingleton = singletonEventTypes.contains(type);
      if (isSingleton && events.any((e) => e.type == type)) return events;
      final added = [
        for (final day in isSingleton ? days.take(1) : days)
          SessionEvent(
            id: UniqueKey().toString(),
            type: type,
            date: day,
            manualNumber: manualNumber,
            // Only WE/WD can be on the A or B schedule.
            track: SessionEvent.supportsTrack(type)
                ? track
                : SessionTrack.common,
          ),
      ];
      return [...events, ...added];
    });
  }

  Future<void> removeEvent(String id) =>
      _mutateActive((events) => events.where((e) => e.id != id).toList());

  /// Removes every event whose id is in [ids] in one persisted write
  /// (unlike calling [removeEvent] per id, a failed save can't leave only
  /// some of them gone). Takes the ids rather than "everything" so that an
  /// event added after the caller confirmed with the user — which this
  /// can't undo — is never deleted along with them.
  Future<void> removeEvents(Set<String> ids) => _mutateActive(
    (events) => events.where((e) => !ids.contains(e.id)).toList(),
  );

  /// Toggles whether [id]'s row shows on the read-only "セッションスケ
  /// ジュール" screen (see `SessionEvent.visible`). A no-op if no event
  /// with that id exists.
  Future<void> setVisible(String id, {required bool visible}) {
    return _mutateActive(
      (events) => _replaceEvent(
        events,
        id,
        (e) => SessionEvent(
          id: e.id,
          type: e.type,
          date: e.date,
          visible: visible,
          manualNumber: e.manualNumber,
          track: e.track,
        ),
      ),
    );
  }

  /// Sets or clears (via `null`) [id]'s displayed-number override (see
  /// `SessionEvent.manualNumber`). A no-op if no event with that id exists.
  Future<void> setManualNumber(String id, int? manualNumber) {
    return _mutateActive(
      (events) => _replaceEvent(
        events,
        id,
        (e) => SessionEvent(
          id: e.id,
          type: e.type,
          date: e.date,
          visible: e.visible,
          manualNumber: manualNumber,
          track: e.track,
        ),
      ),
    );
  }

  /// Moves [id] onto the common, A or B schedule (see `SessionEvent.track`).
  /// A no-op if no event with that id exists, or if its type can't be split
  /// into schedules (only WE/WD can — the same rule as [addEvents]).
  Future<void> setTrack(String id, SessionTrack track) {
    return _mutateActive(
      (events) => _replaceEvent(
        events,
        id,
        (e) => SessionEvent(
          id: e.id,
          type: e.type,
          date: e.date,
          visible: e.visible,
          manualNumber: e.manualNumber,
          track: _trackFor(e.type, track, fallback: e.track),
        ),
      ),
    );
  }

  /// Sets [id]'s displayed-number override ([manualNumber], null clears it)
  /// and its schedule in one persisted write, so a failed save can't leave
  /// only one of the two changed — the editor changes both from one dialog.
  /// Each follows the rules of [setManualNumber] and [setTrack].
  Future<void> setManualNumberAndTrack(
    String id, {
    required int? manualNumber,
    required SessionTrack track,
  }) {
    return _mutateActive(
      (events) => _replaceEvent(
        events,
        id,
        (e) => SessionEvent(
          id: e.id,
          type: e.type,
          date: e.date,
          visible: e.visible,
          manualNumber: manualNumber,
          track: _trackFor(e.type, track, fallback: e.track),
        ),
      ),
    );
  }

  /// Only WE/WD can be on the A or B schedule; any other type keeps what it
  /// has (always [SessionTrack.common]).
  SessionTrack _trackFor(
    SessionEventType type,
    SessionTrack track, {
    required SessionTrack fallback,
  }) => SessionEvent.supportsTrack(type) ? track : fallback;

  /// Changes [id]'s date, leaving its type/visible/manualNumber unchanged.
  /// A no-op if no event with that id exists.
  Future<void> setDate(String id, DateTime date) {
    return _mutateActive(
      (events) => _replaceEvent(
        events,
        id,
        (e) => SessionEvent(
          id: e.id,
          type: e.type,
          date: date,
          visible: e.visible,
          manualNumber: e.manualNumber,
          track: e.track,
        ),
      ),
    );
  }

  List<SessionEvent> _replaceEvent(
    List<SessionEvent> events,
    String id,
    SessionEvent Function(SessionEvent) update,
  ) => [
    for (final e in events)
      if (e.id == id) update(e) else e,
  ];

  /// Adds an empty 組 and makes it the active one. Without a [name] it is
  /// called #N, N being the first number no existing 組 already uses.
  Future<void> addSet({String? name}) async {
    await mutate((book) {
      final clamped = _clamped(name ?? '');
      // `UniqueKey` is only unique within one run, so a persisted id from an
      // earlier run could repeat; a repeated id would be dropped on load.
      var id = UniqueKey().toString();
      while (book.sets.any((s) => s.id == id)) {
        id = UniqueKey().toString();
      }
      final set = SessionScheduleSet(
        id: id,
        name: clamped.isEmpty ? _nextDefaultName(book) : clamped,
      );
      return SessionScheduleBook(sets: [...book.sets, set], activeId: set.id);
    });
  }

  /// Renames [id]. A blank name is ignored — a 組 always has one to show on
  /// its chip.
  Future<void> renameSet(String id, String name) async {
    final clamped = _clamped(name);
    if (clamped.isEmpty) return;
    await mutate(
      (book) => SessionScheduleBook(
        sets: [
          for (final s in book.sets)
            if (s.id == id) s.copyWith(name: clamped) else s,
        ],
        activeId: book.activeId,
      ),
    );
  }

  /// Makes [id] the active 組. A no-op for an unknown id.
  Future<void> selectSet(String id) async {
    await mutate((book) {
      if (!book.sets.any((s) => s.id == id)) return book;
      return SessionScheduleBook(sets: book.sets, activeId: id);
    });
  }

  /// Removes [id] and its events. The last remaining 組 can't be removed.
  /// Removing the active one activates the 組 that was before it (or the
  /// first, when it was the first).
  Future<void> removeSet(String id) async {
    await mutate((book) {
      if (book.sets.length <= 1) return book;
      final index = book.sets.indexWhere((s) => s.id == id);
      if (index < 0) return book;
      final remaining = [...book.sets]..removeAt(index);
      final activeId = book.activeId == id
          ? remaining[index == 0 ? 0 : index - 1].id
          : book.activeId;
      return SessionScheduleBook(sets: remaining, activeId: activeId);
    });
  }

  Future<void> _mutateActive(
    List<SessionEvent> Function(List<SessionEvent>) update,
  ) => mutate(
    (book) => SessionScheduleBook(
      sets: [
        for (final s in book.sets)
          if (s.id == book.activeId)
            s.copyWith(events: update(s.events))
          else
            s,
      ],
      activeId: book.activeId,
    ),
  );

  // Cut by grapheme cluster (what `TextField.maxLength` counts), so neither
  // an emoji with a skin-tone modifier nor a ZWJ sequence is split; trimmed
  // again because the cut can end on a space.
  String _clamped(String name) =>
      name.characters.take(maxSessionScheduleSetNameLength).toString().trim();

  String _nextDefaultName(SessionScheduleBook book) {
    final used = {for (final s in book.sets) s.name};
    var n = 1;
    while (used.contains(defaultSessionScheduleSetName(n))) {
      n++;
    }
    return defaultSessionScheduleSetName(n);
  }

  SessionScheduleBook _readPersisted(SharedPreferences prefs) {
    final book = _readBook(prefs);
    if (book != null) return book;
    return SessionScheduleBook.initial(events: _readLegacyList(prefs));
  }

  SessionScheduleBook? _readBook(SharedPreferences prefs) {
    final raw = prefs.getString(sessionEventsBookJsonKey);
    if (raw == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    return SessionScheduleBook.tryFromJson(decoded);
  }

  List<SessionEvent> _readLegacyList(SharedPreferences prefs) {
    final raw = prefs.getString(sessionEventsJsonKey);
    if (raw == null) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(SessionEvent.tryFromJson)
        .whereType<SessionEvent>()
        .toList();
  }

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, SessionScheduleBook value) =>
      prefs.setString(sessionEventsBookJsonKey, jsonEncode(value.toJson()));
}
