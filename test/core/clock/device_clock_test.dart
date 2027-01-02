import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('the stand-in store keeps the text and knows no boot count', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesClockReferenceStore(SharedPreferences.getInstance);

    expect(await store.read(), isNull);
    await store.write('text');
    expect(await store.read(), 'text');
    expect(await store.bootCount(), isNull);
  });
}
