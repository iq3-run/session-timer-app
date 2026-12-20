import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/line_unread/line_unread_controller.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_names.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';

/// The LINE unread panel's settings, opened from the gear on the panel while
/// the layout is being edited: which conversations to watch and whether to
/// show the latest message.
class LineUnreadSettingsSheet extends ConsumerWidget {
  const LineUnreadSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => const LineUnreadSettingsSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(lineUnreadSettingsControllerProvider).value ??
        const LineUnreadSettings();
    final names = ref.watch(lineUnreadNamesProvider);
    final controller = ref.read(lineUnreadSettingsControllerProvider.notifier);
    final canAdd = settings.chatIds.length < maxLineUnreadTargets;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '見る会話（最大$maxLineUnreadTargets つ）',
                style: SessionTimerTextStyles.label,
              ),
              const SizedBox(height: 4),
              if (settings.chatIds.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '選ばれていません',
                    key: Key('lineUnreadNoChats'),
                    style: SessionTimerTextStyles.label,
                  ),
                ),
              for (final chatId in settings.chatIds)
                _WatchedTile(
                  chatId: chatId,
                  name: lineUnreadChatLabel(chatId, title: names[chatId]),
                  onRemove: () => controller.removeChat(chatId),
                ),
              const SizedBox(height: 4),
              OutlinedButton(
                key: const Key('lineUnreadAddButton'),
                onPressed: canAdd
                    ? () async {
                        final picked = await LineUnreadCandidatePicker.show(
                          context,
                          exclude: settings.chatIds.toSet(),
                        );
                        if (picked == null) return;
                        ref
                            .read(lineUnreadNamesProvider.notifier)
                            .learn(picked.chatId, picked.title);
                        await controller.addChat(picked.chatId);
                      }
                    : null,
                child: Text(canAdd ? '会話を追加' : '上限（$maxLineUnreadTargets つ）です'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('lineUnreadIncludeBody'),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: SessionTimerColors.amber,
                title: const Text(
                  '本文を表示',
                  style: TextStyle(color: SessionTimerColors.white),
                ),
                subtitle: const Text(
                  'メッセージの送信者と本文を出します（保存はされません）',
                  style: SessionTimerTextStyles.label,
                ),
                value: settings.includeBody,
                onChanged: (value) => controller.setIncludeBody(
                  includeBody: value,
                ),
              ),
              if (settings.includeBody) ...[
                _ChoiceRow<LineBodyScope>(
                  key: const Key('lineUnreadBodyScope'),
                  label: 'メッセージ',
                  value: settings.bodyScope,
                  options: const {
                    LineBodyScope.latest: '最新だけ',
                    LineBodyScope.all: 'すべて（新しい順）',
                  },
                  onChanged: controller.setBodyScope,
                ),
                _ChoiceRow<LineLongText>(
                  key: const Key('lineUnreadLongText'),
                  label: '長い文',
                  value: settings.longText,
                  options: const {
                    LineLongText.truncate: '1 行に省略する',
                    LineLongText.full: 'すべて出す',
                  },
                  onChanged: controller.setLongText,
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'すべて出すときは、パネルを上下にスクロールして読めます。'
                    'アドオンが覚えているのは、会話ごとに最新の '
                    '$maxLineUnreadMessages 件までで、通知が消えると忘れます。',
                    style: SessionTimerTextStyles.label,
                  ),
                ),
              ],
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '会話の名前は保存しません。アプリを再起動したあとは、'
                  'メッセージを受け取るまで名前の代わりに「会話 …○○○○」と出ることがあります。',
                  style: SessionTimerTextStyles.label,
                ),
              ),
              FilledButton(
                key: const Key('closeLineUnreadSettingsButton'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('閉じる'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WatchedTile extends StatelessWidget {
  const _WatchedTile({
    required this.chatId,
    required this.name,
    required this.onRemove,
  });

  final String chatId;
  final String name;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: Key('lineUnreadWatched_$chatId'),
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: SessionTimerColors.white),
          ),
        ),
        IconButton(
          key: Key('lineUnreadRemove_$chatId'),
          tooltip: '$nameを外す',
          icon: const Icon(Icons.close),
          color: SessionTimerColors.white,
          onPressed: onRemove,
        ),
      ],
    );
  }
}

/// Lists the conversations the add-on has seen, to pick one to watch.
class LineUnreadCandidatePicker extends ConsumerWidget {
  const LineUnreadCandidatePicker({required this.exclude, super.key});

  /// Conversations already watched; not offered again.
  final Set<String> exclude;

  static Future<LineCandidate?> show(
    BuildContext context, {
    required Set<String> exclude,
  }) {
    return showModalBottomSheet<LineCandidate>(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => LineUnreadCandidatePicker(exclude: exclude),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidates = ref.watch(lineUnreadCandidatesProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('会話を選ぶ', style: SessionTimerTextStyles.label),
              const SizedBox(height: 8),
              switch (candidates) {
                AsyncData(:final value) => _list(
                  context,
                  [
                    for (final c in value)
                      if (!exclude.contains(c.chatId)) c,
                  ],
                  anyHidden: value.any((c) => exclude.contains(c.chatId)),
                ),
                AsyncError(:final error) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      lineUnreadCandidateErrorMessage(error),
                      key: const Key('lineUnreadCandidatesError'),
                      style: SessionTimerTextStyles.label,
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const Key('lineUnreadCandidatesRetry'),
                      onPressed: () =>
                          ref.invalidate(lineUnreadCandidatesProvider),
                      child: const Text('再試行'),
                    ),
                  ],
                ),
                _ => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(
                      key: Key('lineUnreadCandidatesLoading'),
                    ),
                  ),
                ),
              },
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('lineUnreadCandidatesCancel'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('やめる'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    List<LineCandidate> candidates, {
    required bool anyHidden,
  }) {
    if (candidates.isEmpty) {
      return Text(
        anyHidden ? '追加できる会話がありません' : '会話が見つかりません。LINE でメッセージを受け取ると、ここに出ます。',
        key: const Key('lineUnreadCandidatesEmpty'),
        style: SessionTimerTextStyles.label,
      );
    }
    return Column(
      children: [
        for (final c in candidates)
          ListTile(
            key: Key('lineUnreadCandidate_${c.chatId}'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              lineUnreadChatLabel(c.chatId, title: c.title),
              style: const TextStyle(color: SessionTimerColors.white),
            ),
            onTap: () => Navigator.of(context).pop(c),
          ),
      ],
    );
  }
}

/// Explains why the add-on could not list conversations.
String lineUnreadCandidateErrorMessage(Object error) {
  if (error is PlatformException) {
    switch (error.code) {
      case 'addonNotInstalled':
        return 'LINE 未読アドオンが入っていません';
      case 'accessNotGranted':
        return 'アドオンを開いて、通知へのアクセスを許可してください';
      case 'incompatible':
        return 'アドオンのバージョンが合いません。アドオンを更新してください';
      case 'timeout':
        return 'アドオンから返事がありません';
    }
  }
  return 'アドオンにつながりませんでした';
}

/// A labelled choice between a few options, shown as a segmented button.
class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final void Function(T value) onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: SessionTimerTextStyles.label),
          const SizedBox(height: 4),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final entry in options.entries)
                ButtonSegment<T>(value: entry.key, label: Text(entry.value)),
            ],
            selected: {value},
            onSelectionChanged: (selection) => onChanged(selection.first),
          ),
        ],
      ),
    );
  }
}
