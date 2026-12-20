import 'dart:async';

import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';

/// A stand-in for the platform link: records what the app asks of it and lets
/// a test push snapshots.
class FakeLineUnreadBridge implements LineUnreadBridge {
  FakeLineUnreadBridge({this.supported = true});

  final bool supported;
  final _controller = StreamController<LineUnreadSnapshot>.broadcast();

  /// `connect` calls, in order: the chat ids and `includeBody` of each.
  final connects = <({List<String> chatIds, bool includeBody})>[];

  /// The `messageLimit` of each `connect`, in the same order.
  final messageLimits = <int>[];
  int disconnects = 0;
  Object? connectError;

  /// Every `connect` and `disconnect`, in the order they were called.
  final order = <String>[];
  bool installed = true;
  List<LineCandidate> candidates = const [];
  Exception? candidatesError;

  /// The `chatId` of each `openChat`, in order.
  final opened = <String>[];
  LineOpenResult openResult = LineOpenResult.chat;

  /// The `chatId` of each `markRead`, in order.
  final markedRead = <String>[];

  /// When set, `openChat` waits for it before answering.
  Future<void>? openGate;

  void push(LineUnreadSnapshot snapshot) => _controller.add(snapshot);

  void pushError(Object error) => _controller.addError(error);

  @override
  bool get isSupported => supported;

  @override
  Stream<LineUnreadSnapshot> get snapshots => _controller.stream;

  @override
  Future<bool> isAddonInstalled() async => installed;

  @override
  Future<void> connect({
    required List<String> chatIds,
    required bool includeBody,
    int messageLimit = 1,
  }) async {
    messageLimits.add(messageLimit);
    connects.add((chatIds: List.of(chatIds), includeBody: includeBody));
    order.add('connect');
    final error = connectError;
    // ignore: only_throw_errors, a test needs to throw an Error too.
    if (error != null) throw error;
  }

  @override
  Future<void> disconnect() async {
    disconnects++;
    order.add('disconnect');
  }

  @override
  Future<List<LineCandidate>> listCandidates() async {
    final error = candidatesError;
    if (error != null) throw error;
    return candidates;
  }

  @override
  Future<LineOpenResult> openChat(String chatId) async {
    opened.add(chatId);
    await openGate;
    return openResult;
  }

  @override
  Future<void> markRead(String chatId) async {
    markedRead.add(chatId);
  }
}
