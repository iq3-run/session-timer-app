import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/licenses/android_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Map<String, String>> registeredTexts() async {
    LicenseRegistry.reset();
    registerAndroidLicenses();
    return {
      await for (final entry in LicenseRegistry.licenses)
        for (final package in entry.packages)
          package: entry.paragraphs.map((p) => p.text).join('\n'),
    };
  }

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    LicenseRegistry.reset();
  });

  test('lists the native libraries with their bundled licence text', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    final texts = await registeredTexts();

    expect(
      texts.keys,
      containsAll([
        'AndroidX',
        'Kotlin / kotlinx.coroutines',
        'Gson',
        'Okio',
        'Guava (listenablefuture)',
        'ReLinker',
        'JetBrains annotations',
        'JSpecify',
        'Error Prone annotations',
      ]),
    );
    expect(texts['AndroidX'], contains('Apache License'));
    expect(
      texts['Protocol Buffers (AndroidX DataStore / Glance)'],
      contains('Google Inc.'),
    );
    expect(
      texts['desugar_jdk_libs 2.1.4 (https://github.com/google/desugar_jdk_libs)'],
      contains('"CLASSPATH" EXCEPTION'),
    );
  });

  test('adds nothing on other platforms', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    expect(await registeredTexts(), isEmpty);
  });
}
