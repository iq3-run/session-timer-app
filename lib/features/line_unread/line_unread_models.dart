import 'package:flutter/foundation.dart';

/// Where the link to the LINE unread add-on stands. The app shows a different
/// hint for each, so they are kept apart.
enum LineUnreadStatus {
  /// This platform cannot run the add-on (anything but Android).
  unsupported,

  /// The add-on is not installed.
  addonNotInstalled,

  /// The add-on is installed but the app cannot reach it (not bound yet, the
  /// bind was refused — e.g. a different signing key — or it went away).
  notConnected,

  /// The add-on speaks a protocol version this app does not.
  incompatible,

  /// The add-on works, but notification access is off.
  accessNotGranted,

  /// Connected, but no conversation is chosen to watch.
  noTargets,

  /// Counts are flowing.
  ready,
}

/// One watched conversation, as the add-on reports it.
@immutable
class LineUnreadRow {
  const LineUnreadRow({
    required this.chatId,
    this.title,
    this.count = 0,
    this.countIsLowerBound = false,
    this.latestSender,
    this.latestText,
    this.latestAt,
  });

  /// A missing or malformed field degrades to its default; a row with no
  /// chat id is useless and yields null.
  static LineUnreadRow? fromMap(Map<Object?, Object?> map) {
    final chatId = map['chatId'];
    if (chatId is! String || chatId.isEmpty) return null;
    final count = map['count'];
    final at = map['latestAtMs'];
    return LineUnreadRow(
      chatId: chatId,
      title: _nonEmptyString(map['title']),
      count: count is int && count > 0 ? count : 0,
      countIsLowerBound: map['countIsLowerBound'] == true,
      latestSender: _nonEmptyString(map['latestSender']),
      latestText: _nonEmptyString(map['latestText']),
      latestAt: at is int
          ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true)
          : null,
    );
  }

  final String chatId;

  /// The conversation's name; null if the add-on has not seen it yet.
  final String? title;
  final int count;

  /// True when messages from before the add-on saw the conversation may be
  /// missing, so [count] is "at least".
  final bool countIsLowerBound;

  /// Only set when the app asked for the body.
  final String? latestSender;
  final String? latestText;
  final DateTime? latestAt;

  @override
  bool operator ==(Object other) =>
      other is LineUnreadRow &&
      other.chatId == chatId &&
      other.title == title &&
      other.count == count &&
      other.countIsLowerBound == countIsLowerBound &&
      other.latestSender == latestSender &&
      other.latestText == latestText &&
      other.latestAt == latestAt;

  @override
  int get hashCode => Object.hash(
    chatId,
    title,
    count,
    countIsLowerBound,
    latestSender,
    latestText,
    latestAt,
  );
}

/// What the app currently knows about the link and the counts.
@immutable
class LineUnreadSnapshot {
  const LineUnreadSnapshot(this.status, [this.rows = const []]);

  /// Decodes what the platform side sends. Anything unrecognised becomes
  /// [LineUnreadStatus.notConnected] rather than throwing.
  factory LineUnreadSnapshot.fromMap(Map<Object?, Object?> map) {
    final status = switch (map['status']) {
      'unsupported' => LineUnreadStatus.unsupported,
      'addonNotInstalled' => LineUnreadStatus.addonNotInstalled,
      'incompatible' => LineUnreadStatus.incompatible,
      'accessNotGranted' => LineUnreadStatus.accessNotGranted,
      'noTargets' => LineUnreadStatus.noTargets,
      'ready' => LineUnreadStatus.ready,
      _ => LineUnreadStatus.notConnected,
    };
    final raw = map['rows'];
    final rows = <LineUnreadRow>[
      if (raw is List)
        for (final item in raw)
          if (item is Map) ?LineUnreadRow.fromMap(item),
    ];
    return LineUnreadSnapshot(
      status,
      status == LineUnreadStatus.ready ? rows : const [],
    );
  }

  final LineUnreadStatus status;
  final List<LineUnreadRow> rows;

  /// The same snapshot with every row's sender and text removed, for when
  /// the body is switched off: what was already received is not shown on.
  LineUnreadSnapshot withoutBody() => LineUnreadSnapshot(status, [
    for (final row in rows)
      LineUnreadRow(
        chatId: row.chatId,
        title: row.title,
        count: row.count,
        countIsLowerBound: row.countIsLowerBound,
        latestAt: row.latestAt,
      ),
  ]);

  /// Whether any row carries a sender or text.
  bool get hasBody =>
      rows.any((r) => r.latestSender != null || r.latestText != null);

  /// The row for [chatId], or null.
  LineUnreadRow? rowFor(String chatId) {
    for (final row in rows) {
      if (row.chatId == chatId) return row;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is LineUnreadSnapshot &&
      other.status == status &&
      _sameRows(other.rows, rows);

  @override
  int get hashCode => Object.hash(status, Object.hashAll(rows));
}

bool _sameRows(List<LineUnreadRow> a, List<LineUnreadRow> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A conversation the add-on has seen, offered when choosing what to watch.
@immutable
class LineCandidate {
  const LineCandidate({required this.chatId, this.title, this.count = 0});

  static LineCandidate? fromMap(Map<Object?, Object?> map) {
    final chatId = map['chatId'];
    if (chatId is! String || chatId.isEmpty) return null;
    final count = map['count'];
    return LineCandidate(
      chatId: chatId,
      title: _nonEmptyString(map['title']),
      count: count is int && count > 0 ? count : 0,
    );
  }

  final String chatId;
  final String? title;
  final int count;
}

String? _nonEmptyString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;
