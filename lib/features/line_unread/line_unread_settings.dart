import 'package:flutter/foundation.dart';

/// How many conversations the panel can watch at once.
const maxLineUnreadTargets = 3;

/// The LINE unread panel's settings. They stay on this device and hold only
/// LINE's opaque conversation ids: the conversations' names are other
/// people's group names, so they are never stored (nor exported, nor swept up
/// by Android's backup). The panel learns the names from the add-on while it
/// runs (see `lineUnreadNamesProvider`).
@immutable
class LineUnreadSettings {
  const LineUnreadSettings({this.chatIds = const [], this.includeBody = false});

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
    );
  }

  final List<String> chatIds;

  /// Whether the panel also shows the latest sender and text. OFF by default.
  final bool includeBody;

  LineUnreadSettings copyWith({List<String>? chatIds, bool? includeBody}) =>
      LineUnreadSettings(
        chatIds: chatIds ?? this.chatIds,
        includeBody: includeBody ?? this.includeBody,
      );

  Map<String, dynamic> toJson() => {
    'chatIds': chatIds,
    'includeBody': includeBody,
  };

  @override
  bool operator ==(Object other) =>
      other is LineUnreadSettings &&
      other.includeBody == includeBody &&
      listEquals(other.chatIds, chatIds);

  @override
  int get hashCode => Object.hash(includeBody, Object.hashAll(chatIds));
}
