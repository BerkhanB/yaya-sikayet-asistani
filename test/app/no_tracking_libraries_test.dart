import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app promises that no usage data goes to Google or anyone else.
void main() {
  final lock = File('pubspec.lock').readAsStringSync();

  test('no Google or tracking package is used', () {
    for (final name in ['google_mlkit', 'firebase', 'sentry', 'crashlytics']) {
      expect(lock, isNot(contains(name)), reason: name);
    }
  });

  test('geocoding asks OpenStreetMap only, not the phone (often Google)', () {
    expect(lock, isNot(contains('\n  geocoding')));
  });

  test('Android builds leave out Google Play services', () {
    expect(
      File('android/app/build.gradle.kts').readAsStringSync(),
      contains('exclude(group = "com.google.android.gms")'),
    );
  });

  test('ONNX Runtime stays on the version without Microsoft telemetry', () {
    // flutter_onnxruntime 1.10.0 brings ONNX Runtime 1.28.0. 1.32.0 reports
    // usage to Microsoft: look for "OneCollector" in libonnxruntime.so first.
    final version = RegExp(
      r'\n  flutter_onnxruntime:\r?\n(?:    .*\r?\n)*?    version: "([^"]+)"',
    ).firstMatch(lock)?.group(1);
    expect(version, '1.10.0');
  });
}
