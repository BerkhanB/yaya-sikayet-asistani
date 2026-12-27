import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Mobile biometric / device screen-lock authentication wrapper.
/// Never throws on missing hardware or user cancellation — returns `false`.
class PlatformBiometricAuth {
  final LocalAuthentication _auth;

  PlatformBiometricAuth({LocalAuthentication? auth})
      : _auth = auth ?? LocalAuthentication();

  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  Future<bool> authenticate({required String reason}) async {
    if (!isSupported) return false;
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
