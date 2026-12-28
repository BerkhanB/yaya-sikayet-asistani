import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/validators/safe_path_validator.dart';
import '../../domain/models/complaint_draft.dart';
import 'aes_gcm_cipher.dart';
import 'secure_kv_store.dart';

class SavedDraftEntry {
  final ComplaintDraft draft;
  final DateTime savedAt;
  final bool manualDescriptionEdited;
  final bool manual112Edited;
  final bool manualShortEdited;

  const SavedDraftEntry({
    required this.draft,
    required this.savedAt,
    required this.manualDescriptionEdited,
    this.manual112Edited = false,
    this.manualShortEdited = false,
  });
}

/// AES-256-GCM encrypted autosave store for in-progress complaint drafts.
/// Never silently wipes undecryptable blobs on transient keystore errors;
/// validates stored photo paths before restoration.
class LocalDraftRepository {
  static const String _storageKey = 'sikayet_autosave_draft_enc_v1';

  final AesGcmCipher _cipher;
  bool _hasUnreadableData = false;
  String? _lastError;

  bool get hasUnreadableData => _hasUnreadableData;
  String? get lastError => _lastError;

  LocalDraftRepository({
    SecureKeyValueStore? secureStore,
    AesGcmCipher? cipher,
  }) : _cipher = cipher ??
            AesGcmCipher(secureStore ?? FlutterSecureStorageKvStore());

  Future<void> save(
    ComplaintDraft draft, {
    bool manualDescriptionEdited = false,
    bool manual112Edited = false,
    bool manualShortEdited = false,
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final existingCipher = prefs.getString(_storageKey);
    final sanitizedDraft = draft.copyWith(
      photoPaths: SafePathValidator.filterSafeImagePaths(draft.photoPaths),
    );
    final payload = jsonEncode({
      'savedAt': (now ?? DateTime.now()).toIso8601String(),
      'manualDescriptionEdited': manualDescriptionEdited,
      'manual112Edited': manual112Edited,
      'manualShortEdited': manualShortEdited,
      'draft': sanitizedDraft.toJson(),
    });
    final encrypted = await _cipher.encryptString(
      payload,
      existingCiphertextPresent:
          existingCipher != null && existingCipher.isNotEmpty && _hasUnreadableData,
    );
    await prefs.setString(_storageKey, encrypted);
    _hasUnreadableData = false;
    _lastError = null;
  }

  Future<SavedDraftEntry?> loadIfFresh({
    Duration maxAge = const Duration(hours: 24),
    DateTime? now,
  }) async {
    _hasUnreadableData = false;
    _lastError = null;

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return null;

    String clear;
    try {
      clear = await _cipher.decryptOrThrow(raw);
    } catch (e) {
      // Do NOT silently destroy encrypted draft on transient keystore error!
      _hasUnreadableData = true;
      _lastError = 'Yarım kalan şifreli taslak okunamadı: $e';
      return null;
    }

    try {
      final map = jsonDecode(clear) as Map<String, dynamic>;
      final savedAt = DateTime.parse(map['savedAt'] as String);
      final current = now ?? DateTime.now();
      if (current.difference(savedAt) > maxAge) {
        await clearSaved();
        return null;
      }
      final rawDraft =
          ComplaintDraft.fromJson(map['draft'] as Map<String, dynamic>);
      final safePhotos =
          SafePathValidator.filterSafeImagePaths(rawDraft.photoPaths);
      final safePhotoSet = safePhotos.toSet();
      final safeCandidates = rawDraft.plateCandidates
          .where(
            (c) =>
                c.sourcePhotoPath == null ||
                safePhotoSet.contains(c.sourcePhotoPath),
          )
          .toList();
      final sanitizedDraft = rawDraft.copyWith(
        photoPaths: safePhotos,
        plateCandidates: safeCandidates,
      );
      return SavedDraftEntry(
        draft: sanitizedDraft,
        savedAt: savedAt,
        manualDescriptionEdited:
            (map['manualDescriptionEdited'] ?? false) as bool,
        manual112Edited: (map['manual112Edited'] ?? false) as bool,
        manualShortEdited: (map['manualShortEdited'] ?? false) as bool,
      );
    } catch (e) {
      _hasUnreadableData = true;
      _lastError = 'Taslak verisi ayrıştırılamadı: $e';
      return null;
    }
  }

  Future<void> clearSaved() async {
    _hasUnreadableData = false;
    _lastError = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}
