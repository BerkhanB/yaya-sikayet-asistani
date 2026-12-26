import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'secure_kv_store.dart';

class StorageDecryptionException implements Exception {
  final String message;

  const StorageDecryptionException(this.message);

  @override
  String toString() => 'StorageDecryptionException: $message';
}

/// Pure-Dart AES-256-GCM authenticated encryption backed by a random 256-bit
/// master key stored in Android Keystore / iOS Keychain via SecureKeyValueStore.
///
/// Key safety invariants:
/// - All key reads and initializations are serialized via `_withKeyLock`, so
///   concurrent encrypt/decrypt calls can NEVER generate multiple master keys.
/// - `decryptString` / `decryptOrThrow` NEVER create or overwrite the master key.
/// - Keystore read failures propagate instead of silently rotating the key.
/// - Writing checks for an existing key first and refuses to rotate if `existingCiphertextPresent` is true.
class AesGcmCipher {
  static const String masterKeyStorageKey = 'sikayet_master_aes256_key_v1';
  static const String _envelopePrefix = 'v1:';

  final SecureKeyValueStore _keyStore;
  final AesGcm _algorithm = AesGcm.with256bits();
  SecretKey? _cachedKey;
  Future<void>? _keyLock;

  AesGcmCipher(this._keyStore);

  Future<T> _withKeyLock<T>(Future<T> Function() action) async {
    while (_keyLock != null) {
      await _keyLock;
    }
    final completer = Completer<void>();
    _keyLock = completer.future;
    try {
      return await action();
    } finally {
      _keyLock = null;
      completer.complete();
    }
  }

  Future<SecretKey?> _readExistingKeyUnlocked() async {
    if (_cachedKey != null) return _cachedKey!;
    final stored = await _keyStore.read(masterKeyStorageKey);
    if (stored == null || stored.isEmpty) return null;
    try {
      final bytes = base64Decode(stored);
      if (bytes.length != 32) {
        throw const StorageDecryptionException(
          'Şifreleme anahtarı bozuk uzunlukta.',
        );
      }
      _cachedKey = SecretKey(bytes);
      return _cachedKey!;
    } on StorageDecryptionException {
      rethrow;
    } catch (_) {
      throw const StorageDecryptionException(
        'Şifreleme anahtarı çözümlenemedi.',
      );
    }
  }

  Future<SecretKey?> _readExistingKey() {
    if (_cachedKey != null) return Future.value(_cachedKey);
    return _withKeyLock(_readExistingKeyUnlocked);
  }

  Future<SecretKey> _getOrCreateKeyForWrite({
    bool existingCiphertextPresent = false,
  }) {
    if (_cachedKey != null) return Future.value(_cachedKey!);
    return _withKeyLock(() async {
      final existing = await _readExistingKeyUnlocked();
      if (existing != null) return existing;

      if (existingCiphertextPresent) {
        throw const StorageDecryptionException(
          'Mevcut şifreli veri bulundu ancak şifreleme anahtarı erişilemiyor; veri kaybını önlemek için yeni anahtar üretilmedi.',
        );
      }

      final rng = Random.secure();
      final keyBytes = List<int>.generate(32, (_) => rng.nextInt(256));
      await _keyStore.write(masterKeyStorageKey, base64Encode(keyBytes));
      _cachedKey = SecretKey(keyBytes);
      return _cachedKey!;
    });
  }

  Future<String> encryptString(
    String plaintext, {
    bool existingCiphertextPresent = false,
  }) async {
    final secretKey = await _getOrCreateKeyForWrite(
      existingCiphertextPresent: existingCiphertextPresent,
    );
    final box = await _algorithm.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
    );
    return '$_envelopePrefix'
        '${base64Encode(box.nonce)}:'
        '${base64Encode(box.cipherText)}:'
        '${base64Encode(box.mac.bytes)}';
  }

  Future<String> decryptOrThrow(String envelope) async {
    if (!envelope.startsWith(_envelopePrefix)) {
      throw const StorageDecryptionException('Geçersiz şifreli veri biçimi.');
    }
    final parts = envelope.substring(_envelopePrefix.length).split(':');
    if (parts.length != 3) {
      throw const StorageDecryptionException('Eksik şifreli veri zarfı.');
    }

    final secretKey = await _readExistingKey();
    if (secretKey == null) {
      throw const StorageDecryptionException(
        'Şifreleme anahtarı bulunamadı.',
      );
    }

    try {
      final box = SecretBox(
        base64Decode(parts[1]),
        nonce: base64Decode(parts[0]),
        mac: Mac(base64Decode(parts[2])),
      );
      final clearBytes = await _algorithm.decrypt(box, secretKey: secretKey);
      return utf8.decode(clearBytes);
    } catch (_) {
      throw const StorageDecryptionException(
        'Şifreli veri doğrulanamadı veya anahtar uyuşmuyor.',
      );
    }
  }

  Future<String?> decryptString(String envelope) async {
    try {
      return await decryptOrThrow(envelope);
    } catch (_) {
      return null;
    }
  }

  void clearCachedKey() {
    _cachedKey = null;
  }
}
