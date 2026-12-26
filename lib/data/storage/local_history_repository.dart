import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/validators/safe_path_validator.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/services/service_interfaces.dart';
import 'aes_gcm_cipher.dart';
import 'secure_kv_store.dart';

/// Encrypted local-only incident/history repository using AES-256-GCM.
///
/// Safety invariants:
/// - Never silently overwrites undecryptable existing history ciphertext.
/// - Strips external `photoPaths` and validates incident IDs on `importJson`.
class LocalHistoryRepository implements HistoryRepository {
  static const String _legacyPlaintextKey = 'sikayet_complaint_history_v1';
  static const String _encryptedBlobKey = 'sikayet_complaint_history_enc_v2';

  final AesGcmCipher _cipher;
  bool _hasUnreadableData = false;
  String? _lastError;

  bool get hasUnreadableData => _hasUnreadableData;
  String? get lastError => _lastError;

  LocalHistoryRepository({
    SecureKeyValueStore? secureStore,
    AesGcmCipher? cipher,
  }) : _cipher = cipher ??
            AesGcmCipher(secureStore ?? FlutterSecureStorageKvStore());

  @override
  Future<List<ComplaintRecord>> loadAll() async {
    _hasUnreadableData = false;
    _lastError = null;

    final prefs = await SharedPreferences.getInstance();
    final encrypted = prefs.getString(_encryptedBlobKey);
    if (encrypted != null && encrypted.isNotEmpty) {
      try {
        final clear = await _cipher.decryptOrThrow(encrypted);
        return _decodeListOrThrow(clear);
      } catch (e) {
        _hasUnreadableData = true;
        _lastError =
            'Şifreli geçmiş verisi çözülemedi (veri kaybını önlemek için üzerine yazma engellendi): $e';
        return [];
      }
    }

    // One-time migration from legacy plaintext key -> AES-256-GCM ciphertext.
    final legacyRaw = prefs.getString(_legacyPlaintextKey);
    if (legacyRaw != null && legacyRaw.isNotEmpty) {
      try {
        final migrated = _decodeListOrThrow(legacyRaw);
        await _saveAll(migrated);
        await prefs.remove(_legacyPlaintextKey);
        return migrated;
      } catch (e) {
        _hasUnreadableData = true;
        _lastError = 'Eski geçmiş verisi taşınamadı: $e';
        return [];
      }
    }

    return [];
  }

  List<ComplaintRecord> _decodeListOrThrow(String rawJson) {
    final list = jsonDecode(rawJson) as List<dynamic>;
    final records = list
        .map((e) => ComplaintRecord.fromJson(e as Map<String, dynamic>))
        .map(
          (r) => r.copyWith(
            photoPaths: SafePathValidator.filterSafeImagePaths(r.photoPaths),
          ),
        )
        .toList();
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return records;
  }

  Future<void> _saveAll(List<ComplaintRecord> records) async {
    if (_hasUnreadableData) {
      throw const StorageDecryptionException(
        'Çözülemeyen mevcut geçmiş verisi korunuyor. Veri kaybını önlemek için yazma işlemi durduruldu.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final existingCipher = prefs.getString(_encryptedBlobKey);
    final plaintext = jsonEncode(records.map((r) => r.toJson()).toList());
    final envelope = await _cipher.encryptString(
      plaintext,
      existingCiphertextPresent:
          existingCipher != null && existingCipher.isNotEmpty,
    );
    await prefs.setString(_encryptedBlobKey, envelope);
    if (prefs.containsKey(_legacyPlaintextKey)) {
      await prefs.remove(_legacyPlaintextKey);
    }
  }

  @override
  Future<void> add(ComplaintRecord record) async {
    final all = await loadAll();
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'Geçmiş deposu okunamadığı için kayıt eklenemedi.',
      );
    }
    final safeRecord = record.copyWith(
      photoPaths: SafePathValidator.filterSafeImagePaths(record.photoPaths),
    );
    all.insert(0, safeRecord);
    await _saveAll(all);
  }

  @override
  Future<void> update(ComplaintRecord record) async {
    final all = await loadAll();
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'Geçmiş deposu okunamadığı için kayıt güncellenemedi.',
      );
    }
    final idx = all.indexWhere((r) => r.id == record.id);
    if (idx >= 0) {
      all[idx] = record.copyWith(
        photoPaths: SafePathValidator.filterSafeImagePaths(record.photoPaths),
      );
      await _saveAll(all);
    }
  }

  @override
  Future<void> delete(String id) async {
    final all = await loadAll();
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'Geçmiş deposu okunamadığı için kayıt silinemedi.',
      );
    }
    all.removeWhere((r) => r.id == id);
    await _saveAll(all);
  }

  @override
  Future<void> clearAll() async {
    _hasUnreadableData = false;
    _lastError = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_encryptedBlobKey);
    await prefs.remove(_legacyPlaintextKey);
  }

  @override
  Future<String> exportJson() async {
    final all = await loadAll();
    const encoder = JsonEncoder.withIndent('  ');
    // Omit device-local photoPaths from portable JSON export.
    return encoder.convert(
      all.map((r) => r.copyWith(photoPaths: const []).toJson()).toList(),
    );
  }

  @override
  Future<int> importJson(String rawJson) async {
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    final incoming = <ComplaintRecord>[];
    for (final item in decoded) {
      final rec = ComplaintRecord.fromJson(item as Map<String, dynamic>);
      if (!SafePathValidator.isSafeIncidentId(rec.id)) {
        throw FormatException('Geçersiz olay kimliği: ${rec.id}');
      }
      // Security: Never accept arbitrary local filesystem paths from external JSON!
      incoming.add(rec.copyWith(photoPaths: const []));
    }

    final existing = await loadAll();
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'Geçmiş deposu okunamadığı için içe aktarma durduruldu.',
      );
    }
    final existingIds = existing.map((e) => e.id).toSet();
    var added = 0;
    for (final rec in incoming) {
      if (existingIds.add(rec.id)) {
        existing.add(rec);
        added++;
      }
    }
    existing.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _saveAll(existing);
    return added;
  }
}
