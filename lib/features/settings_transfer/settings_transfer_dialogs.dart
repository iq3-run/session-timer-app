import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_timers.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:session_timer/features/settings_transfer/settings_transfer_service.dart';

const _bodyStyle = TextStyle(color: SessionTimerColors.white, fontSize: 14);
const _mutedStyle = TextStyle(color: SessionTimerColors.muted, fontSize: 12);

Widget _title(String text) =>
    Text(text, style: const TextStyle(color: SessionTimerColors.white));

const _dataNote = 'スケジュールなどの予定が含まれるので、送り先に気をつけてください。';

/// Shows the text of an export, to copy.
class ExportSettingsDialog extends ConsumerStatefulWidget {
  const ExportSettingsDialog({super.key});

  @override
  ConsumerState<ExportSettingsDialog> createState() =>
      _ExportSettingsDialogState();
}

class _ExportSettingsDialogState extends ConsumerState<ExportSettingsDialog> {
  final Set<TransferGroup> _groups = TransferGroup.values.toSet();
  bool _copied = false;
  late Future<String> _text = _load();

  Future<String> _load() =>
      ref.read(settingsTransferServiceProvider).export(groups: Set.of(_groups));

  void _setGroup(TransferGroup group, {required bool on}) => setState(() {
    if (on) {
      _groups.add(group);
    } else {
      _groups.remove(group);
    }
    _copied = false;
    _text = _load();
  });

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Scrolls instead of overflowing on a short (landscape) screen.
      scrollable: true,
      backgroundColor: SessionTimerColors.panel,
      title: _title('設定を書き出す'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '内容をコピーして、メモなどで別の端末へ送り、そこで「取り込む」を'
            '押して貼り付けてください。',
            style: _bodyStyle,
          ),
          const SizedBox(height: 8),
          for (final group in TransferGroup.values)
            CheckboxListTile(
              key: Key('exportGroup_${group.jsonKey}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _groups.contains(group),
              onChanged: (v) => _setGroup(group, on: v ?? false),
              activeColor: SessionTimerColors.amber,
              title: Text(group.label, style: _bodyStyle),
            ),
          if (_groups.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '書き出す項目を1つ以上選んでください。',
                key: Key('exportNothingSelected'),
                style: TextStyle(color: SessionTimerColors.amber),
              ),
            )
          else
            FutureBuilder<String>(
              future: _text,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return Container(
                  key: const Key('exportPreview'),
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: SessionTimerColors.line),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      snapshot.data!,
                      style: const TextStyle(
                        color: SessionTimerColors.muted,
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Text(
            'ストップウォッチ・タイマー・完了時刻など、動作中の状態は'
            '含まれません。${_groups.contains(TransferGroup.data) ? _dataNote : ''}',
            style: _mutedStyle,
          ),
          if (_copied)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'コピーしました',
                key: Key('exportCopied'),
                style: TextStyle(color: SessionTimerColors.cyan),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('閉じる'),
        ),
        FutureBuilder<String>(
          future: _text,
          builder: (context, snapshot) => FilledButton(
            key: const Key('exportCopyButton'),
            onPressed: snapshot.hasData && _groups.isNotEmpty
                ? () => _copy(snapshot.data!)
                : null,
            child: const Text('コピー'),
          ),
        ),
      ],
    );
  }
}

/// Takes pasted text, shows what it holds, and applies it once confirmed.
class ImportSettingsDialog extends ConsumerStatefulWidget {
  const ImportSettingsDialog({super.key});

  @override
  ConsumerState<ImportSettingsDialog> createState() =>
      _ImportSettingsDialogState();
}

class _ImportSettingsDialogState extends ConsumerState<ImportSettingsDialog> {
  final _controller = TextEditingController();
  SettingsBundle? _bundle;
  String? _error;
  final _selected = <TransferGroup>{};
  bool _busy = false;

  /// What the import ended with; set once it has run.
  ImportResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _controller.text = text;
      _error = null;
    });
  }

  void _check() {
    final result = parseBundle(_controller.text);
    setState(() {
      _bundle = result.bundle;
      _error = result.error;
      _selected
        ..clear()
        ..addAll([
          for (final g in TransferGroup.values)
            if (result.bundle?.has(g) ?? false) g,
        ]);
    });
  }

  Future<void> _apply() async {
    final bundle = _bundle;
    if (bundle == null || _selected.isEmpty) return;
    setState(() => _busy = true);
    ImportResult result;
    try {
      result = await ref
          .read(settingsTransferServiceProvider)
          .apply(bundle, groups: _selected);
    } on Object {
      // The service reports storage errors itself; this is the unexpected.
      result = const ImportResult(failed: ['取り込み処理']);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return AlertDialog(
      scrollable: true,
      backgroundColor: SessionTimerColors.panel,
      title: _title('設定を取り込む'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result != null)
            ..._resultBody(result)
          else if (_bundle case final bundle?)
            ..._previewBody(bundle)
          else
            ..._pasteBody(),
        ],
      ),
      actions: _actions(result),
    );
  }

  List<Widget> _pasteBody() => [
    const Text(
      '別の端末で「書き出す」でコピーした内容を、貼り付けてください。',
      style: _bodyStyle,
    ),
    const SizedBox(height: 8),
    TextField(
      key: const Key('importTextField'),
      controller: _controller,
      minLines: 4,
      maxLines: 6,
      onChanged: (_) => setState(() => _error = null),
      style: const TextStyle(
        color: SessionTimerColors.white,
        fontFamily: 'monospace',
        fontSize: 11,
      ),
      decoration: const InputDecoration(
        hintText: 'ここに貼り付け',
        hintStyle: TextStyle(color: SessionTimerColors.muted),
        border: OutlineInputBorder(),
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const Key('importPasteButton'),
        onPressed: _paste,
        child: const Text('クリップボードから貼り付け'),
      ),
    ),
    if (_error case final error?)
      Text(
        error,
        key: const Key('importError'),
        style: const TextStyle(color: SessionTimerColors.red),
      ),
  ];

  List<Widget> _previewBody(SettingsBundle bundle) => [
    if (bundle.exportedAt case final at?)
      Text('書き出した日時: ${_formatDateTime(at)}', style: _mutedStyle),
    const SizedBox(height: 4),
    for (final group in TransferGroup.values)
      if (bundle.has(group)) _groupPreview(bundle, group),
    const SizedBox(height: 8),
    const Text(
      '選んだ項目は、この端末の今の内容を置き換えます。',
      key: Key('importReplaceNote'),
      style: TextStyle(color: SessionTimerColors.amber, fontSize: 13),
    ),
    if (_timersStoppedBy(bundle) case final titles when titles.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          '動作中の${titles.map((t) => '「$t」').join()}は、取り込む配置にパネルが'
          'ないため、停止します。',
          key: const Key('importStopsTimersNote'),
          style: const TextStyle(color: SessionTimerColors.amber, fontSize: 13),
        ),
      ),
  ];

  List<String> _timersStoppedBy(SettingsBundle bundle) {
    final settings = bundle.settings;
    if (settings == null || !_selected.contains(TransferGroup.settings)) {
      return const [];
    }
    return ref
        .read(panelTimersProvider)
        .titlesStoppedBy(panelLayoutsFromJson(settings[panelLayoutsJsonKey]));
  }

  Widget _groupPreview(SettingsBundle bundle, TransferGroup group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: Key('importGroup_${group.jsonKey}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _selected.contains(group),
          onChanged: (on) => setState(() {
            if (on ?? false) {
              _selected.add(group);
            } else {
              _selected.remove(group);
            }
          }),
          activeColor: SessionTimerColors.amber,
          title: Text(group.label, style: _bodyStyle),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 40, bottom: 8),
          child: Text(
            describeGroup(bundle, group).join('、'),
            style: _mutedStyle,
          ),
        ),
      ],
    );
  }

  List<Widget> _resultBody(ImportResult result) => [
    if (result.ok)
      const Text(
        '取り込みました。',
        key: Key('importDone'),
        style: TextStyle(color: SessionTimerColors.cyan),
      )
    else ...[
      const Text(
        '保存できなかったため、取り込みをやめました。',
        key: Key('importFailed'),
        style: TextStyle(color: SessionTimerColors.red),
      ),
      const SizedBox(height: 4),
      Text('書き込めなかった項目: ${result.failed.join('、')}', style: _mutedStyle),
      if (result.notRestored.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          '元に戻せなかった項目: ${result.notRestored.join('、')}。内容を確認してください。',
          key: const Key('importNotRestored'),
          style: const TextStyle(color: SessionTimerColors.amber),
        ),
      ],
    ],
  ];

  List<Widget> _actions(ImportResult? result) {
    if (result != null) {
      return [
        FilledButton(
          key: const Key('importCloseButton'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('閉じる'),
        ),
      ];
    }
    final bundle = _bundle;
    if (bundle == null) {
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          key: const Key('importCheckButton'),
          onPressed: _controller.text.trim().isEmpty ? null : _check,
          child: const Text('内容を確認'),
        ),
      ];
    }
    return [
      TextButton(
        key: const Key('importBackButton'),
        onPressed: _busy
            ? null
            : () => setState(() {
                _bundle = null;
                _error = null;
              }),
        child: const Text('戻る'),
      ),
      FilledButton(
        key: const Key('importApplyButton'),
        onPressed: _busy || _selected.isEmpty ? null : _apply,
        child: const Text('取り込む'),
      ),
    ];
  }
}

String _formatDateTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}/${two(t.month)}/${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
