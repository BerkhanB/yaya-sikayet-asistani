import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Platform-safe key-value interface backed by Android Keystore / iOS Keychain
/// on mobile, and cleanly mockable in unit tests.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

class FlutterSecureStorageKvStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;

  FlutterSecureStorageKvStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              // Do NOT silently resetOnError: prevents silent key destruction & data loss.
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      if (kIsWeb) return null;
      rethrow;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      if (!kIsWeb) rethrow;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (e) {
      if (!kIsWeb) rethrow;
    }
  }

  @override
  Future<void> deleteAll() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      if (!kIsWeb) rethrow;
    }
  }
}

/// In-memory secure store for deterministic unit tests (supports failure injection).
class InMemorySecureKvStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('Simulated keystore read failure');
    return _map[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('Simulated keystore write failure');
    _map[key] = value;
  }

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<void> deleteAll() async => _map.clear();
}
