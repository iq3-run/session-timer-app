import 'package:flutter/foundation.dart';

/// How many conversations the panel can watch at once.
const maxLineUnreadTargets = 3;

/// The most messages asked of the add-on per conversation (it keeps no more).
const maxLineUnreadMessages = 20;

/// Which messages the panel shows under a conversation, when the body is on.
enum LineBodyScope {
  /// Only the newest one.
  latest('latest'),

  /// All the add-on kept (up to [maxLineUnreadMessages]), newest first.
  all('all');

  const LineBodyScope(this.id);

  final String id;

  static LineBodyScope fromId(Object? id) => values.firstWhere(
    (v) => v.id == id,
    orElse: () => latest,
  );
}

/// What the panel does with a message that does not fit on one line.
enum LineLongText {
  /// One line, cut with an ellipsis.
  truncate('truncate'),

  /// The whole text, over as many lines as it takes (the panel scrolls).
  full('full');

  const LineLongText(this.id);

  final String id;

  static LineLongText fromId(Object? id) => values.firstWhere(
    (v) => v.id == id,
    orElse: () => truncate,
  );
}

/// The LINE unread panel's settings. They stay on this device and hold only
/// LINE's opaque conversation ids: the conversations' names are other
/// people's group names, so they are never stored (nor exported, nor swept up
/// by Android's backup). The panel learns the names from the add-on while it
/// runs (see `lineUnreadNamesProvider`).
@immutable
class LineUnreadSettings {
  const LineUnreadSettings({
    this.chatIds = const [],
    this.includeBody = false,
    this.bodyScope = LineBodyScope.latest,
    this.longText = LineLongText.truncate,
  });

  /// A bad entry is dropped and the rest kept; duplicates and an over-long
  /// list are cut. Anything else in the stored JSON (such as a name written
  /// by an earlier build) is ignored.
  factory LineUnreadSettings.fromJson(Map<String, dynamic> json) {
    final raw = json['chatIds'];
    final seen = <String>{};
    final ids = <String>[
      if (raw is List)
        for (final item in raw)
          if (item is String && item.isNotEmpty && seen.add(item)) item,
    ].take(maxLineUnreadTargets).toList();
    return LineUnreadSettings(
      chatIds: ids,
      includeBody: json['includeBody'] == true,
      bodyScope: LineBodyScope.fromId(json['bodyScope']),
      longText: LineLongText.fromId(json['longText']),
    );
  }

  final List<String> chatIds;

  /// Whether the panel also shows the latest sender and text. OFF by default.
  final bool includeBody;

  /// Only the newest message, or all the add-on kept. Used when
  /// [includeBody] is on.
  final LineBodyScope bodyScope;

  /// One line per message, or the whole text. Used when [includeBody] is on.
  final LineLongText longText;

  /// How many messages to ask the add-on for per conversation.
  int get messageLimit =>
      includeBody && bodyScope == LineBodyScope.all ? maxLineUnreadMessages : 1;

  LineUnreadSettings copyWith({
    List<String>? chatIds,
    bool? includeBody,
    LineBodyScope? bodyScope,
    LineLongText? longText,
  }) => LineUnreadSettings(
    chatIds: chatIds ?? this.chatIds,
    includeBody: includeBody ?? this.includeBody,
    bodyScope: bodyScope ?? this.bodyScope,
    longText: longText ?? this.longText,
  );

  Map<String, dynamic> toJson() => {
    'chatIds': chatIds,
    'includeBody': includeBody,
    'bodyScope': bodyScope.id,
    'longText': longText.id,
  };

  @override
  bool operator ==(Object other) =>
      other is LineUnreadSettings &&
      other.includeBody == includeBody &&
      other.bodyScope == bodyScope &&
      other.longText == longText &&
      listEquals(other.chatIds, chatIds);

  @override
  int get hashCode =>
      Object.hash(includeBody, bodyScope, longText, Object.hashAll(chatIds));
}
