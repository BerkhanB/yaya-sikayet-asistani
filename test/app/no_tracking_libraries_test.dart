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

  // Changed by the user's decision: the phone's address service (often
  // Google's) is used after permission and can be switched off, see
  // phone_address_test.dart. Its use stays in one file.
  test('the phone address service is called in one place only', () {
    final users = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('package:geocoding/'))
          file.uri.pathSegments.last,
    ];
    expect(users, ['phone_address_mobile.dart']);
  });

  // The exclusion in build.gradle.kts became unnecessary: the package that
  // needed Google Play services is now a copy without them.
  test('the GPS code is the copy without Google Play services', () {
    expect(lock, contains('path: "third_party/geolocator_android"'));
    final android = Directory('third_party/geolocator_android/android');
    for (final file in android.listSync(recursive: true).whereType<File>()) {
      expect(
        file.readAsStringSync(),
        isNot(contains('com.google.android.gms')),
        reason: file.path,
      );
    }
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
