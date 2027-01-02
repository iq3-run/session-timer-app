import 'package:flutter/foundation.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';

/// The screens' building blocks that can be placed on the panel grid. Each
/// has a stable [id] used in the stored layout, so renaming a constant never
/// invalidates what is saved.
enum PanelKind {
  clock('clock', '現在時刻'),
  completion('completion', '完了まで'),
  targets('targets', '指定時刻', scrollable: true),
  stopwatch('stopwatch', 'ストップウォッチ'),
  timer('timer', 'タイマー'),
  flashPoints('flashPoints', 'フラッシュポイント'),
  minutesLater('minutesLater', '○分後の時刻'),
  analogClock('analogClock', 'アナログ時計'),
  lineUnread('lineUnread', 'LINE 未読', scrollable: true);

  const PanelKind(this.id, this.label, {this.scrollable = false});

  final String id;
  final String label;

  /// Whether the panel's height grows with its content (a list). Such a panel
  /// is fitted to its cell by width only and scrolls when it is too tall,
  /// instead of being shrunk until it can no longer be read.
  final bool scrollable;

  /// Whether the panel has settings of its own, opened from the gear shown on
  /// it while the layout is being edited.
  bool get hasSettings =>
      this == analogClock ||
      this == timer ||
      (this == lineUnread && isAvailableHere);

  /// How many panels of this kind an orientation can hold, each with a number
  /// from 1 that says which one it is (the same number in portrait and
  /// landscape is the same thing). Null for a kind without numbers, whose
  /// panels all show the same.
  int? get maxNumber => switch (this) {
    timer => maxTimers,
    minutesLater => maxMinutesLaterPanels,
    _ => null,
  };

  /// Whether this kind can be added on this platform. The LINE unread panel
  /// needs the Android-only add-on; a layout that holds one anyway (restored
  /// from a backup made on Android) still shows it, as an explanation.
  bool get isAvailableHere =>
      this != lineUnread ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// The kind stored under [id], or null for an unknown one (e.g. written by
  /// a newer version of the app).
  static PanelKind? tryFromId(Object? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}
