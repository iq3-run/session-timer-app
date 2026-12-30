import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/schedule/session_chain.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_numbering.dart';
import 'package:session_timer/features/schedule/session_schedule_formatting.dart';

/// One notification per chosen day count for each [events] entry whose type
/// is enabled. Instants already behind [now] are left out.
List<FlashEvent> advanceNotificationEvents(
  List<SessionEvent> events,
  AdvanceNotificationSettings settings,
  DateTime now,
) {
  final numbers = assignSequenceNumbers(events);
  return [
    for (final event in events)
      if (settings.types.contains(event.type))
        for (final days in settings.daysBefore)
          ..._eventFor(event, days, settings, numbers, now),
  ];
}

Iterable<FlashEvent> _eventFor(
  SessionEvent event,
  int days,
  AdvanceNotificationSettings settings,
  Map<String, int> numbers,
  DateTime now,
) {
  // Calendar arithmetic, not a Duration: a fixed number of hours lands on
  // the wrong wall-clock time across a daylight-saving change.
  final instant = DateTime(
    event.date.year,
    event.date.month,
    event.date.day - days,
    settings.hour,
    settings.minute,
  );
  if (!instant.isAfter(now)) return const [];
  return [
    FlashEvent(
      id: 'advance_${event.id}_${days}_${event.date.millisecondsSinceEpoch}',
      instant: instant,
      label: _label(event, days, numbers),
      kind: FlashEventKind.advance,
    ),
  ];
}

String _label(SessionEvent event, int days, Map<String, int> numbers) {
  final date = formatScheduleDate(event.date);
  return '$days日後: ${_name(event, numbers)}（$date）';
}

String _name(SessionEvent event, Map<String, int> numbers) {
  final base = sessionEventBaseLabel(event, numbers);
  return switch (event.track) {
    SessionTrack.common => base,
    SessionTrack.a => '[A] $base',
    SessionTrack.b => '[B] $base',
  };
}
