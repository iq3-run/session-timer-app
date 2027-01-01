import 'dart:convert';

import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/session_plan/session_plan_controller.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';

/// Who wrote the bundle, so a JSON from somewhere else is refused up front.
const settingsBundleApp = 'session-timer';

/// The bundle's layout. Bumped when it changes in a way an older app can't
/// read; a bundle of any other format is refused whole rather than half-read.
const settingsBundleFormat = 1;

/// What can be moved between devices.
///
/// Running state — a started stopwatch or timer, the completion time — is
/// deliberately not here: carried to another device it would resume a
/// session that is not happening there.
enum TransferGroup {
  /// How the app looks and behaves. Always part of a bundle.
  settings('settings', '設定'),

  /// What the user entered: the schedule, the plan and the target times.
  data('data', 'スケジュール・計画・指定時刻');

  const TransferGroup(this.jsonKey, this.label);

  final String jsonKey;
  final String label;
}

/// How a stored value is kept in `SharedPreferences`.
enum TransferKind {
  /// A JSON document stored as a string (a map or a list).
  json,
  boolean,
}

class TransferKey {
  const TransferKey(this.key, this.group, this.label, [this.kind = .json]);

  final String key;
  final TransferGroup group;

  /// Shown on the import preview.
  final String label;
  final TransferKind kind;
}

/// Every stored value that is exported, in the order they are listed.
const transferKeys = <TransferKey>[
  TransferKey(panelLayoutsJsonKey, .settings, 'パネルの配置'),
  TransferKey(timerNamesJsonKey, .settings, 'タイマーの名前'),
  TransferKey(analogClockJsonKey, .settings, 'アナログ時計の設定'),
  TransferKey(minutesLaterJsonKey, .settings, '○分後の時刻の設定'),
  TransferKey(autoDimSettingsJsonKey, .settings, '画面を暗くする設定'),
  TransferKey(keepScreenOnKey, .settings, '画面を消灯しない設定', .boolean),
  TransferKey(flashPointsMinutesJsonKey, .settings, 'フラッシュポイント'),
  // The pre-"組" schedule format is still read when the book is missing, so
  // it travels too: a device that never saved the book still has its list.
  TransferKey(sessionEventsJsonKey, .data, 'セッションスケジュール（旧形式）'),
  TransferKey(sessionEventsBookJsonKey, .data, 'セッションスケジュール'),
  // The pre-"組" plan format is still read when the book is missing, so it
  // travels too: a device that never saved the book still has its plan.
  TransferKey(sessionPlanJsonKey, .data, 'セッション計画（旧形式）'),
  TransferKey(sessionPlanBookJsonKey, .data, 'セッション計画'),
  TransferKey(timeTargetsJsonKey, .data, '指定時刻'),
];

Iterable<TransferKey> keysOf(TransferGroup group) =>
    transferKeys.where((k) => k.group == group);

/// A bundle that has been read and checked, ready to be applied.
class SettingsBundle {
  const SettingsBundle({
    required this.exportedAt,
    required this.settings,
    required this.data,
  });

  final DateTime? exportedAt;

  /// Stored key → decoded value, or null when the bundle has no such group.
  /// An empty map is a real answer: "everything is at its default".
  final Map<String, Object>? settings;
  final Map<String, Object>? data;

  Map<String, Object>? valuesOf(TransferGroup group) =>
      group == TransferGroup.settings ? settings : data;

  bool has(TransferGroup group) => valuesOf(group) != null;
}

/// Either a [bundle] or the reason there is none.
class BundleParseResult {
  const BundleParseResult.ok(SettingsBundle this.bundle) : error = null;
  const BundleParseResult.failure(String this.error) : bundle = null;

  final SettingsBundle? bundle;
  final String? error;
}

/// Builds the text to copy. [read] returns what is stored under a key (a
/// string, a bool, or null), so this stays free of `SharedPreferences`.
///
/// Only the [groups] asked for are written, so the data can go without the
/// settings and the other way round. A stored string that is not valid JSON
/// is left out rather than exported as garbage the other device would then
/// refuse.
String encodeBundle({
  required Object? Function(String key) read,
  required DateTime now,
  required Set<TransferGroup> groups,
}) {
  Map<String, Object> collect(TransferGroup group) {
    final out = <String, Object>{};
    for (final k in keysOf(group)) {
      final stored = read(k.key);
      switch (k.kind) {
        case .boolean:
          if (stored is bool) out[k.key] = stored;
        case .json:
          if (stored is! String) continue;
          try {
            final decoded = jsonDecode(stored);
            if (decoded is Map || decoded is List) {
              out[k.key] = decoded as Object;
            }
          } on FormatException {
            continue;
          }
      }
    }
    return out;
  }

  return const JsonEncoder.withIndent('  ').convert({
    'app': settingsBundleApp,
    'format': settingsBundleFormat,
    'exportedAt': now.toUtc().toIso8601String(),
    for (final group in TransferGroup.values)
      if (groups.contains(group)) group.jsonKey: collect(group),
  });
}

/// Reads pasted [text]. Anything unexpected refuses the whole bundle: a
/// half-applied import is worse than none.
BundleParseResult parseBundle(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return const BundleParseResult.failure('貼り付けた内容が空です。');
  }
  if (trimmed.length > maxBundleLength) {
    return const BundleParseResult.failure('内容が大きすぎて取り込めません。');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    return const BundleParseResult.failure(
      '読み込めません。書き出した内容を、そのまま全部貼り付けてください。',
    );
  }
  if (decoded is! Map<String, dynamic>) {
    return const BundleParseResult.failure('このアプリの書き出しではありません。');
  }
  if (decoded['app'] != settingsBundleApp) {
    return const BundleParseResult.failure('このアプリの書き出しではありません。');
  }
  final format = decoded['format'];
  if (format != settingsBundleFormat) {
    return BundleParseResult.failure(
      format is int && format > settingsBundleFormat
          ? '新しいバージョンのアプリで書き出されています。'
                'このアプリを更新してから、取り込んでください。'
          : '対応していない形式です。',
    );
  }

  final groups = <TransferGroup, Map<String, Object>?>{};
  for (final group in TransferGroup.values) {
    final raw = decoded[group.jsonKey];
    if (raw == null) {
      groups[group] = null;
      continue;
    }
    if (raw is! Map<String, dynamic>) {
      return BundleParseResult.failure('「${group.label}」の内容が不正です。');
    }
    final values = <String, Object>{};
    // Keys this app doesn't know (from a newer minor change) are ignored.
    for (final k in keysOf(group)) {
      if (!raw.containsKey(k.key)) continue;
      final value = raw[k.key];
      final valid = switch (k.kind) {
        .boolean => value is bool,
        .json => _isPlausible(k.key, value),
      };
      if (!valid || value == null) {
        return BundleParseResult.failure('「${k.label}」の値が不正です。');
      }
      values[k.key] = value as Object;
    }
    groups[group] = values;
  }
  if (groups[TransferGroup.settings] == null &&
      groups[TransferGroup.data] == null) {
    return const BundleParseResult.failure('取り込める項目がありません。');
  }

  final exportedAtRaw = decoded['exportedAt'];
  return BundleParseResult.ok(
    SettingsBundle(
      exportedAt: exportedAtRaw is String
          ? DateTime.tryParse(exportedAtRaw)?.toLocal()
          : null,
      settings: groups[TransferGroup.settings],
      data: groups[TransferGroup.data],
    ),
  );
}

/// The longest text an import reads. A real export is a few kilobytes; this
/// only stops a paste that would freeze the screen or fill the storage.
const maxBundleLength = 1000000;

/// Whether [value] has the outline its key stores. The lists of entries must
/// hold objects, so a stray `[1, 2, 3]` can't replace a whole schedule with
/// nothing; what is inside each object is left to the app's own reader.
bool _isPlausible(String key, Object? value) {
  if (key == sessionEventsJsonKey || key == timeTargetsJsonKey) {
    return value is List && value.every((e) => e is Map);
  }
  if (key == sessionPlanBookJsonKey || key == sessionEventsBookJsonKey) {
    return value is Map;
  }
  return value is Map || value is List;
}

/// The lines of the import preview for [group]: what the bundle holds, and
/// for settings the ones it leaves at their default.
List<String> describeGroup(SettingsBundle bundle, TransferGroup group) {
  final values = bundle.valuesOf(group);
  if (values == null) return const [];
  final lines = <String>[];
  for (final k in keysOf(group)) {
    final value = values[k.key];
    if (value == null) continue;
    final count = _countOf(k.key, value);
    lines.add(count == null ? k.label : '${k.label}（$count 件）');
  }
  if (lines.isEmpty) {
    lines.add(
      group == TransferGroup.data ? '（空：この端末のスケジュール・計画・指定時刻が消えます）' : '（すべて初期値）',
    );
  }
  return lines;
}

int? _countOf(String key, Object value) {
  if ((key == sessionPlanBookJsonKey || key == sessionEventsBookJsonKey) &&
      value is Map) {
    final sets = value['sets'];
    return sets is List ? sets.length : null;
  }
  if (key == sessionEventsJsonKey || key == timeTargetsJsonKey) {
    return value is List ? value.length : null;
  }
  return null;
}
