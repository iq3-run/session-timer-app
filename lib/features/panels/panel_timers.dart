import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

final panelTimersProvider = Provider<PanelTimers>(PanelTimers.new);

/// Stops the running timers that a change of layout leaves without a panel in
/// either orientation: nothing on screen could stop them any more, and their
/// notifications would keep coming.
class PanelTimers {
  PanelTimers(this._ref);

  final Ref _ref;

  PanelLayouts get _current =>
      _ref.read(panelLayoutsControllerProvider).value ?? defaultPanelLayouts;

  /// The numbers of the running timers that have a panel in [before] and none
  /// in [after]. One that had none already (timer 1 can be run from the
  /// home-screen widget alone) is not the change's doing.
  List<int> _leftOut(PanelLayouts before, PanelLayouts after) {
    final timing = _ref.read(timingControllerProvider).value;
    if (timing == null) return const [];
    return [
      for (final number in _placed(before).difference(_placed(after)))
        if (timing.state.timer(number).isSet) number,
    ]..sort();
  }

  /// What the running timers that replacing the layouts with [after] would
  /// stop are called.
  List<String> titlesStoppedBy(PanelLayouts after) {
    final names = _ref.read(timerNamesControllerProvider).value;
    return [
      for (final number in _leftOut(_current, after)) timerTitle(names, number),
    ];
  }

  /// Runs [change], then stops the timers it left without a panel. Goes by the
  /// layouts in effect afterwards, so a save that failed stops nothing.
  Future<T> stoppingLeftOut<T>(Future<T> Function() change) async {
    final before = _current;
    final result = await change();
    final timing = _ref.read(timingControllerProvider.notifier);
    for (final number in _leftOut(before, _current)) {
      await timing.resetTimer(number);
    }
    return result;
  }

  /// Replaces one orientation's layout, asking first when that stops a running
  /// timer. False when the user decided against it.
  Future<bool> replaceLayout(
    BuildContext context,
    PanelOrientation orientation,
    PanelLayout layout,
  ) async {
    final stopped = titlesStoppedBy(_current.replacing(orientation, layout));
    if (stopped.isNotEmpty && !await _confirmStop(context, stopped)) {
      return false;
    }
    await stoppingLeftOut(
      () => _ref
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(orientation, layout),
    );
    return true;
  }
}

Set<int> _placed(PanelLayouts layouts) => {
  for (final orientation in PanelOrientation.values)
    for (final p in layouts.of(orientation).placements)
      if (p.kind == PanelKind.timer) p.number,
};

Future<bool> _confirmStop(BuildContext context, List<String> titles) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('動作中のタイマーを停止しますか？'),
      content: Text(
        '${titles.map((t) => '「$t」').join()}のパネルが、縦画面と横画面の'
        'どちらにもなくなるため、タイマーを停止します。',
      ),
      actions: [
        TextButton(
          key: const Key('stopTimersCancelButton'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('キャンセル'),
        ),
        TextButton(
          key: const Key('stopTimersConfirmButton'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('停止して続ける'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
