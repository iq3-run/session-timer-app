import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/schedule/session_schedule_book.dart';
import 'package:session_timer/features/schedule/session_schedule_set_dialogs.dart';

/// Chips for switching between 組. With [manage] it also offers "＋" to add
/// one and a menu to rename / delete the active one; without it (the
/// read-only schedule screen) the chips only switch. The chips scroll
/// sideways when they don't fit, so a long list never overflows a narrow
/// portrait screen.
///
/// Draws nothing while there is only one 組 and [manage] is off: a lone chip
/// would be noise on the read-only screen for anyone who never uses 組.
class SessionScheduleSetSelector extends ConsumerWidget {
  const SessionScheduleSetSelector({super.key, this.manage = false});

  final bool manage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(sessionEventControllerProvider).value;
    if (book == null || (!manage && book.sets.length < 2)) {
      return const SizedBox.shrink();
    }
    final notifier = ref.read(sessionEventControllerProvider.notifier);
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final set in book.sets)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('selectScheduleSet_${set.id}'),
                      label: Text(set.name),
                      selected: set.id == book.activeId,
                      onSelected: (_) => notifier.selectSet(set.id),
                    ),
                  ),
                if (manage)
                  ActionChip(
                    key: const Key('addScheduleSet'),
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('組を追加'),
                    onPressed: () => _addSet(context, ref),
                  ),
              ],
            ),
          ),
        ),
        if (manage)
          PopupMenuButton<_SetMenuAction>(
            key: const Key('scheduleSetMenu'),
            tooltip: '組の操作',
            onSelected: (action) => switch (action) {
              _SetMenuAction.rename => _renameSet(context, ref, book),
              _SetMenuAction.remove => _removeSet(context, ref, book),
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                key: Key('renameScheduleSet'),
                value: _SetMenuAction.rename,
                child: Text('名前を変更'),
              ),
              PopupMenuItem(
                key: const Key('removeScheduleSet'),
                value: _SetMenuAction.remove,
                // The last 組 can't go: there must always be one to hold
                // dates.
                enabled: book.sets.length > 1,
                child: const Text('この組を削除'),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _addSet(BuildContext context, WidgetRef ref) async {
    final name = await promptScheduleSetName(
      context,
      title: '組を追加',
      initial: '',
      hint: '空欄なら #1, #2… の順で名前を付けます',
      allowEmpty: true,
    );
    if (name == null) return;
    await ref.read(sessionEventControllerProvider.notifier).addSet(name: name);
  }

  Future<void> _renameSet(
    BuildContext context,
    WidgetRef ref,
    SessionScheduleBook book,
  ) async {
    final name = await promptScheduleSetName(
      context,
      title: '組の名前を変更',
      initial: book.active.name,
    );
    if (name == null) return;
    await ref
        .read(sessionEventControllerProvider.notifier)
        .renameSet(book.activeId, name);
  }

  Future<void> _removeSet(
    BuildContext context,
    WidgetRef ref,
    SessionScheduleBook book,
  ) async {
    final confirmed = await confirmRemoveScheduleSet(
      context,
      name: book.active.name,
      eventCount: book.active.events.length,
    );
    if (!confirmed) return;
    await ref
        .read(sessionEventControllerProvider.notifier)
        .removeSet(book.activeId);
  }
}

enum _SetMenuAction { rename, remove }
