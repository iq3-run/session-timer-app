import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/load_moment.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:shared_preferences/shared_preferences.dart';

const timeTargetsJsonKey = 'time_targets_json';

final timeTargetsControllerProvider =
    AsyncNotifierProvider<TimeTargetsController, List<TimeTarget>>(
      TimeTargetsController.new,
    );

/// How many targets that seem past are kept until the clock is certain: a
/// device that can never sync would otherwise collect them forever.
const _maxHeldBack = 50;

/// Targets that had passed by the time of loading are left out. They stay
/// stored until the list is next changed. If the clock was not certain yet,
/// they are kept through changes too, and every target the user has not touched
/// since is judged once more when it is.
class TimeTargetsController extends MutationQueueNotifier<List<TimeTarget>> {
  /// Loaded targets judged by a clock that was not certain, shown or not, that
  /// the user has not touched since.
  List<TimeTarget> _unsure = const [];

  /// What [_unsure] becomes when the running change has been stored.
  List<TimeTarget>? _nextUnsure;

  late LoadMoment _judgedAt;

  @override
  Future<List<TimeTarget>> build() {
    ref.listen(clockIsCertainProvider, (_, certain) {
      if (certain) unawaited(revise(_judgeAgain));
    });
    return super.build();
  }

  @override
  @protected
  List<TimeTarget> get initialValue => const [];

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $timeTargetsJsonKey';

  @override
  @protected
  Future<List<TimeTarget>> loadInitial(SharedPreferences prefs) async {
    final moment = await ref.read(loadMomentProvider)();
    final stored = _sorted(_readPersisted(prefs));
    final ahead = _ahead(stored, moment);
    final seemPast = stored.length - ahead.length;
    _judgedAt = moment;
    _unsure = moment.wasCertain
        ? const []
        // Sorted, so the ones left out are the oldest.
        : stored.sublist(max(0, seemPast - _maxHeldBack));
    return ahead;
  }

  List<TimeTarget> _ahead(List<TimeTarget> targets, LoadMoment moment) {
    final epochMs = moment.time.millisecondsSinceEpoch;
    return targets.where((t) => t.epochMs > epochMs).toList();
  }

  Future<List<TimeTarget>?> _judgeAgain(List<TimeTarget> shown) async {
    if (_unsure.isEmpty) return null;
    final touched = _missingFrom(_unsure, shown);
    final ahead = _ahead(_unsure, _judgedAt);
    _unsure = const [];
    final judged = _sorted([...touched, ...ahead]);
    String idOf(TimeTarget target) => target.id;
    return listEquals([...judged.map(idOf)], [...shown.map(idOf)])
        ? null
        : judged;
  }

  /// Those of [targets] whose id is not in [present].
  List<TimeTarget> _missingFrom(
    List<TimeTarget> present,
    List<TimeTarget> targets,
  ) {
    final ids = {for (final t in present) t.id};
    return targets.where((t) => !ids.contains(t.id)).toList();
  }

  /// A change the user makes to the target [id], after which the clock has no
  /// more say in it.
  Future<void> _edit(
    String id,
    List<TimeTarget> Function(List<TimeTarget>) update,
  ) => mutate((targets) {
    _nextUnsure = _unsure.where((t) => t.id != id).toList();
    return update(targets);
  });

  @override
  @protected
  List<TimeTarget> normalize(List<TimeTarget> value) => _sorted(value);

  Future<void> addTarget(DateTime time, {String? title}) async {
    final target = TimeTarget(
      id: UniqueKey().toString(),
      epochMs: time.millisecondsSinceEpoch,
      title: title,
    );
    await mutate((targets) => [...targets, target]);
  }

  Future<void> updateTarget(
    String id,
    DateTime time, {
    String? title,
    bool clearTitle = false,
  }) async {
    await _edit(
      id,
      (targets) => [
        for (final t in targets)
          if (t.id == id)
            t.copyWith(
              epochMs: time.millisecondsSinceEpoch,
              title: title,
              clearTitle: clearTitle,
            )
          else
            t,
      ],
    );
  }

  Future<void> removeTarget(String id) async {
    await _edit(id, (targets) => targets.where((t) => t.id != id).toList());
  }

  /// Creates or replaces the target at the caller-chosen [id], unlike
  /// [addTarget] which always mints a fresh `UniqueKey()` id. For callers
  /// that need to keep exactly one auto-managed target up to date across
  /// repeated calls, rather than accumulating a new entry every time.
  Future<void> upsertTarget(String id, DateTime time, {String? title}) async {
    await _edit(
      id,
      (targets) => [
        ...targets.where((t) => t.id != id),
        TimeTarget(id: id, epochMs: time.millisecondsSinceEpoch, title: title),
      ],
    );
  }

  List<TimeTarget> _readPersisted(SharedPreferences prefs) {
    final raw = prefs.getString(timeTargetsJsonKey);
    if (raw == null) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(TimeTarget.tryFromJson)
        .whereType<TimeTarget>()
        .toList();
  }

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, List<TimeTarget> value) async {
    final unsure = _nextUnsure ?? _unsure;
    _nextUnsure = null;
    final all = [...value, ..._missingFrom(value, unsure)];
    final persisted = await prefs.setString(
      timeTargetsJsonKey,
      jsonEncode(all.map((t) => t.toJson()).toList()),
    );
    if (persisted) _unsure = unsure;
    return persisted;
  }

  List<TimeTarget> _sorted(List<TimeTarget> targets) =>
      [...targets]..sort((a, b) => a.epochMs.compareTo(b.epochMs));
}
