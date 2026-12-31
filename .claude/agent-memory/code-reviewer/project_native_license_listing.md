---
name: native-license-listing
description: Hand-maintained Android native licence list - verified facts about CRLF safety, coverage method, and what releaseRuntimeClasspath omits
metadata:
  type: project
---

`lib/core/licenses/android_licenses.dart` lists native libraries by hand (reviewed 2026-12-31 JST, clean).

- CRLF on this checkout is safe: `LicenseEntryWithLineBreaks` strips CR (verified in Flutter SDK `licenses.dart`). Do not re-flag missing `.gitattributes` for these assets.
- No try/catch around `rootBundle.loadString` is fine: bundled assets, and the error already names the key.
- `desugar_jdk_libs` is `coreLibraryDesugaring`, so it never shows in `releaseRuntimeClasspath`; check `android/app/build.gradle.kts` too when re-checking coverage.
- `io.flutter:*` engine/embedding and Dart plugin native code (`libdartjni.so`) are covered by Flutter's NOTICES.
