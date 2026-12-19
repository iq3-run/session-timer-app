import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the panel layout is being edited (panels can be moved, resized,
/// removed and added). Not persisted: the app always starts in normal use.
final panelEditModeProvider = NotifierProvider<PanelEditMode, bool>(
  PanelEditMode.new,
);

class PanelEditMode extends Notifier<bool> {
  @override
  bool build() => false;

  // Not a setter: Riverpod notifiers expose their value through `state`.
  // ignore: use_setters_to_change_properties
  void set({required bool editing}) => state = editing;
}
