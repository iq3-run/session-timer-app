import 'package:session_timer/features/schedule/session_event.dart';

const defaultAdvanceNotificationHour = 9;
const maxAdvanceDaysBefore = 365;

/// Which session events get a "N days before" notification, how many days
/// ahead, and at what time of day. Nothing is notified until a type and a
/// day count are both chosen.
class AdvanceNotificationSettings {
  const AdvanceNotificationSettings({
    this.types = const {},
    this.daysBefore = const [],
    this.hour = defaultAdvanceNotificationHour,
    this.minute = 0,
  });

  /// Defaults for anything missing or malformed: a corrupt value must not
  /// stop the app from loading, and "no notifications" is the safe fallback.
  factory AdvanceNotificationSettings.fromJson(Map<String, dynamic> json) {
    final hour = json['hour'];
    final minute = json['minute'];
    return AdvanceNotificationSettings(
      types: _readTypes(json['types']),
      daysBefore: normalizeAdvanceDays(_readInts(json['daysBefore'])),
      hour: hour is int && hour >= 0 && hour < 24
          ? hour
          : defaultAdvanceNotificationHour,
      minute: minute is int && minute >= 0 && minute < 60 ? minute : 0,
    );
  }

  final Set<SessionEventType> types;

  /// Ascending, without duplicates, each within 1..[maxAdvanceDaysBefore].
  final List<int> daysBefore;
  final int hour;
  final int minute;

  AdvanceNotificationSettings copyWith({
    Set<SessionEventType>? types,
    List<int>? daysBefore,
    int? hour,
    int? minute,
  }) {
    return AdvanceNotificationSettings(
      types: types ?? this.types,
      daysBefore: daysBefore ?? this.daysBefore,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }

  Map<String, dynamic> toJson() => {
    'types': [for (final t in types) t.name],
    'daysBefore': daysBefore,
    'hour': hour,
    'minute': minute,
  };
}

List<int> normalizeAdvanceDays(Iterable<int> days) =>
    (days.where((d) => d >= 1 && d <= maxAdvanceDaysBefore).toSet().toList()
      ..sort());

Set<SessionEventType> _readTypes(Object? raw) {
  if (raw is! List) return const {};
  final names = raw.whereType<String>().toSet();
  return {
    for (final t in SessionEventType.values)
      if (names.contains(t.name)) t,
  };
}

List<int> _readInts(Object? raw) =>
    raw is List ? raw.whereType<int>().toList() : const [];
