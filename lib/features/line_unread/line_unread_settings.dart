import 'package:flutter/foundation.dart';

/// How many conversations the panel can watch at once.
const maxLineUnreadTargets = 3;

/// A conversation chosen to watch. The name is kept only to label the choice
/// before the add-on has reported it (it can be missing after a restart).
@immutable
class WatchedChat {
  const WatchedChat({required this.chatId, required this.name});

  static WatchedChat? fromJson(Object? json) {
    if (json is! Map) return null;
    final chatId = json['chatId'];
    final name = json['name'];
    if (chatId is! String || chatId.isEmpty) return null;
    return WatchedChat(chatId: chatId, name: name is String ? name : '');
  }

  final String chatId;
  final String name;

  Map<String, Object> toJson() => {'chatId': chatId, 'name': name};

  WatchedChat copyWith({String? name}) =>
      WatchedChat(chatId: chatId, name: name ?? this.name);

  @override
  bool operator ==(Object other) =>
      other is WatchedChat && other.chatId == chatId && other.name == name;

  @override
  int get hashCode => Object.hash(chatId, name);
}

/// The LINE unread panel's settings. They stay on this device: the watched
/// conversations' names are other people's group names, so they are not part
/// of the settings export.
@immutable
class LineUnreadSettings {
  const LineUnreadSettings({this.chats = const [], this.includeBody = false});

  /// A bad entry is dropped and the rest kept; over-long lists are cut.
  factory LineUnreadSettings.fromJson(Map<String, dynamic> json) {
    final raw = json['chats'];
    final seen = <String>{};
    final chats = <WatchedChat>[
      if (raw is List)
        for (final item in raw)
          if (WatchedChat.fromJson(item) case final chat?)
            if (seen.add(chat.chatId)) chat,
    ].take(maxLineUnreadTargets).toList();
    return LineUnreadSettings(
      chats: chats,
      includeBody: json['includeBody'] == true,
    );
  }

  final List<WatchedChat> chats;

  /// Whether the panel also shows the latest sender and text. OFF by default.
  final bool includeBody;

  List<String> get chatIds => [for (final c in chats) c.chatId];

  LineUnreadSettings copyWith({List<WatchedChat>? chats, bool? includeBody}) =>
      LineUnreadSettings(
        chats: chats ?? this.chats,
        includeBody: includeBody ?? this.includeBody,
      );

  Map<String, dynamic> toJson() => {
    'chats': [for (final c in chats) c.toJson()],
    'includeBody': includeBody,
  };

  @override
  bool operator ==(Object other) =>
      other is LineUnreadSettings &&
      other.includeBody == includeBody &&
      listEquals(other.chats, chats);

  @override
  int get hashCode => Object.hash(includeBody, Object.hashAll(chats));
}
