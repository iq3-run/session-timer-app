import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Flutter only collects the licences of Dart packages, so the native Android
// libraries in the APK are listed by hand. Update this when a plugin pulls in
// a new library (`gradlew app:dependencies`).
const List<({String asset, List<String> packages})> _androidLicenses = [
  (
    asset: 'assets/licenses/apache-2.0.txt',
    packages: [
      'AndroidX',
      'Kotlin / kotlinx.coroutines',
      'Gson',
      'Okio',
      'Guava (listenablefuture)',
      'ReLinker',
      'JetBrains annotations',
      'JSpecify',
      'Error Prone annotations',
    ],
  ),
  (
    asset: 'assets/licenses/protobuf.txt',
    packages: ['Protocol Buffers (AndroidX DataStore / Glance)'],
  ),
  (
    asset: 'assets/licenses/desugar_jdk_libs.txt',
    // The GPL text alone does not say where the source is. Keep the version in
    // step with android/app/build.gradle.kts.
    packages: [
      'desugar_jdk_libs 2.1.4 (https://github.com/google/desugar_jdk_libs)',
    ],
  ),
];

/// Adds the native Android libraries to the licence page.
void registerAndroidLicenses() {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  LicenseRegistry.addLicense(_androidLicenseEntries);
}

Stream<LicenseEntry> _androidLicenseEntries() async* {
  for (final license in _androidLicenses) {
    yield LicenseEntryWithLineBreaks(
      license.packages,
      await rootBundle.loadString(license.asset),
    );
  }
}
