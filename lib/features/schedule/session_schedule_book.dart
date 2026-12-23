import 'package:session_timer/features/schedule/session_event.dart';

/// Longest name a 組 can be given — keeps its chip readable in a narrow
/// portrait row.
const int maxSessionScheduleSetNameLength = 12;

/// Id given to the 組 created from a pre-組 (single list) install.
const legacySessionScheduleSetId = 'default';

/// "#1", "#2", ... — the name a 組 gets when the user does not type one.
String defaultSessionScheduleSetName(int number) => '#$number';

/// One named 組 of the session schedule, e.g. the schedule of one course.
class SessionScheduleSet {
  const SessionScheduleSet({
    required this.id,
    required this.name,
    this.events = const [],
  });

  /// Null if [json] doesn't match the expected shape. One bad event inside
  /// only drops that event (mirrors `SessionEvent.tryFromJson`'s own
  /// tolerance), not the whole 組.
  static SessionScheduleSet? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final events = json['events'];
    if (id is! String || name is! String || events is! List) return null;
    return SessionScheduleSet(
      id: id,
      name: name,
      events: events
          .whereType<Map<String, dynamic>>()
          .map(SessionEvent.tryFromJson)
          .whereType<SessionEvent>()
          .toList(),
    );
  }

  final String id;
  final String name;
  final List<SessionEvent> events;

  SessionScheduleSet copyWith({String? name, List<SessionEvent>? events}) =>
      SessionScheduleSet(
        id: id,
        name: name ?? this.name,
        events: events ?? this.events,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'events': events.map((e) => e.toJson()).toList(),
  };
}

/// Every 組 plus which one is in use. Always holds at least one 組, so the
/// screens never have to deal with "no list to add an event to".
class SessionScheduleBook {
  SessionScheduleBook({
    required List<SessionScheduleSet> sets,
    String? activeId,
  }) : assert(sets.isNotEmpty, 'a book always has at least one set'),
       sets = List.unmodifiable(sets),
       activeId = sets.any((s) => s.id == activeId) ? activeId! : sets.first.id;

  /// A fresh book with a single 組 named [defaultSessionScheduleSetName] 1.
  factory SessionScheduleBook.initial({
    String id = legacySessionScheduleSetId,
    List<SessionEvent> events = const [],
  }) => SessionScheduleBook(
    sets: [
      SessionScheduleSet(
        id: id,
        name: defaultSessionScheduleSetName(1),
        events: events,
      ),
    ],
  );

  /// Null unless [json] holds at least one valid 組.
  static SessionScheduleBook? tryFromJson(Map<String, dynamic> json) {
    final rawSets = json['sets'];
    if (rawSets is! List) return null;
    final sets = rawSets
        .whereType<Map<String, dynamic>>()
        .map(SessionScheduleSet.tryFromJson)
        .whereType<SessionScheduleSet>()
        .toList();
    // Ids must be unique: a duplicate would make one edit hit two 組.
    final seen = <String>{};
    sets.retainWhere((s) => seen.add(s.id));
    if (sets.isEmpty) return null;
    final activeId = json['activeId'];
    return SessionScheduleBook(
      sets: sets,
      activeId: activeId is String ? activeId : null,
    );
  }

  final List<SessionScheduleSet> sets;

  /// Always the id of one of [sets] (falls back to the first otherwise).
  final String activeId;

  SessionScheduleSet get active => sets.firstWhere((s) => s.id == activeId);

  Map<String, dynamic> toJson() => {
    'activeId': activeId,
    'sets': sets.map((s) => s.toJson()).toList(),
  };
}
