import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';

/// The names of the conversations the app has been told about while it has
/// been running, by chat id. Kept in memory only: a conversation's name is
/// another person's group name, so it is never written to storage (nor
/// exported, nor swept up by Android's backup). After a restart a name shows
/// again once the add-on reports the conversation.
final lineUnreadNamesProvider =
    NotifierProvider<LineUnreadNames, Map<String, String>>(
      LineUnreadNames.new,
    );

class LineUnreadNames extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  /// Remembers [title] for [chatId]; a missing title changes nothing.
  void learn(String chatId, String? title) {
    if (title == null || title.isEmpty || state[chatId] == title) return;
    state = {...state, chatId: title};
  }

  /// Remembers the title of every row that has one.
  void learnRows(Iterable<LineUnreadRow> rows) {
    var next = state;
    for (final row in rows) {
      final title = row.title;
      if (title == null || next[row.chatId] == title) continue;
      if (identical(next, state)) next = {...state};
      next[row.chatId] = title;
    }
    if (!identical(next, state)) state = next;
  }
}

/// What to call a conversation: its [title] if known, otherwise a stand-in
/// that still tells two apart by the end of their ids.
String lineUnreadChatLabel(String chatId, {String? title}) {
  if (title != null && title.isNotEmpty) return title;
  final tail = chatId.length <= 4
      ? chatId
      : chatId.substring(chatId.length - 4);
  return '会話 …$tail';
}
