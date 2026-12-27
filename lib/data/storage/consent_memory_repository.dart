import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'aes_gcm_cipher.dart';
import 'secure_kv_store.dart';

/// Encrypted local record proving the user previously checked a specific KVKK /
/// disclosure checkbox on a specific portal + form type with a matching text hash.
class ConsentApprovalRecord {
  final String portalId;
  final String formType;
  final String checkboxKey;
  final String textHash;
  final DateTime approvedAt;
  final String labelPreview;

  const ConsentApprovalRecord({
    required this.portalId,
    required this.formType,
    required this.checkboxKey,
    required this.textHash,
    required this.approvedAt,
    this.labelPreview = '',
  });

  String get compositeKey => '$portalId|$formType|$checkboxKey';

  String get formattedDate =>
      '${approvedAt.day.toString().padLeft(2, '0')}.'
      '${approvedAt.month.toString().padLeft(2, '0')}.'
      '${approvedAt.year}';

  Map<String, dynamic> toJson() => {
        'portalId': portalId,
        'formType': formType,
        'checkboxKey': checkboxKey,
        'textHash': textHash,
        'approvedAt': approvedAt.toIso8601String(),
        'labelPreview': labelPreview,
      };

  factory ConsentApprovalRecord.fromJson(Map<String, dynamic> json) {
    return ConsentApprovalRecord(
      portalId: (json['portalId'] ?? '') as String,
      formType: (json['formType'] ?? '') as String,
      checkboxKey: (json['checkboxKey'] ?? '') as String,
      textHash: (json['textHash'] ?? '') as String,
      approvedAt: DateTime.tryParse((json['approvedAt'] ?? '') as String) ??
          DateTime.now(),
      labelPreview: (json['labelPreview'] ?? '') as String,
    );
  }
}

/// Local AES-256-GCM encrypted repository for per-portal KVKK consent approvals (S-33).
/// Legacy `autoCheckConsents: true` NEVER counts as an approval record.
class ConsentMemoryRepository {
  static const String _encryptedKey = 'sikayet_consent_memory_enc_v1';

  final AesGcmCipher _cipher;
  bool _hasUnreadableData = false;
  String? _lastError;

  bool get hasUnreadableData => _hasUnreadableData;
  String? get lastError => _lastError;

  ConsentMemoryRepository({
    SecureKeyValueStore? secureStore,
    AesGcmCipher? cipher,
  }) : _cipher = cipher ??
            AesGcmCipher(secureStore ?? FlutterSecureStorageKvStore());

  Future<List<ConsentApprovalRecord>> loadAll() async {
    _hasUnreadableData = false;
    _lastError = null;

    final prefs = await SharedPreferences.getInstance();
    final encrypted = prefs.getString(_encryptedKey);
    if (encrypted == null || encrypted.isEmpty) return const [];

    try {
      final clear = await _cipher.decryptOrThrow(encrypted);
      final list = jsonDecode(clear) as List<dynamic>;
      final records = list
          .map((e) => ConsentApprovalRecord.fromJson(e as Map<String, dynamic>))
          .where((r) =>
              r.portalId.trim().isNotEmpty &&
              r.formType.trim().isNotEmpty &&
              r.checkboxKey.trim().isNotEmpty &&
              r.textHash.trim().isNotEmpty)
          .toList();
      records.sort((a, b) => b.approvedAt.compareTo(a.approvedAt));
      return records;
    } catch (e) {
      _hasUnreadableData = true;
      _lastError = 'KVKK onay kayıtları çözülemedi (veri korunuyor): $e';
      return const [];
    }
  }

  Future<void> _saveAll(List<ConsentApprovalRecord> records) async {
    if (_hasUnreadableData) {
      throw const StorageDecryptionException(
        'Çözülemeyen KVKK onay kayıtları korunuyor. Üzerine yazmadan önce "Tüm Yerel Verileri Sil" ile sıfırlayın.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final existingCipher = prefs.getString(_encryptedKey);
    final plaintext = jsonEncode(records.map((r) => r.toJson()).toList());
    final envelope = await _cipher.encryptString(
      plaintext,
      existingCiphertextPresent:
          existingCipher != null && existingCipher.isNotEmpty,
    );
    await prefs.setString(_encryptedKey, envelope);
  }

  Future<void> _mutationTail = Future<void>.value();

  Future<T> _mutate<T>(Future<T> Function() action) {
    final next = _mutationTail.then((_) => action());
    _mutationTail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<List<ConsentApprovalRecord>> recordApproval(
    ConsentApprovalRecord record,
  ) => _mutate(() async {
    final all = List<ConsentApprovalRecord>.from(await loadAll());
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'KVKK onay kayıtları okunamadığı için kaydedilemedi.',
      );
    }
    all.removeWhere((r) => r.compositeKey == record.compositeKey);
    all.insert(0, record);
    await _saveAll(all);
    return all;
  });

  Future<List<ConsentApprovalRecord>> revokeApproval(
    String compositeKey,
  ) => _mutate(() async {
    final all = List<ConsentApprovalRecord>.from(await loadAll());
    if (_hasUnreadableData) {
      throw StorageDecryptionException(
        _lastError ?? 'KVKK onay kayıtları okunamadığı için silinemedi.',
      );
    }
    all.removeWhere((r) => r.compositeKey == compositeKey);
    await _saveAll(all);
    return all;
  });

  Future<void> clearAll() => _mutate(() async {
    _hasUnreadableData = false;
    _lastError = null;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(_encryptedKey)) throw StateError("Consent storage could not be cleared");
  });
}
