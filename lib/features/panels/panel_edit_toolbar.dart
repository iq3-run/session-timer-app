import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/orientation_toggle_button.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layout_editing.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_timers.dart';

/// The header button that starts editing the layout.
class PanelEditButton extends ConsumerWidget {
  const PanelEditButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        key: const Key('panelEditButton'),
        tooltip: 'パネルの配置を編集',
        icon: const Icon(
          Icons.dashboard_customize_outlined,
          color: SessionTimerColors.muted,
        ),
        onPressed: () =>
            ref.read(panelEditModeProvider.notifier).set(editing: true),
      ),
    );
  }
}

/// Shown in place of the header buttons while editing (so the grid keeps the
/// size it has in normal use and the cells line up with what will be seen):
/// which orientation's layout this is, the whole-layout actions (add a panel,
/// start over from a preset), and the button that ends editing.
class PanelEditToolbar extends ConsumerWidget {
  const PanelEditToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orientation = panelOrientationOf(context);
    final layout =
        (ref.watch(panelLayoutsControllerProvider).value ?? defaultPanelLayouts)
            .of(orientation);
    final name = switch (orientation) {
      PanelOrientation.portrait => '縦画面',
      PanelOrientation.landscape => '横画面',
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            '$nameの配置を編集中',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SessionTimerColors.muted,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(
          width: kMinInteractiveDimension,
          child: OrientationToggleButton(),
        ),
        _ToolbarButton(
          key: const Key('panelAddButton'),
          icon: Icons.add,
          tooltip: 'パネルを追加',
          onPressed: () => _add(context, ref, orientation, layout),
        ),
        _ToolbarButton(
          key: const Key('panelPresetButton'),
          icon: Icons.restart_alt,
          tooltip: '初期配置に戻す',
          onPressed: () => _choosePreset(context, ref, orientation),
        ),
        _ToolbarButton(
          key: const Key('panelEditDoneButton'),
          icon: Icons.check,
          tooltip: '配置の編集を終える',
          color: SessionTimerColors.amber,
          onPressed: () =>
              ref.read(panelEditModeProvider.notifier).set(editing: false),
        ),
      ],
    );
  }

  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    PanelOrientation orientation,
    PanelLayout layout,
  ) async {
    final kind = await showModalBottomSheet<PanelKind>(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final kind in PanelKind.values)
                if (kind.isAvailableHere)
                  _AddOption(
                    kind: kind,
                    enabled: layout.nextNumber(kind) != null,
                  ),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !context.mounted) return;
    final added = addPanel(layout, kind);
    if (added == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('空きがありません。パネルを小さくするか削除してください')),
      );
      return;
    }
    await ref
        .read(panelLayoutsControllerProvider.notifier)
        .setLayout(orientation, added);
  }

  Future<void> _choosePreset(
    BuildContext context,
    WidgetRef ref,
    PanelOrientation orientation,
  ) async {
    final analog = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('初期配置に戻す'),
        children: [
          SimpleDialogOption(
            key: const Key('panelPresetStandard'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('標準（デジタル時計）'),
          ),
          SimpleDialogOption(
            key: const Key('panelPresetAnalog'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('アナログ時計つき'),
          ),
        ],
      ),
    );
    // The screen may have gone while the dialog was open.
    if (analog == null || !context.mounted) return;
    final preset = switch (orientation) {
      PanelOrientation.portrait =>
        analog ? defaultPortraitAnalogLayout : defaultPortraitLayout,
      PanelOrientation.landscape =>
        analog ? defaultLandscapeAnalogLayout : defaultLandscapeLayout,
    };
    await ref
        .read(panelTimersProvider)
        .replaceLayout(context, orientation, preset);
  }
}

class _AddOption extends StatelessWidget {
  const _AddOption({required this.kind, required this.enabled});

  final PanelKind kind;

  /// False when the layout already holds as many as it can.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? SessionTimerColors.white : SessionTimerColors.muted;
    return ListTile(
      key: Key('panelAddOption_${kind.id}'),
      enabled: enabled,
      title: Text(kind.label, style: TextStyle(color: color)),
      subtitle: enabled
          ? null
          : Text(
              '置けるのは${kind.maxNumber}枚までです',
              style: TextStyle(color: color, fontSize: 12),
            ),
      onTap: () => Navigator.of(context).pop(kind),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color = SessionTimerColors.muted,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: kMinInteractiveDimension,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: color),
        onPressed: onPressed,
      ),
    );
  }
}
