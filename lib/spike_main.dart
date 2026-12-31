import 'dart:async';

import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timing_store/timing_store.dart';

@pragma('vm:entry-point')
Future<void> spikeBackground(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  final doc = await readStore();
  final fail = doc['failNext'] == true;
  if (fail) {
    doc['failNext'] = false;
    await commitStore(doc['revision']! as int, doc);
  }
  final count = await processInbox('background', failBeforeCommit: fail);
  debugPrint('SpikeF0 background applied $count');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HomeWidget.registerInteractivityCallback(spikeBackground);
  runApp(const MaterialApp(home: _SpikeScreen()));
}

class _SpikeScreen extends StatefulWidget {
  const _SpikeScreen();

  @override
  State<_SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<_SpikeScreen> {
  String _report = '';

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<String> _clockLine() async {
    final before = boottimeMillis();
    final native = await nativeClock();
    final after = boottimeMillis();
    final elapsed = native['elapsed']!;
    final inside = elapsed >= before - 1 && elapsed <= after + 1;
    return 'bootCount=${native['bootCount']} wall=${DateTime.now()}\n'
        'elapsedRealtime=$elapsed ffi=$before..$after '
        '${inside ? 'MATCH' : 'DIFFERENT'}';
  }

  Future<void> _refresh() async {
    final doc = await readStore();
    final applied = (doc['applied']! as List).cast<Map<String, Object?>>();
    final seqs = applied.map((a) => a['seq']).toSet();
    final inbox = (doc['inbox']! as List).length;
    final recorded = (doc['nextSeq']! as int) - 1;
    final delays = [
      for (final a in applied)
        if (a['by'] == 'background') a['delayMs']! as int,
    ]..sort();
    final report = [
      await _clockLine(),
      'recorded=$recorded applied=${applied.length} pending=$inbox',
      'duplicates=${applied.length - seqs.length} '
          'lost=${recorded - seqs.length - inbox}',
      if (delays.isNotEmpty)
        'background delay ms: min=${delays.first} '
            'median=${delays[delays.length ~/ 2]} max=${delays.last}',
    ].join('\n');
    debugPrint('SpikeF0 report $report');
    if (mounted) setState(() => _report = report);
  }

  Future<void> _hammer() async {
    await Future.wait([
      for (var i = 0; i < 100; i++) appendOperation('ui'),
      for (var i = 0; i < 10; i++) processInbox('ui'),
    ]);
    await processInbox('ui');
    await _refresh();
  }

  Future<void> _failNext() async {
    final doc = await readStore();
    doc['failNext'] = true;
    await commitStore(doc['revision']! as int, doc);
    await _refresh();
  }

  Widget _button(String label, Future<void> Function() run) =>
      FilledButton(onPressed: () => unawaited(run()), child: Text(label));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('F0 spike')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SelectableText(_report),
        _button('更新', _refresh),
        _button('画面から100件記録して処理', _hammer),
        _button('次のバックグラウンド処理を失敗させる', _failNext),
        _button('結果をコピー', () => Clipboard.setData(ClipboardData(text: _report))),
      ],
    ),
  );
}
