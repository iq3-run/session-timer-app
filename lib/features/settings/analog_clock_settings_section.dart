import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';

String _sourceLabel(DialSource source) => switch (source) {
  DialSource.completion => '完了時刻までの残り',
  DialSource.timer => 'タイマーの残り',
  DialSource.stopwatch => 'ストップウォッチの経過',
};

/// The analog clock settings: whether to show it, and for each thing it
/// draws (completion time, timer, stopwatch) whether the arc is filled and in
/// what colour. The caller owns the persisted [settings].
class AnalogClockSettingsSection extends StatelessWidget {
  const AnalogClockSettingsSection({
    required this.settings,
    required this.onEnabledChanged,
    required this.onFilledChanged,
    required this.onColorChanged,
    super.key,
  });

  final AnalogClockSettings settings;
  final ValueChanged<bool> onEnabledChanged;
  final void Function(DialSource source, {required bool filled})
  onFilledChanged;
  final void Function(DialSource source, int color) onColorChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'アナログ時計',
      children: [
        SettingsRowContainer(
          verticalPadding: 4,
          children: [
            Expanded(
              child: MergeSemantics(
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'デジタル時計の代わりに表示する',
                        style: TextStyle(color: SessionTimerColors.white),
                      ),
                    ),
                    Switch(
                      key: const Key('analogClockToggle'),
                      value: settings.enabled,
                      onChanged: onEnabledChanged,
                      activeThumbColor: SessionTimerColors.amber,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const Text(
          '内側から時・分・秒の 3 層に、残り時間と経過時間を弧で表します。',
          style: TextStyle(color: SessionTimerColors.muted, fontSize: 12),
        ),
        for (final source in DialSource.values)
          _SourceStyleRow(
            source: source,
            style: settings.styleOf(source),
            onFilledChanged: (filled) =>
                onFilledChanged(source, filled: filled),
            onColorChanged: (color) => onColorChanged(source, color),
          ),
      ],
    );
  }
}

class _SourceStyleRow extends StatelessWidget {
  const _SourceStyleRow({
    required this.source,
    required this.style,
    required this.onFilledChanged,
    required this.onColorChanged,
  });

  final DialSource source;
  final DialSourceStyle style;
  final ValueChanged<bool> onFilledChanged;
  final ValueChanged<int> onColorChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _sourceLabel(source),
                    style: const TextStyle(color: SessionTimerColors.white),
                  ),
                ),
                const Text(
                  '塗りつぶす',
                  style: TextStyle(
                    color: SessionTimerColors.muted,
                    fontSize: 12,
                  ),
                ),
                Switch(
                  key: Key('analogFill_${source.name}'),
                  value: style.filled,
                  onChanged: onFilledChanged,
                  activeThumbColor: SessionTimerColors.amber,
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final color in analogClockPalette)
                _ColorSwatch(
                  key: Key('analogColor_${source.name}_$color'),
                  color: color,
                  selected: style.color == color,
                  label: [
                    '${_sourceLabel(source)}の色:',
                    analogClockColorNames[color],
                  ].join(' '),
                  onTap: () => onColorChanged(color),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.selected,
    required this.label,
    required this.onTap,
    super.key,
  });

  final int color;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Color(color),
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? SessionTimerColors.white
                      : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
