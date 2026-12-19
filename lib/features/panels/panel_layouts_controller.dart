import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

const panelLayoutsJsonKey = 'panel_layouts_json';

/// Format of the stored JSON. Bump when the shape changes in a way an older
/// reader would misread; stored data without one is read as this version.
const panelLayoutsVersion = 1;

final panelLayoutsControllerProvider =
    AsyncNotifierProvider<PanelLayoutsController, PanelLayouts>(
      PanelLayoutsController.new,
    );

/// The persisted portrait and landscape panel layouts. Each orientation
/// that is missing or unusable in storage gets its default.
class PanelLayoutsController extends MutationQueueNotifier<PanelLayouts> {
  @override
  @protected
  PanelLayouts get initialValue => defaultPanelLayouts;

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $panelLayoutsJsonKey';

  @override
  @protected
  Future<PanelLayouts> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(panelLayoutsJsonKey);
    if (raw is! String) return defaultPanelLayouts;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return defaultPanelLayouts;
    }
    if (decoded is! Map<String, dynamic>) return defaultPanelLayouts;
    // A newer format than this version understands: don't half-read it.
    final version = decoded['version'];
    if (version != null && version != panelLayoutsVersion) {
      return defaultPanelLayouts;
    }
    return PanelLayouts(
      portrait: _read(decoded['portrait']) ?? defaultPortraitLayout,
      landscape: _read(decoded['landscape']) ?? defaultLandscapeLayout,
    );
  }

  PanelLayout? _read(Object? json) =>
      json is Map<String, dynamic> ? PanelLayout.tryFromJson(json) : null;

  /// Replaces one orientation's layout. A layout that is not valid (see
  /// `PanelLayout.tryFromJson`) is ignored, so a buggy editor can't save a
  /// layout that would be thrown away at the next start (an empty layout
  /// included).
  Future<void> setLayout(PanelOrientation orientation, PanelLayout layout) {
    if (!layout.isValid) return Future.value();
    return mutate((layouts) => layouts.replacing(orientation, layout));
  }

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, PanelLayouts value) =>
      prefs.setString(
        panelLayoutsJsonKey,
        jsonEncode({
          'version': panelLayoutsVersion,
          'portrait': value.portrait.toJson(),
          'landscape': value.landscape.toJson(),
        }),
      );
}
