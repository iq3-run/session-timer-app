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
