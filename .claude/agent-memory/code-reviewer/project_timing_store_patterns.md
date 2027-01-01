---
name: timing-store-patterns
description: Review traps for packages/timing_store (local Android plugin, issue #185) - Unit passed to result.success, test doubles that differ from Android
metadata:
  type: project
---

Found in the first review of the plugin (2027-01-01 JST, branch claude/timing-store-plugin).

- `result.success(<Unit function>())` always fails: StandardMessageCodec has no `kotlin.Unit` case (verified by javap on flutter.jar). Dart tests mock the channel and Kotlin tests skip the plugin class, so build and tests stay green.
- **How to apply:** in any Kotlin MethodChannel handler, check that every `success` argument is null or a codec type.
- Kotlin unit tests use `org.json:json`, not Android's `org.json`, and a `Files.move` fake for `Os.rename` (which throws `ErrnoException`, not `IOException`). Do not treat a passing test as proof of device behaviour in those two areas.
- Dart side (lib/core/timing, reviewed 2027-01-01 JST): `test/core/timing/fake_timing_store.dart` is more lenient than native. Native `append`/`commit` throw on a corrupt or newer-schema file and `append` returns null at 100 pending; check the fake before trusting a test.
- `T` is small (about device uptime, not epoch) but test doubles use the wall clock as `T`. `deadlineT` may be negative and is read as signed. Check any `t - something` that is persisted with a small `T`.
- `TimingView` has value equality, so a refresh with nothing new notifies no listener; `clockChanges` breaks equality when the device clock moved by more than a second, so that wall-clock instants are worked out again.
- The inbox can hold operations recorded before a reboot (widget taps with Dart not run), so anything that depends on "before or after the reboot" must be decided per operation, not per processing run.
- Notification candidates watch a `select` of the timer's instants only (deadline, base, clockChanges, first-load pending), on purpose: rescheduling drops late inexact alarms. A new input of timer events must be added to that record.
- `timingControllerProvider` has `retry: null`, so a failed first load recovers only on resume or a user operation.

Widgets on the store (PR-B 4a, reviewed 2027-01-01 JST). Checked, do not re-derive: Chronometer base math in `TimingWidgetState`, per-button PendingIntent identity (data URI), commit revision check gives apply-once.
- home_widget 0.11.0 has an empty library manifest: removing the app's `<receiver>` entry really removes that component.
- "Unstaged changes are line-ending noise" can be false: compare with `git.exe diff --ignore-space-at-eol` (an unstaged `dart format` fix was found this way).
- Old timing keys (2 app prefs, 3 home_widget) are deleted at launch, not migrated; list verified against origin/main history. home_widget 0.11.0 `saveWidgetData(key, null)` really removes the key (verified in plugin Kotlin).
- `toggleStopwatch` is the only controller action that reads state to choose its operation (reviewed 2027-01-01 JST); all others, and widget buttons, record explicit actions resolved at their own `t`. It previews the inbox only while `_unapplied`, which only `_send` sets: a failed `build`/`refresh` commit does not.
