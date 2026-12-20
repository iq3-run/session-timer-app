import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_models.dart';
import 'package:session_timer/features/line_unread/line_unread_names.dart';
import 'package:session_timer/features/line_unread/line_unread_placement.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';

final lineUnreadControllerProvider =
    NotifierProvider<LineUnreadController, LineUnreadSnapshot>(
      LineUnreadController.new,
    );

/// The conversations the add-on has seen, for choosing what to watch. Asks
/// the add-on each time it is read; an error means it could not be reached.
/// Not retried automatically: each attempt binds to another app, and the
/// screen that shows the error has its own "try again".
final FutureProvider<List<LineCandidate>> lineUnreadCandidatesProvider =
    FutureProvider.autoDispose<List<LineCandidate>>(
      (ref) => ref.watch(lineUnreadBridgeProvider).listCandidates(),
      retry: (_, _) => null,
    );

/// Holds the current [LineUnreadSnapshot] and keeps the add-on registered
/// with what the settings say to watch.
///
/// Nothing is connected until the app is in the foreground ([activate]) and
/// the panel is on a layout ([lineUnreadPanelPlacedProvider]); [deactivate]
/// or taking the panel off lets go again so the add-on stops pushing while
/// nobody looks. With no conversation chosen, nothing is connected either:
/// the state is [LineUnreadStatus.noTargets].
class LineUnreadController extends Notifier<LineUnreadSnapshot> {
  late LineUnreadBridge _bridge;

  // The app is in the foreground.
  bool _foreground = false;

  // Connected (or connecting) to the add-on: foreground and placed.
  bool _active = false;

  // Serializes connect/disconnect so a quick settings change can't overtake
  // the call before it.
  Future<void> _chain = Future.value();

  @override
  LineUnreadSnapshot build() {
    _bridge = ref.read(lineUnreadBridgeProvider);
    final subscription = _bridge.snapshots.listen(
      _onSnapshot,
      onError: (Object e) {
        debugPrint('LineUnreadController: snapshot stream error: $e');
        _publish(const LineUnreadSnapshot(LineUnreadStatus.notConnected));
      },
    );
    ref
      ..onDispose(subscription.cancel)
      ..onDispose(() {
        // Pending tasks check _active, so none of them connects after this.
        if (!_active) return;
        _active = false;
        unawaited(_bridge.disconnect().catchError((Object _) {}));
      })
      // A changed choice means a new registration.
      ..listen(lineUnreadSettingsControllerProvider, (previous, next) {
        if (_active && next.hasValue) _sync();
      })
      // Adding the panel connects; taking the last one off lets go.
      ..listen(lineUnreadPanelPlacedProvider, (previous, next) => _update());
    return LineUnreadSnapshot(
      _bridge.isSupported
          ? LineUnreadStatus.noTargets
          : LineUnreadStatus.unsupported,
    );
  }

  /// Connects (if the panel is in use and there is something to watch). Call
  /// when the app comes to the foreground.
  void activate() {
    if (!_bridge.isSupported) return;
    final wasForeground = _foreground;
    _foreground = true;
    if (_active && wasForeground) {
      // Already active (e.g. back from a system dialog). Only a link that was
      // not working is worth trying again; a changed choice has its own
      // listener.
      if (_isBroken(state.status)) _sync();
      return;
    }
    _update();
  }

  /// Lets go of the add-on. Call when the app goes to the background. The
  /// last counts stay in [state] until the next [activate] replaces them.
  void deactivate() {
    _foreground = false;
    _update();
  }

  // Brings the connection in line with "foreground and the panel placed".
  void _update() {
    final wanted =
        _bridge.isSupported &&
        _foreground &&
        ref.read(lineUnreadPanelPlacedProvider);
    if (wanted == _active) return;
    _active = wanted;
    if (wanted) {
      _sync();
      return;
    }
    _enqueue(() async {
      try {
        await _bridge.disconnect();
      } on Exception catch (e) {
        debugPrint('LineUnreadController: disconnect failed: $e');
      }
    });
  }

  void _onSnapshot(LineUnreadSnapshot snapshot) {
    final settings = _settings();
    // A late snapshot after letting go, or with nothing to watch, is stale.
    if (!_active || settings == null || settings.chatIds.isEmpty) return;
    // One registered before the body was switched off may still carry text.
    _publish(settings.includeBody ? snapshot : snapshot.withoutBody());
  }

  static bool _isBroken(LineUnreadStatus status) =>
      status == LineUnreadStatus.notConnected ||
      status == LineUnreadStatus.addonNotInstalled ||
      status == LineUnreadStatus.incompatible;

  void _publish(LineUnreadSnapshot snapshot) {
    if (!ref.mounted) return;
    ref.read(lineUnreadNamesProvider.notifier).learnRows(snapshot.rows);
    if (state != snapshot) state = snapshot;
  }

  LineUnreadSettings? _settings() =>
      ref.read(lineUnreadSettingsControllerProvider).value;

  void _sync() {
    final settings = _settings();
    // Not loaded yet: the settings listener calls this again once it is.
    if (settings == null) return;
    _enqueue(() async {
      if (!_active) return;
      // Switching the body off must not leave what was received on show.
      if (!settings.includeBody && state.hasBody) {
        _publish(state.withoutBody());
      }
      if (settings.chatIds.isEmpty) {
        try {
          await _bridge.disconnect();
        } on Exception catch (e) {
          debugPrint('LineUnreadController: disconnect failed: $e');
        }
        _publish(const LineUnreadSnapshot(LineUnreadStatus.noTargets));
        return;
      }
      try {
        await _bridge.connect(
          chatIds: settings.chatIds,
          includeBody: settings.includeBody,
          messageLimit: settings.messageLimit,
        );
      } on Exception catch (e) {
        debugPrint('LineUnreadController: connect failed: $e');
        _publish(const LineUnreadSnapshot(LineUnreadStatus.notConnected));
      }
    });
  }

  void _enqueue(Future<void> Function() task) {
    // A task that fails (even with an Error) must not stop the ones after it.
    _chain = _chain.then((_) => task()).catchError((Object e) {
      debugPrint('LineUnreadController: task failed: $e');
    });
  }
}
