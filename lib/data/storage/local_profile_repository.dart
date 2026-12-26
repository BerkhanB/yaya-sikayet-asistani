import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/user_profile.dart';
import '../../domain/services/service_interfaces.dart';
import 'aes_gcm_cipher.dart';
import 'secure_kv_store.dart';

/// Encrypted local-only profile repository (Android Keystore / iOS Keychain + AES-256-GCM).
/// Refuses silent overwrite when existing encrypted data cannot be decrypted.
class LocalProfileRepository implements ProfileRepository {
  static const String _legacyPlaintextKey = 'sikayet_user_profile_v1';
  static const String _encryptedKey = 'sikayet_user_profile_enc_v2';

  final SecureKeyValueStore _secureStore;
  final AesGcmCipher _cipher;
  bool _hasUnreadableData = false;
  String? _lastError;

  bool get hasUnreadableData => _hasUnreadableData;
  String? get lastError => _lastError;

  LocalProfileRepository({
    SecureKeyValueStore? secureStore,
    AesGcmCipher? cipher,
  })  : _secureStore = secureStore ?? FlutterSecureStorageKvStore(),
        _cipher = cipher ??
            AesGcmCipher(secureStore ?? FlutterSecureStorageKvStore());

  @override
  Future<UserProfile> load() async {
    _hasUnreadableData = false;
    _lastError = null;

    String? encrypted;
    try {
      encrypted = await _secureStore.read(_encryptedKey);
    } catch (e) {
      _hasUnreadableData = true;
      _lastError = 'Güvenli profil deposuna erişilemedi: $e';
      return const UserProfile();
    }

    if (encrypted != null && encrypted.isNotEmpty) {
      try {
        final clear = await _cipher.decryptOrThrow(encrypted);
        return UserProfile.fromJson(
          jsonDecode(clear) as Map<String, dynamic>,
        );
      } catch (e) {
        _hasUnreadableData = true;
        _lastError =
            'Şifreli profil verisi çözülemedi (veri korunuyor): $e';
        return const UserProfile();
      }
    }

    // One-time migration from legacy plaintext SharedPreferences -> encrypted store.
    final prefs = await SharedPreferences.getInstance();
    final legacyRaw = prefs.getString(_legacyPlaintextKey);
    if (legacyRaw != null && legacyRaw.isNotEmpty) {
      try {
        final migrated = UserProfile.fromJson(
          jsonDecode(legacyRaw) as Map<String, dynamic>,
        );
        await save(migrated);
        await prefs.remove(_legacyPlaintextKey);
        return migrated;
      } catch (e) {
        _hasUnreadableData = true;
        _lastError = 'Eski profil verisi taşınamadı: $e';
        return const UserProfile();
      }
    }

    return const UserProfile();
  }

  @override
  Future<void> save(UserProfile profile) async {
    if (_hasUnreadableData) {
      throw const StorageDecryptionException(
        'Çözülemeyen mevcut profil verisi korunuyor. Üzerine yazmadan önce "Tüm Yerel Verileri Sil" ile sıfırlayın.',
      );
    }
    final existingCipher = await _secureStore.read(_encryptedKey);
    final plaintext = jsonEncode(profile.toJson());
    final envelope = await _cipher.encryptString(
      plaintext,
      existingCiphertextPresent:
          existingCipher != null && existingCipher.isNotEmpty,
    );
    await _secureStore.write(_encryptedKey, envelope);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_legacyPlaintextKey)) {
      await prefs.remove(_legacyPlaintextKey);
    }
  }

  @override
  Future<void> clear() async {
    _hasUnreadableData = false;
    _lastError = null;
    await _secureStore.delete(_encryptedKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyPlaintextKey);
  }
}
