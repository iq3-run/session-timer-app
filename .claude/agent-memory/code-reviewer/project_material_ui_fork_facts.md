---
name: material-ui-fork-facts
description: "material_ui (Flutter material fork) - LicenseRegistry, localizations and dark-theme facts verified for showLicensePage (issue #183)"
metadata:
  type: project
---

Verified 2026-12-31 JST against material_ui 1.11.1 source: its LicensePage reads `LicenseRegistry` from `flutter/foundation` (so Flutter NOTICES entries reach it); it ships its own `GlobalMaterialLocalizations` with `ja`; with `SessionTimerTheme.dark`, `cardColor` resolves to `colorScheme.surface` (black) with white text.
`LicenseRegistry.reset` in teardown is fine while the test file has one licence test (it also drops the binding default collector for that isolate).
