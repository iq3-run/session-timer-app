import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const lineUnreadSettingsJsonKey = 'line_unread_settings_json';

final lineUnreadSettingsControllerProvider =
    AsyncNotifierProvider<LineUnreadSettingsController, LineUnreadSettings>(
      LineUnreadSettingsController.new,
    );

/// The persisted LINE unread settings: which conversations to watch and
/// whether to show message text. Deliberately not in `transferKeys`.
class LineUnreadSettingsController
    extends MutationQueueNotifier<LineUnreadSettings> {
  @override
  @protected
  LineUnreadSettings get initialValue => const LineUnreadSettings();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist '
      '$lineUnreadSettingsJsonKey';

  /// Missing or corrupt data degrades to the defaults.
  @override
  @protected
  Future<LineUnreadSettings> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(lineUnreadSettingsJsonKey);
    if (raw is! String) return const LineUnreadSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const LineUnreadSettings();
      return LineUnreadSettings.fromJson(decoded);
    } on FormatException {
      return const LineUnreadSettings();
    }
  }

  /// Adds [chat] unless it is already watched or the limit is reached.
  Future<void> addChat(WatchedChat chat) => mutate((s) {
    if (s.chats.length >= maxLineUnreadTargets) return s;
    if (s.chats.any((c) => c.chatId == chat.chatId)) return s;
    return s.copyWith(chats: [...s.chats, chat]);
  });

  Future<void> removeChat(String chatId) => mutate(
    (s) => s.copyWith(
      chats: [
        for (final c in s.chats)
          if (c.chatId != chatId) c,
      ],
    ),
  );

  Future<void> setIncludeBody({required bool includeBody}) =>
      mutate((s) => s.copyWith(includeBody: includeBody));

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, LineUnreadSettings value) =>
      prefs.setString(lineUnreadSettingsJsonKey, jsonEncode(value.toJson()));
}
