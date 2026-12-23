import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The events of the active 組, once the schedule has loaded.
Future<List<SessionEvent>> readEvents(ProviderContainer c) async =>
    (await c.read(sessionEventControllerProvider.future)).active.events;

/// The active 組's events as they were persisted (raw JSON objects).
List<Map<String, dynamic>> savedEvents(SharedPreferences prefs) {
  final raw = jsonDecode(prefs.getString(sessionEventsBookJsonKey)!) as Map;
  final sets = (raw['sets'] as List).cast<Map<String, dynamic>>();
  final active = sets.firstWhere((s) => s['id'] == raw['activeId']);
  return (active['events'] as List).cast<Map<String, dynamic>>();
}
