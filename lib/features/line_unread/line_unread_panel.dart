import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_names.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';

/// How many LINE messages are waiting in the conversations chosen in the
/// panel's settings, as counted by the separate add-on app (Android only).
/// When the link is not working it says why instead.
class LineUnreadPanel extends ConsumerWidget {
  const LineUnreadPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(lineUnreadControllerProvider);
    final settings =
        ref.watch(lineUnreadSettingsControllerProvider).value ??
        const LineUnreadSettings();
    final names = ref.watch(lineUnreadNamesProvider);
    return Container(
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: SessionTimerColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'LINE 未読',
            textAlign: TextAlign.center,
            style: SessionTimerTextStyles.label,
          ),
          const SizedBox(height: 6),
          if (snapshot.status == LineUnreadStatus.ready)
            for (final chatId in settings.chatIds)
              _ChatRow(
                key: Key('lineUnreadRow_$chatId'),
                chatId: chatId,
                row: snapshot.rowFor(chatId),
                knownName: names[chatId],
                settings: settings,
              )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                // Until the add-on has answered, the state still says "nothing
                // chosen" even when something is: don't tell the user that.
                snapshot.status == LineUnreadStatus.noTargets &&
                        settings.chatIds.isNotEmpty
                    ? 'つないでいます…'
                    : lineUnreadStatusMessage(snapshot.status),
                key: const Key('lineUnreadStatusMessage'),
                textAlign: TextAlign.center,
                style: SessionTimerTextStyles.label,
              ),
            ),
        ],
      ),
    );
  }
}

/// What to tell the user while the link is not delivering counts.
String lineUnreadStatusMessage(LineUnreadStatus status) => switch (status) {
  LineUnreadStatus.unsupported => 'この端末では使えません（Android のみ）',
  LineUnreadStatus.addonNotInstalled => 'LINE 未読アドオンが入っていません',
  LineUnreadStatus.notConnected => 'アドオンにつながっていません',
  LineUnreadStatus.incompatible => 'アドオンのバージョンが合いません。アドオンを更新してください',
  LineUnreadStatus.accessNotGranted => 'アドオンを開いて、通知へのアクセスを許可してください',
  LineUnreadStatus.noTargets => '見る会話が選ばれていません。編集モードの歯車から選べます',
  LineUnreadStatus.ready => '',
};

/// The message lines to show under a conversation: the newest one, or, with
/// [LineBodyScope.all], every message the add-on sent, newest first (so the
/// first lines, which are what fits without scrolling, are the latest).
List<String> lineUnreadBodyLines(
  LineUnreadRow? row,
  LineUnreadSettings settings,
) {
  if (row == null) return const [];
  // An add-on that sends only the latest sender and text (no list) still shows.
  final messages = row.messages.isNotEmpty
      ? row.messages
      : [
          if (row.latestSender != null || row.latestText != null)
            LineMessage(sender: row.latestSender, text: row.latestText),
        ];
  final shown = settings.bodyScope == LineBodyScope.all
      ? messages.reversed
      : messages.reversed.take(1);
  return [
    for (final message in shown)
      if (message.line.isNotEmpty) message.line,
  ];
}

/// "約 3 件" / "3 件以上" / "なし".
String lineUnreadCountText(LineUnreadRow? row) {
  if (row == null || row.count == 0) return 'なし';
  return row.countIsLowerBound ? '${row.count} 件以上' : '約 ${row.count} 件';
}

// Chats being opened right now: a second tap meanwhile would start LINE twice.
final _opening = <String>{};

/// Opens LINE at [chatId] and says so when it could not.
Future<void> openLineChat(
  BuildContext context,
  WidgetRef ref,
  String chatId,
) async {
  if (!_opening.add(chatId)) return;
  try {
    final bridge = ref.read(lineUnreadBridgeProvider);
    final result = await bridge.openChat(chatId);
    if (result == LineOpenResult.unavailable) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('LINE を開けませんでした')));
      }
    } else {
      // The user is going to read it: only now does the count start again.
      await bridge.markRead(chatId);
    }
  } finally {
    _opening.remove(chatId);
  }
}

/// Takes [chatId] as read without opening LINE.
Future<void> markLineRead(
  BuildContext context,
  WidgetRef ref,
  String chatId,
) async {
  unawaited(HapticFeedback.mediumImpact());
  await ref.read(lineUnreadBridgeProvider).markRead(chatId);
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('既読にしました'),
        duration: Duration(seconds: 2),
      ),
    );
  }
}

class _ChatRow extends ConsumerWidget {
  const _ChatRow({
    required this.chatId,
    required this.row,
    required this.knownName,
    required this.settings,
    super.key,
  });

  final String chatId;
  final LineUnreadRow? row;
  final String? knownName;
  final LineUnreadSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = lineUnreadChatLabel(chatId, title: row?.title ?? knownName);
    final count = lineUnreadCountText(row);
    final lines = settings.includeBody
        ? lineUnreadBodyLines(row, settings)
        : const <String>[];
    final full = settings.longText == LineLongText.full;
    // One tappable thing for a screen reader: name, count and messages, then
    // "button, opens LINE".
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: 'LINE を開く。長押しで既読にする',
        child: InkWell(
          onTap: () => openLineChat(context, ref, chatId),
          onLongPress: () => markLineRead(context, ref, chatId),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Read as one thing ("グループA 約 3 件"), not two.
                MergeSemantics(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SessionTimerTextStyles.label,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        count,
                        key: Key('lineUnreadCount_$chatId'),
                        style: SessionTimerTextStyles.label.copyWith(
                          color: row == null || row!.count == 0
                              ? null
                              : SessionTimerColors.amber,
                          fontWeight: row == null || row!.count == 0
                              ? null
                              : FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final (i, line) in lines.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
                    child: Text(
                      line,
                      key: Key(
                        i == 0
                            ? 'lineUnreadBody_$chatId'
                            : 'lineUnreadBody_${chatId}_$i',
                      ),
                      // The panel scrolls, so the whole text can be shown.
                      maxLines: full ? null : 1,
                      overflow: full
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: SessionTimerTextStyles.label.copyWith(
                        color: SessionTimerColors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
