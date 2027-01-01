import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_timers.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/session_plan/session_plan_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How an import ended. [failed] lists what could not be written; when it is
/// not empty the import was stopped and what had been written was put back.
/// [notRestored] lists what could not be put back, so it may still hold the
/// imported value.
class ImportResult {
  const ImportResult({
    this.failed = const [],
    this.notRestored = const [],
  });

  final List<String> failed;
  final List<String> notRestored;

  bool get ok => failed.isEmpty;
}

final settingsTransferServiceProvider = Provider<SettingsTransferService>(
  SettingsTransferService.new,
);

/// Moves the app's stored settings and data in and out as text.
///
/// Nothing here is held in memory beyond the call: the bundle goes to the
/// caller as a string, and an import is written straight to storage.
class SettingsTransferService {
  SettingsTransferService(this._ref);

  final Ref _ref;

  /// The text to hand to another device, holding just [groups].
  Future<String> export({required Set<TransferGroup> groups}) async {
    final prefs = await _ref.read(sharedPreferencesProvider.future);
    // Another isolate (a home-widget button) may have written since.
    await prefs.reload();
    return encodeBundle(
      read: prefs.get,
      now: DateTime.now(),
      groups: groups,
    );
  }

  /// Replaces what is stored for each of [groups] that [bundle] holds, then
  /// has the affected controllers read it back. A value the bundle doesn't
  /// have is cleared, so the device ends up exactly as the bundle describes.
  /// A running timer that is left without a panel is stopped.
  Future<ImportResult> apply(
    SettingsBundle bundle, {
    required Set<TransferGroup> groups,
  }) async {
    final prefs = await _ref.read(sharedPreferencesProvider.future);

    final applied = [
      for (final group in TransferGroup.values)
        if (groups.contains(group) && bundle.has(group)) group,
    ];
    final owners = [for (final group in applied) ..._notifiersOf(group)];
    // A controller that has not loaded yet writes its cleaned-up value when
    // it does; let that happen before the import's own writes.
    await Future.wait([for (final n in owners) n.initialLoad]);

    // Hold every affected controller's queue for the whole import. A
    // mutation already running finishes first, so it can't persist over the
    // imported value afterwards; one queued meanwhile waits, and by then the
    // controller has been re-read, so it builds on the imported value.
    Future<ImportResult> write() => _holding(owners, () async {
      await prefs.reload();
      final result = await _writeAll(prefs, bundle, applied);
      // After a clean failure the stored values are what they were, and so
      // are the controllers'. If something could not be put back, they show
      // what is really stored.
      if (result.failed.isEmpty || result.notRestored.isNotEmpty) {
        await Future.wait([for (final n in owners) n.reloadHeld()]);
      }
      return result;
    });
    return _ref.read(panelTimersProvider).stoppingLeftOut(write);
  }

  /// Runs [task] with the queue of each of [owners] held, taking them one
  /// after the other in a fixed order.
  Future<T> _holding<T>(
    List<MutationQueueNotifier<Object?>> owners,
    Future<T> Function() task,
  ) {
    if (owners.isEmpty) return task();
    return owners.first.runExclusive(
      () => _holding(owners.sublist(1), task),
    );
  }

  Future<ImportResult> _writeAll(
    SharedPreferences prefs,
    SettingsBundle bundle,
    List<TransferGroup> applied,
  ) async {
    final previous = <String, Object?>{};
    final failed = <String>[];

    // Stops at the first write that fails: carrying on would only leave more
    // to put back.
    write:
    for (final group in applied) {
      final values = bundle.valuesOf(group)!;
      for (final k in keysOf(group)) {
        previous[k.key] = prefs.get(k.key);
        var written = false;
        try {
          written = await _write(prefs, k, values[k.key]);
        } on Object {
          // A storage error is a failed write like any other.
        }
        if (!written) {
          failed.add(k.label);
          break write;
        }
      }
    }
    if (failed.isEmpty) return const ImportResult();

    final notRestored = <String>[];
    for (final k in transferKeys) {
      if (!previous.containsKey(k.key)) continue;
      var restored = false;
      try {
        restored = await _restore(prefs, k, previous[k.key]);
      } on Object {
        // Reported below.
      }
      if (!restored) notRestored.add(k.label);
    }
    return ImportResult(failed: failed, notRestored: notRestored);
  }

  Future<bool> _write(SharedPreferences prefs, TransferKey k, Object? value) {
    if (value == null) return prefs.remove(k.key);
    return switch (k.kind) {
      TransferKind.boolean => prefs.setBool(k.key, value as bool),
      TransferKind.json => prefs.setString(k.key, jsonEncode(value)),
    };
  }

  /// Puts back what was stored before an import that failed part-way, and
  /// says whether it worked.
  Future<bool> _restore(SharedPreferences prefs, TransferKey k, Object? old) =>
      switch (old) {
        null => prefs.remove(k.key),
        final bool b => prefs.setBool(k.key, b),
        final String s => prefs.setString(k.key, s),
        // Not a type this app stores; there is nothing sensible to put back.
        _ => Future.value(false),
      };

  /// The controllers whose stored value [group] replaces.
  List<MutationQueueNotifier<Object?>> _notifiersOf(TransferGroup group) =>
      switch (group) {
        TransferGroup.settings => [
          _ref.read(panelLayoutsControllerProvider.notifier),
          _ref.read(timerNamesControllerProvider.notifier),
          _ref.read(analogClockControllerProvider.notifier),
          _ref.read(minutesLaterControllerProvider.notifier),
          _ref.read(autoDimSettingsControllerProvider.notifier),
          _ref.read(keepScreenOnControllerProvider.notifier),
          _ref.read(flashPointsControllerProvider.notifier),
        ],
        TransferGroup.data => [
          _ref.read(sessionEventControllerProvider.notifier),
          _ref.read(sessionPlanControllerProvider.notifier),
          _ref.read(timeTargetsControllerProvider.notifier),
        ],
      };
}
