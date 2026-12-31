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
