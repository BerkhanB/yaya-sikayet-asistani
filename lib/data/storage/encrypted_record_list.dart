import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'aes_gcm_cipher.dart';
import 'secure_kv_store.dart';

/// Small list of things the user has approved, AES-256-GCM encrypted on this
/// device. Unreadable data is kept, never overwritten.
abstract class EncryptedRecordList<T> {
  final AesGcmCipher _cipher;
  bool _hasUnreadableData = false;
  String? _lastError;

  EncryptedRecordList({SecureKeyValueStore? secureStore, AesGcmCipher? cipher})
      : _cipher = cipher ??
            AesGcmCipher(secureStore ?? FlutterSecureStorageKvStore());

  bool get hasUnreadableData => _hasUnreadableData;
  String? get lastError => _lastError;

  String get storageKey;

  /// Name of the records in messages, e.g. "KVKK onay kayıtları".
  String get label;

  T fromJson(Map<String, dynamic> json);
  Map<String, dynamic> toJson(T record);
  bool isValid(T record);

  /// One record is kept for each key.
  String keyOf(T record);
  DateTime approvedAt(T record);

  /// The oldest records above this number are dropped; null keeps all.
  int? get maxRecords => null;

  /// Newest first.
  Future<List<T>> loadAll() async {
    _hasUnreadableData = false;
    _lastError = null;

    final prefs = await SharedPreferences.getInstance();
    final encrypted = prefs.getString(storageKey);
    if (encrypted == null || encrypted.isEmpty) return const [];

    try {
      final clear = await _cipher.decryptOrThrow(encrypted);
      return (jsonDecode(clear) as List<dynamic>)
          .map((e) => fromJson(e as Map<String, dynamic>))
          .where(isValid)
          .toList()
        ..sort((a, b) => approvedAt(b).compareTo(approvedAt(a)));
    } catch (e) {
      _hasUnreadableData = true;
      _lastError = '$label çözülemedi (veri korunuyor): $e';
      return const [];
    }
  }

  /// Adds the record; an older one with the same key goes.
  Future<List<T>> record(T record) => _change(
        (all) => all
          ..removeWhere((r) => keyOf(r) == keyOf(record))
          ..insert(0, record)
          ..length = math.min(all.length, maxRecords ?? all.length),
      );

  Future<List<T>> remove(String key) =>
      _change((all) => all..removeWhere((r) => keyOf(r) == key));

  Future<void> clearAll() => _inOrder(() async {
        _hasUnreadableData = false;
        _lastError = null;
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.remove(storageKey)) {
          throw StateError('$label silinemedi');
        }
      });

  Future<List<T>> _change(List<T> Function(List<T> all) update) =>
      _inOrder(() async {
        final all = List<T>.from(await loadAll());
        if (_hasUnreadableData) {
          throw StorageDecryptionException(
            '$label okunamadığı için değiştirilmedi. "Tüm Yerel Verileri Sil" ile sıfırlayın.',
          );
        }
        final updated = update(all);
        final prefs = await SharedPreferences.getInstance();
        final envelope = await _cipher.encryptString(
          jsonEncode(updated.map(toJson).toList()),
          existingCiphertextPresent:
              prefs.getString(storageKey)?.isNotEmpty ?? false,
        );
        await prefs.setString(storageKey, envelope);
        return updated;
      });

  Future<void> _last = Future<void>.value();

  Future<R> _inOrder<R>(Future<R> Function() action) {
    final next = _last.then((_) => action());
    _last = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }
}
