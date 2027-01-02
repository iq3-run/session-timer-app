import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/async/serial_queue.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Base for notifiers whose whole state is one value persisted to
/// `SharedPreferences`, changed through serialized read-modify-write
/// mutations.
///
/// Mutations run one at a time through a [SerialQueue] and start from the
/// last value that was loaded or successfully persisted, rather than from
/// `state.value`: a failed persist sets `state` to `AsyncError`, and after a
/// failed *first load* there is no value in `state` at all, so reading
/// `state` directly would strand later mutations with nothing to build on.
///
/// For readers of `state`: after a failed persist the `AsyncError` still
/// carries the last good value (`hasError` and `hasValue` are both true, and
/// `value` is that value), so `state.value ?? fallback` shows the last good
/// data. `value` is null only before the first load finishes or after it
/// failed — there a fallback means "not known yet", not "empty", and a
/// consumer that *acts* on the fallback (rather than just showing it) should
/// wait for `hasValue`.
///
/// A mutation queued while [build] is still loading waits for it. If that
/// load failed, the mutation retries the load first and reports an error
/// without writing anything when it fails again: persisting an update on top
/// of [initialValue] would overwrite whatever is actually stored.
///
/// The notifier assumes it is the only writer of its key within this
/// isolate. A rebuild keeps the value in memory instead of re-reading
/// storage, so a change made from elsewhere (another isolate) is only seen
/// after [reloadFromStorage]; a mutation that runs before that builds on the
/// stale value and overwrites the external write.
///
/// Subclasses provide the persistence details ([initialValue],
/// [loadInitial], [persist], [persistenceFailureMessage]) and expose their
/// own operations on top of [mutate].
abstract class MutationQueueNotifier<T> extends AsyncNotifier<T> {
  final SerialQueue _queue = SerialQueue();
  final Completer<void> _initialLoad = Completer<void>();

  // Lazy so it is only read after the subclass is constructed.
  late T _lastGood = initialValue;

  // Whether [_lastGood] came from a successful load or persist, rather than
  // being the placeholder [initialValue].
  bool _loaded = false;

  // Counts the times [_lastGood] was replaced by a persist or a reload, so
  // [build] can tell that newer data landed while it was reading (see there).
  int _persistedCount = 0;

  /// The value used until something has been loaded or persisted.
  @protected
  T get initialValue;

  /// Reads the persisted value, leaving out what should not be shown. Nothing
  /// may be given up in storage here because of a clock that is not certain.
  @protected
  Future<T> loadInitial(SharedPreferences prefs);

  /// Writes [value]; returns `false` when `SharedPreferences` reports that
  /// the write failed.
  @protected
  Future<bool> persist(SharedPreferences prefs, T value);

  /// Message of the error state set when [persist] returns `false`.
  @protected
  String get persistenceFailureMessage;

  /// Turns the result of a mutation into the value to persist (e.g. sorts
  /// it). Not applied to what [loadInitial] returns.
  @protected
  T normalize(T value) => value;

  @override
  Future<T> build() async {
    // If anything below throws, _initialLoad must still complete — otherwise
    // every mutation queued behind it would wait forever instead of failing
    // fast.
    final persistedBefore = _persistedCount;
    try {
      final prefs = await ref.watch(sharedPreferencesProvider.future);
      // A rebuild (e.g. `sharedPreferencesProvider` was invalidated) keeps the
      // value already in `state`: it is at least as new as what is on disk.
      if (state.hasValue) {
        _lastGood = state.value as T;
        _loaded = true;
        return _lastGood;
      }

      final loaded = await loadInitial(prefs);
      // A mutation can retry a failed load and persist while this one is
      // still reading (e.g. the framework's own retry of build()); what it
      // persisted is newer than what was just read. Counting persists rather
      // than looking at `state` also covers a later mutation that failed and
      // left `state` as an error.
      if (_persistedCount != persistedBefore) {
        _loaded = true;
        return _lastGood;
      }
      _lastGood = loaded;
      _loaded = true;
      return loaded;
    } finally {
      if (!_initialLoad.isCompleted) _initialLoad.complete();
    }
  }

  /// Applies [update] to the last good value, persists the result and
  /// publishes it as the new state. Loading or persisting failures are
  /// reported through `state` (and the returned future still completes
  /// normally for them). An error thrown by [update] itself is a bug in the
  /// caller: it goes to the caller's future and leaves `state` untouched.
  @protected
  Future<void> mutate(T Function(T) update) =>
      _queue.run(() => _mutateNow(update));

  /// Queues a change of the value that is not written, for when what
  /// [loadInitial] left out is judged again. Nothing happens if [update]
  /// returns null or if nothing has been loaded.
  @protected
  Future<void> revise(Future<T?> Function(T) update) => _queue.run(() async {
    if (!_initialLoad.isCompleted) await _initialLoad.future;
    if (!_loaded || !ref.mounted) return;
    try {
      // [build] has read the value but may not have published it yet; it
      // would then overwrite this.
      await future;
    } on Object {
      // A failed write, already reported. The last good value still stands.
    }
    final revised = await update(_lastGood);
    if (revised == null) return;
    _lastGood = revised;
    _publish(AsyncData(revised));
  });

  /// Re-reads the stored value and publishes it, for when something outside
  /// this notifier changed it: a home-widget button handled in another
  /// isolate with its own `SharedPreferences` cache, or a settings import
  /// that wrote the stored values directly. Queued behind running mutations
  /// so it can't race one. It reads through [loadInitial], so it does what
  /// an app restart would for this value — including any startup rules that
  /// method applies. Failures are logged, not published: callers fire this
  /// without awaiting it, and the value they already show is still valid.
  Future<void> reloadFromStorage() => _queue.run(_reloadNow);

  /// Completes once the first load has finished (or failed). A caller that
  /// is about to write the stored value directly waits for it, so that the
  /// load can't read half of it. A later rebuild that loads again is not
  /// covered.
  Future<void> get initialLoad => _initialLoad.future;

  /// Runs [task] while this notifier's queue is held: every mutation queued
  /// before it finishes first, and any queued after it waits until [task] is
  /// done. For something that rewrites the stored value directly (a settings
  /// import) and must not interleave with a mutation's read-modify-write.
  ///
  /// [task] must not call [mutate] or [reloadFromStorage] on this notifier,
  /// nor [runExclusive] again on it: they queue behind it and would never
  /// run. Use [reloadHeld] for the reload. A caller that holds several
  /// notifiers must take them in the same order every time, or two such
  /// callers can wait on each other.
  Future<R> runExclusive<R>(Future<R> Function() task) => _queue.run(task);

  /// [reloadFromStorage] without queueing: for use inside [runExclusive]'s
  /// task, so the reloaded value is in place before the next queued mutation
  /// starts from it. Called outside a held queue it is not serialized with
  /// mutations. Like [reloadFromStorage], a failure is logged, not reported.
  Future<void> reloadHeld() => _reloadNow();

  Future<void> _reloadNow() async {
    if (!_initialLoad.isCompleted) await _initialLoad.future;
    try {
      if (!ref.mounted) return;
      final prefs = await ref.read(sharedPreferencesProvider.future);
      await prefs.reload();
      final onDisk = await loadInitial(prefs);
      _lastGood = onDisk;
      _loaded = true;
      // Counted like a persist: a build() still reading must not overwrite
      // what was just reloaded with its older read.
      _persistedCount++;
      _publish(AsyncData(onDisk));
    } on Object catch (e) {
      debugPrint('$runtimeType: reload failed: $e');
    }
  }

  Future<void> _mutateNow(T Function(T) update) async {
    if (!_initialLoad.isCompleted) await _initialLoad.future;

    final SharedPreferences prefs;
    try {
      prefs = await ref.read(sharedPreferencesProvider.future);
      // The initial load failed earlier: try again rather than building on
      // the placeholder (and overwriting what is stored). If it fails again
      // the error is reported and nothing is written.
      if (!_loaded) {
        _lastGood = await loadInitial(prefs);
        _loaded = true;
      }
    } on Object catch (e, st) {
      debugPrint('$runtimeType: loading failed: $e');
      _publish(AsyncError(e, st));
      return;
    }

    final updated = normalize(update(_lastGood));
    try {
      final persisted = await persist(prefs, updated);
      if (persisted) {
        _lastGood = updated;
        _persistedCount++;
        _publish(AsyncData(updated));
      } else {
        _publish(
          AsyncError(Exception(persistenceFailureMessage), StackTrace.current),
        );
      }
    } on Object catch (e, st) {
      debugPrint('$runtimeType: persisting failed: $e');
      _publish(AsyncError(e, st));
    }
  }

  // A write can finish after the notifier was disposed (e.g. a container
  // torn down mid-mutation); assigning `state` then would throw.
  void _publish(AsyncValue<T> value) {
    if (ref.mounted) state = value;
  }
}
