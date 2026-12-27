/// Web stub: biometric prompt is unavailable in browser light mode.
class PlatformBiometricAuth {
  const PlatformBiometricAuth();

  bool get isSupported => false;

  Future<bool> authenticate({required String reason}) async => false;
}
