import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/load_moment.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_point_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

const flashPointsMinutesJsonKey = 'flash_points_minutes_json';

final flashPointsControllerProvider =
    AsyncNotifierProvider<FlashPointsController, List<FlashPointConfig>>(
      FlashPointsController.new,
    );

/// 完了◯分前 flash points, user-editable via the settings sheet, each with
/// its own flash/notify toggle (see `FlashPointConfig`).
///
/// The 12 defaults ([defaultCompletionFlashPointsMinutes]) are what someone who
/// never changed anything has, and a baseline applied once per load
/// (`loadInitial`, i.e. app startup, or the retry of a failed load — not on a
/// rebuild that keeps the in-memory value, nor continuously): a default already
/// present always stays.
/// A default missing from the persisted list (the user removed it) is
/// revived once its own moment (completion time − minutes) has passed —
/// or unconditionally if no completion time is set at all, since there's
/// nothing to measure a moment against. A missing default does *not* come
/// back early just because it's missing; it only returns once its window
/// would have passed. Non-default (user-added) points follow the mirror
/// image: kept while no completion time is set, otherwise dropped once
/// their own moment has passed — see [_applyStartupRules]. A revived
/// default always comes back with both toggles ON — its prior toggle state
/// isn't remembered while it was absent.
///
/// What the rules change is stored, or the next load would start from the old
/// list and could decide otherwise. Only a clock that is certain may do that:
/// before, the changes are shown but not stored, and once the clock is certain,
/// those it would not have made are undone, except where the user has touched
/// the point since.
class FlashPointsController
    extends MutationQueueNotifier<List<FlashPointConfig>> {
  /// What the rules changed by a clock that was not certain.
  _Unsure _unsure = const _Unsure();

  /// What [_unsure] becomes when the running change has been stored.
  _Unsure? _nextUnsure;

  late LoadMoment _judgedAt;

  /// The stored completion time the rules were applied with, if it has not
  /// passed by [_judgedAt].
  DateTime? _judgedWith;

  @override
  Future<List<FlashPointConfig>> build() {
    ref.listen(clockIsCertainProvider, (_, certain) {
      if (certain) unawaited(_settle());
    });
    return super.build();
  }

  @override
  @protected
  List<FlashPointConfig> get initialValue => const [];

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist '
      '$flashPointsMinutesJsonKey';

  @override
  @protected
  Future<List<FlashPointConfig>> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.getString(flashPointsMinutesJsonKey);
    final loaded = raw == null ? _defaults : _readPersisted(raw);

    // A one-time read (not ref.watch) — this rule only ever applies at
    // startup, so a later completion-time change must not re-trigger it.
    try {
      await ref.read(completionTimeControllerProvider.future);
    } on Object {
      // After a failed write, already reported, the time itself is still good.
      if (!ref.read(completionTimeControllerProvider).hasValue) rethrow;
    }
    final moment = await ref.read(loadMomentProvider)();
    // Read only now, and without a wait in between: a sync that lands while
    // this loads has the completion time judged again, which must not leave an
    // old answer here beside a clock that is certain.
    final unsure = ref
        .read(completionTimeControllerProvider.notifier)
        .unsureTime;
    final stored =
        unsure ?? ref.read(completionTimeControllerProvider).value?.targetTime;
    // One that has passed counts as none, as it would after a restart. It can
    // still be set here when settings are imported.
    final target = stored != null && stored.isAfter(moment.time)
        ? stored
        : null;
    final points = _applyStartupRules(loaded, target, moment.time);
    final changes = _Unsure(
      dropped: _missingFrom(points, loaded),
      revived: {for (final p in _missingFrom(loaded, points)) p.minutes},
    );
    _judgedAt = moment;
    _judgedWith = stored;
    _nextUnsure = null;
    _unsure = moment.wasCertain ? const _Unsure() : changes;
    if (moment.wasCertain && !changes.isEmpty) {
      try {
        await persist(prefs, points);
      } on Object catch (error) {
        // What was read is good, and the next load comes to the same result.
        debugPrint('FlashPointsController: storing the load failed: $error');
      }
    }
    return points;
  }

  static final List<FlashPointConfig> _defaults = [
    for (final m in defaultCompletionFlashPointsMinutes)
      FlashPointConfig(minutes: m),
  ];

  /// Undoes what the rules would not have changed by the right time, and
  /// stores the rest.
  Future<void> _settle() async {
    // A load that is still running may have taken its moment just before.
    await initialLoad;
    if (!ref.mounted || _unsure.isEmpty) return;
    await mutate((shown) {
      final now = _judgedAt.time;
      final stored = _judgedWith;
      final target = stored != null && stored.isAfter(now) ? stored : null;
      bool passed(int minutes) =>
          target == null || _hasPassed(minutes, target, now);
      final unsure = _unsure;
      _nextUnsure = const _Unsure();
      return [
        for (final p in shown)
          if (!unsure.revived.contains(p.minutes) || passed(p.minutes)) p,
        for (final p in unsure.dropped)
          if (target == null || !passed(p.minutes)) p,
      ];
    });
  }

  /// Those of [points] whose minutes are not in [present].
  List<FlashPointConfig> _missingFrom(
    List<FlashPointConfig> present,
    List<FlashPointConfig> points,
  ) {
    final minutes = {for (final p in present) p.minutes};
    return points.where((p) => !minutes.contains(p.minutes)).toList();
  }

  /// A change the user makes to the point at [minutes], after which the clock
  /// has no more say in it.
  Future<void> _edit(
    int minutes,
    List<FlashPointConfig> Function(List<FlashPointConfig>) update,
  ) => mutate((points) {
    _nextUnsure = _unsure.without(minutes);
    return update(points);
  });

  /// See the class doc for the rule. A completion time that has passed is to
  /// be given as null.
  List<FlashPointConfig> _applyStartupRules(
    List<FlashPointConfig> persisted,
    DateTime? completionTarget,
    DateTime now,
  ) {
    return [
      ..._defaultsToKeep(persisted, completionTarget, now),
      ..._customsToKeep(persisted, completionTarget, now),
    ];
  }

  /// A present default always stays. A missing one is revived
  /// unconditionally when there's no completion time to measure against,
  /// and otherwise only once its own moment has passed — it does NOT come
  /// back early just because it's missing.
  Iterable<FlashPointConfig> _defaultsToKeep(
    List<FlashPointConfig> persisted,
    DateTime? completionTarget,
    DateTime now,
  ) {
    final presentMinutes = persisted.map((p) => p.minutes).toSet();
    final missing = defaultCompletionFlashPointsMinutes.where(
      (m) => !presentMinutes.contains(m),
    );
    final revived = completionTarget == null
        ? missing
        : missing.where((m) => _hasPassed(m, completionTarget, now));
    return [
      ...persisted.where((p) => _isDefault(p.minutes)),
      ...revived.map((m) => FlashPointConfig(minutes: m)),
    ];
  }

  /// Kept unconditionally when there's no completion time set; otherwise
  /// dropped once a point's own moment has passed.
  Iterable<FlashPointConfig> _customsToKeep(
    List<FlashPointConfig> persisted,
    DateTime? completionTarget,
    DateTime now,
  ) {
    final customs = persisted.where((p) => !_isDefault(p.minutes));
    return completionTarget == null
        ? customs
        : customs.where((p) => !_hasPassed(p.minutes, completionTarget, now));
  }

  bool _isDefault(int minutesBefore) =>
      defaultCompletionFlashPointsMinutes.contains(minutesBefore);

  bool _hasPassed(int minutesBefore, DateTime completionTarget, DateTime now) {
    final moment = completionTarget.subtract(Duration(minutes: minutesBefore));
    return !moment.isAfter(now);
  }

  Future<void> addPoint(int minutes) {
    if (minutes <= 0) return Future.value();
    return _edit(
      minutes,
      (points) => points.any((p) => p.minutes == minutes)
          ? points
          : [...points, FlashPointConfig(minutes: minutes)],
    );
  }

  Future<void> removePoint(int minutes) => _edit(
    minutes,
    (points) => points.where((p) => p.minutes != minutes).toList(),
  );

  Future<void> setFlashEnabled(int minutes, {required bool enabled}) => _edit(
    minutes,
    (points) => _updatePoint(points, minutes, (p) {
      return p.copyWith(flashEnabled: enabled);
    }),
  );

  /// A no-op when the target point's flash is off — the settings UI
  /// disables the control in that state, and this is the defensive second
  /// layer (see `FlashPointConfig.copyWith`, which already forces
  /// `notifyEnabled` false whenever `flashEnabled` is false).
  Future<void> setNotifyEnabled(int minutes, {required bool enabled}) => _edit(
    minutes,
    (points) => _updatePoint(points, minutes, (p) {
      if (!p.flashEnabled) return p;
      return p.copyWith(notifyEnabled: enabled);
    }),
  );

  List<FlashPointConfig> _updatePoint(
    List<FlashPointConfig> points,
    int minutes,
    FlashPointConfig Function(FlashPointConfig) update,
  ) {
    return [
      for (final p in points)
        if (p.minutes == minutes) update(p) else p,
    ];
  }

  /// Corrupt or unparseable data reads as never changed, i.e. the defaults.
  /// So does data from the pre-toggle `List<int>` format, where every element
  /// fails the `Map` check.
  List<FlashPointConfig> _readPersisted(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return _defaults;
    }
    if (decoded is! List) return _defaults;
    final points = decoded
        .whereType<Map<String, dynamic>>()
        .map(FlashPointConfig.tryFromJson)
        .nonNulls
        .toList();
    return points.isEmpty && decoded.isNotEmpty ? _defaults : points;
  }

  @override
  @protected
  Future<bool> persist(
    SharedPreferences prefs,
    List<FlashPointConfig> value,
  ) async {
    final unsure = _nextUnsure ?? _unsure;
    _nextUnsure = null;
    final all = [
      for (final p in value)
        if (!unsure.revived.contains(p.minutes)) p,
      ..._missingFrom(value, unsure.dropped),
    ];
    final persisted = await prefs.setString(
      flashPointsMinutesJsonKey,
      jsonEncode(all.map((p) => p.toJson()).toList()),
    );
    if (persisted) _unsure = unsure;
    return persisted;
  }
}

/// Points the startup rules dropped and revived without being certain.
@immutable
class _Unsure {
  const _Unsure({this.dropped = const [], this.revived = const {}});

  final List<FlashPointConfig> dropped;
  final Set<int> revived;

  bool get isEmpty => dropped.isEmpty && revived.isEmpty;

  _Unsure without(int minutes) => _Unsure(
    dropped: dropped.where((p) => p.minutes != minutes).toList(),
    revived: {...revived}..remove(minutes),
  );
}
