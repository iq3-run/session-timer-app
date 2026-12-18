import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';

/// The "自動で暗くする" switch and its two second counts. [settings] and the
/// callbacks are supplied by the caller, which owns the persisted values.
/// The count fields only call back with a valid in-range number.
class AutoDimSettingsSection extends StatelessWidget {
  const AutoDimSettingsSection({
    required this.settings,
    required this.onToggle,
    required this.onDelayChanged,
    required this.onLeadChanged,
    super.key,
  });

  final AutoDimSettings settings;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onDelayChanged;
  final ValueChanged<int> onLeadChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: '自動で暗くする',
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
                        '操作がないと画面を暗くする',
                        style: TextStyle(color: SessionTimerColors.white),
                      ),
                    ),
                    Switch(
                      key: const Key('autoDimToggle'),
                      value: settings.enabled,
                      onChanged: onToggle,
                      activeThumbColor: SessionTimerColors.amber,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        _SecondsField(
          fieldKey: const Key('autoDimDelayField'),
          label: '暗くなるまで（秒）',
          value: settings.delaySeconds,
          min: minAutoDimDelaySeconds,
          max: maxAutoDimDelaySeconds,
          enabled: settings.enabled,
          onChanged: onDelayChanged,
        ),
        _SecondsField(
          fieldKey: const Key('autoDimLeadField'),
          label: 'フラッシュの何秒前に明るくする（秒）',
          value: settings.leadSeconds,
          min: minAutoDimLeadSeconds,
          max: maxAutoDimLeadSeconds,
          enabled: settings.enabled,
          onChanged: onLeadChanged,
        ),
        const Text(
          '画面に触れる、またはフラッシュの前に明るくなります。暗い間の最初の'
          'タップは、画面を明るくするだけで、ボタンは押されません。',
          style: TextStyle(color: SessionTimerColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _SecondsField extends StatefulWidget {
  const _SecondsField({
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onChanged,
  });

  final Key fieldKey;
  final String label;
  final int value;
  final int min;
  final int max;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  State<_SecondsField> createState() => _SecondsFieldState();
}

class _SecondsFieldState extends State<_SecondsField> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.value}',
  );
  final _focusNode = FocusNode();
  Timer? _saveTimer;
  bool _invalid = false;

  // The persisted value only becomes known once its controller finishes
  // loading (usually after this widget's first frame): follow it until the
  // user starts typing, then leave their text alone.
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    // Saved shortly after typing stops, when focus leaves, and when the
    // field goes away — not on every keystroke: typing "30" must not save 3
    // on the way.
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _SecondsField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_edited && widget.value != oldWidget.value) {
      _controller.text = '${widget.value}';
    }
    // A locked field must not keep showing an error.
    if (!widget.enabled && _invalid) _invalid = false;
  }

  @override
  void dispose() {
    // A value typed just before the sheet was dismissed.
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      final seconds = _validSeconds();
      if (seconds != null) widget.onChanged(seconds);
    }
    _saveTimer?.cancel();
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  int? _validSeconds() {
    final seconds = int.tryParse(_controller.text);
    final valid =
        seconds != null && seconds >= widget.min && seconds <= widget.max;
    return valid ? seconds : null;
  }

  void _onChanged(String _) {
    _edited = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _commit);
  }

  /// Saves a valid in-range number; otherwise shows the error and keeps the
  /// saved value.
  void _commit() {
    _saveTimer?.cancel();
    final seconds = _validSeconds();
    if (_invalid == (seconds != null)) {
      setState(() => _invalid = seconds == null);
    }
    if (seconds == null) return;
    // Saved: follow the stored value again.
    _edited = false;
    widget.onChanged(seconds);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.label,
              style: TextStyle(
                color: widget.enabled
                    ? SessionTimerColors.white
                    : SessionTimerColors.muted,
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: TextField(
              key: widget.fieldKey,
              controller: _controller,
              focusNode: _focusNode,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.end,
              style: const TextStyle(color: SessionTimerColors.white),
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: '${widget.min}〜${widget.max}',
                errorText: _invalid ? '範囲外（${widget.min}〜${widget.max}）' : null,
              ),
              onChanged: _onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
