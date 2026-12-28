import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/data/storage/aes_gcm_cipher.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/local_history_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/local_profile_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';

void main() {
  group('AesGcmCipher', () {
    test('encrypts plaintext without leaking PII and detects tampering',
        () async {
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      const secret = '{"tc":"10000000146","phone":"5321234567"}';

      final envelope = await cipher.encryptString(secret);
      expect(envelope.startsWith('v1:'), isTrue);
      expect(envelope.contains('10000000146'), isFalse);
      expect(envelope.contains('5321234567'), isFalse);

      final decrypted = await cipher.decryptString(envelope);
      expect(decrypted, secret);

      // Tamper with ciphertext -> GCM MAC must reject it.
      final tampered = '${envelope.substring(0, envelope.length - 2)}AA';
      expect(await cipher.decryptString(tampered), isNull);
    });

    test(
        'missing master key NEVER auto-rotates on decrypt or when existing ciphertext exists',
        () async {
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      final envelope = await cipher.encryptString('sensitive-data');

      // Simulate app restart with missing/unreadable key in keystore.
      await store.delete('sikayet_master_aes256_key_v1');
      cipher.clearCachedKey();

      await expectLater(
        cipher.decryptOrThrow(envelope),
        throwsA(isA<StorageDecryptionException>()),
      );
      // Key must NOT have been regenerated during decrypt!
      expect(await store.read('sikayet_master_aes256_key_v1'), isNull);

      // Encrypt with existingCiphertextPresent=true must also refuse rotation!
      await expectLater(
        cipher.encryptString('new-data', existingCiphertextPresent: true),
        throwsA(isA<StorageDecryptionException>()),
      );
      expect(await store.read('sikayet_master_aes256_key_v1'), isNull);
    });

    test(
        'parallel encryptString calls on cold start generate and write ONLY ONE master key',
        () async {
      final countingStore = _DelayedCountingKvStore();
      final cipher = AesGcmCipher(countingStore);

      final blobs = await Future.wait([
        cipher.encryptString('payload-1'),
        cipher.encryptString('payload-2'),
        cipher.encryptString('payload-3'),
        cipher.encryptString('payload-4'),
      ]);

      expect(countingStore.keyWriteCount, 1);

      // Fresh cipher simulating app restart must decrypt ALL 4 blobs!
      final freshCipher = AesGcmCipher(countingStore);
      expect(await freshCipher.decryptOrThrow(blobs[0]), 'payload-1');
      expect(await freshCipher.decryptOrThrow(blobs[1]), 'payload-2');
      expect(await freshCipher.decryptOrThrow(blobs[2]), 'payload-3');
      expect(await freshCipher.decryptOrThrow(blobs[3]), 'payload-4');
    });
  });

  group('P0 silent data loss & JSON path validation guards', () {
    test(
        'LocalProfileRepository refuses silent overwrite when encrypted data cannot be decrypted',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      final repo = LocalProfileRepository(secureStore: store, cipher: cipher);

      await repo.save(
        const UserProfile(
          firstName: 'Deniz',
          lastName: 'Yılmaz',
          identityNumber: '10000000146',
        ),
      );
      final originalCipher = await store.read('sikayet_user_profile_enc_v2');
      expect(originalCipher, isNotNull);

      // Simulate keystore transient read failure
      store.failReads = true;
      final failedLoad = await repo.load();
      expect(failedLoad.identityNumber, isEmpty);
      expect(repo.hasUnreadableData, isTrue);
      expect(repo.lastError, isNotNull);

      // Attempt to save while unreadable must throw and preserve original blob!
      store.failReads = false;
      await expectLater(
        repo.save(const UserProfile(firstName: 'Overwrite')),
        throwsA(isA<StorageDecryptionException>()),
      );
      expect(await store.read('sikayet_user_profile_enc_v2'), originalCipher);

      // Once keystore recovers, original profile loads cleanly!
      final recovered = await repo.load();
      expect(recovered.identityNumber, '10000000146');
      expect(repo.hasUnreadableData, isFalse);
    });

    test(
        'LocalHistoryRepository refuses silent overwrite on decrypt failure and sanitizes importJson',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      final repo = LocalHistoryRepository(secureStore: store, cipher: cipher);

      final rec = ComplaintRecord(
        id: 'inc_keep',
        createdAt: DateTime(2026, 12, 26, 10, 0),
        templateId: 'sidewalk_parking_vehicle',
        templateTitle: 'Hatalı Park',
        category: 'yaya_guvenligi',
        description: 'Korunması gereken kayıt',
        photoPaths: const ['/tmp/real_photo.jpg'],
      );
      await repo.add(rec);

      // Export must strip device-local photoPaths
      final exported = await repo.exportJson();
      expect(exported.contains('real_photo.jpg'), isFalse);

      // Import with malicious traversal ID must throw FormatException
      final badIdJson = jsonEncode([
        rec.copyWith().toJson()..['id'] = '../../evil_id',
      ]);
      await expectLater(
        repo.importJson(badIdJson),
        throwsA(isA<FormatException>()),
      );

      // Import with malicious photoPaths must strip photoPaths completely
      final injectedJson = jsonEncode([
        (rec.toJson()
          ..['id'] = 'inc_imported'
          ..['photoPaths'] = [
            '../../shared_prefs/secrets.xml',
            '/etc/passwd',
            '/tmp/local.jpg',
          ]),
      ]);
      final importedCount = await repo.importJson(injectedJson);
      expect(importedCount, 1);
      final all = await repo.loadAll();
      final imported = all.firstWhere((r) => r.id == 'inc_imported');
      expect(imported.photoPaths, isEmpty);

      // Simulate app restart with missing/unreadable keystore -> loadAll flags error, add/delete/update refuse overwrite
      final prefs = await SharedPreferences.getInstance();
      final originalBlob = prefs.getString('sikayet_complaint_history_enc_v2');
      cipher.clearCachedKey();
      store.failReads = true;

      final emptyOnErr = await repo.loadAll();
      expect(emptyOnErr, isEmpty);
      expect(repo.hasUnreadableData, isTrue);
      expect(repo.lastError, isNotNull);

      await expectLater(
        repo.add(rec),
        throwsA(isA<StorageDecryptionException>()),
      );
      expect(
        prefs.getString('sikayet_complaint_history_enc_v2'),
        originalBlob,
      );
    });

    test(
        'LocalDraftRepository preserves encrypted draft on keystore error & restores portalDescriptions + manual112Edited',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      final repo = LocalDraftRepository(
        secureStore: store,
        cipher: cipher,
      );
      final t0 = DateTime(2026, 12, 26, 20, 0);
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        selectedSubOptionId: 'vehicle_full_block',
        vehicleDescription: 'Beyaz Sedan',
        neighborhood: 'NİSBETİYE',
        street: 'Büyükdere Cd',
        photoPaths: const [
          '/tmp/valid.jpg',
          '../../shared_prefs/evil.xml',
        ],
        plateCandidates: const [
          PlateCandidate(
            plate: '34 ABC 123',
            sourcePhotoPath: '/tmp/valid.jpg',
            isVerified: true,
          ),
          PlateCandidate(
            plate: '06 BAD 999',
            sourcePhotoPath: '../../shared_prefs/evil.xml',
            isVerified: true,
          ),
        ],
        portalDescriptions: const {
          'besiktas_bel': 'Belediye özel metni',
          'ihbar_112': '112 özel düzenlenmiş metni en az elli karakter uzunluğunda olmalıdır.',
        },
      );

      await repo.save(
        draft,
        manualDescriptionEdited: false,
        manual112Edited: true,
        manualShortEdited: true,
        now: t0,
      );

      // Transient keystore failure on restart must NOT delete the encrypted draft!
      cipher.clearCachedKey();
      store.failReads = true;
      final failedRead = await repo.loadIfFresh(
        now: t0.add(const Duration(minutes: 2)),
      );
      expect(failedRead, isNull);
      expect(repo.hasUnreadableData, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sikayet_autosave_draft_enc_v1'), isNotNull);

      // Keystore recovers -> full draft restores cleanly with unsafe paths filtered
      store.failReads = false;
      final recovered = await repo.loadIfFresh(
        now: t0.add(const Duration(minutes: 3)),
      );
      expect(recovered, isNotNull);
      expect(recovered!.manual112Edited, isTrue);
      expect(recovered.manualShortEdited, isTrue);
      expect(recovered.manualDescriptionEdited, isFalse);
      expect(recovered.draft.selectedSubOptionId, 'vehicle_full_block');
      expect(recovered.draft.vehicleDescription, 'Beyaz Sedan');
      expect(
        recovered.draft.portalDescriptions['ihbar_112'],
        contains('112 özel düzenlenmiş'),
      );
      expect(recovered.draft.photoPaths, ['/tmp/valid.jpg']);
      expect(recovered.draft.detectedPlates, ['34 ABC 123']);
    });
  });

  group('LocalProfileRepository encrypted storage & migration', () {
    test('migrates legacy plaintext SharedPreferences and wipes plaintext key',
        () async {
      final legacyProfile = const UserProfile(
        firstName: 'Deniz',
        lastName: 'Yılmaz',
        identityNumber: '10000000146',
        phoneNumber: '5321234567',
      );
      SharedPreferences.setMockInitialValues({
        'sikayet_user_profile_v1': jsonEncode(legacyProfile.toJson()),
      });

      final store = InMemorySecureKvStore();
      final repo = LocalProfileRepository(
        secureStore: store,
        cipher: AesGcmCipher(store),
      );

      final loaded = await repo.load();
      expect(loaded.identityNumber, '10000000146');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('sikayet_user_profile_v1'), isFalse);

      final rawEncrypted = await store.read('sikayet_user_profile_enc_v2');
      expect(rawEncrypted, isNotNull);
      expect(rawEncrypted!.contains('10000000146'), isFalse);

      await repo.clear();
      final afterClear = await repo.load();
      expect(afterClear.identityNumber, isEmpty);
    });
  });

  group('LocalHistoryRepository encrypted storage & clearAll', () {
    test('stores incidents encrypted and deletes all data cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemorySecureKvStore();
      final repo = LocalHistoryRepository(
        secureStore: store,
        cipher: AesGcmCipher(store),
      );

      final rec = ComplaintRecord(
        id: 'inc_1',
        createdAt: DateTime(2026, 12, 26, 10, 0),
        templateId: 'sidewalk_parking_vehicle',
        templateTitle: 'Hatalı Park',
        category: 'yaya_guvenligi',
        neighborhood: 'ABBASAĞA',
        street: 'BÜYÜKDERE CADDESİ',
        plates: const ['34 ABC 123'],
        description: 'Gizli olay metni',
        submissions: [
          PortalSubmission(
            portalId: 'besiktas_bel',
            trackingNumber: '99887',
            submittedAt: DateTime(2026, 12, 26, 10, 1),
          ),
          PortalSubmission(
            portalId: 'ihbar_112',
            trackingNumber: '112-55',
            submittedAt: DateTime(2026, 12, 26, 10, 2),
          ),
        ],
      );

      await repo.add(rec);

      final prefs = await SharedPreferences.getInstance();
      final rawBlob = prefs.getString('sikayet_complaint_history_enc_v2');
      expect(rawBlob, isNotNull);
      expect(rawBlob!.contains('34 ABC 123'), isFalse);
      expect(rawBlob.contains('Gizli olay metni'), isFalse);

      final loaded = await repo.loadAll();
      expect(loaded, hasLength(1));
      expect(loaded.first.submissions, hasLength(2));

      await repo.clearAll();
      expect(await repo.loadAll(), isEmpty);
    });
  });

  group('LocalDraftRepository encrypted autosave & expiry', () {
    test('saves draft encrypted, recovers within 24h, expires after 24h',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemorySecureKvStore();
      final cipher = AesGcmCipher(store);
      final repo = LocalDraftRepository(
        secureStore: store,
        cipher: cipher,
      );
      final t0 = DateTime(2026, 12, 26, 20, 0);
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        neighborhood: 'NİSBETİYE',
        street: 'Büyükdere Cd',
        userNote: 'Kaldırım tamamen kapalı',
        detectedPlates: const ['34 ABC 123'],
      );

      await repo.save(draft, manualDescriptionEdited: true, now: t0);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('sikayet_autosave_draft_enc_v1');
      expect(raw, isNotNull);
      expect(raw!.contains('Büyükdere'), isFalse);
      expect(raw.contains('34 ABC 123'), isFalse);

      // Fresh within 10 minutes
      final recovered = await repo.loadIfFresh(
        now: t0.add(const Duration(minutes: 10)),
      );
      expect(recovered, isNotNull);
      expect(recovered!.draft.neighborhood, 'NİSBETİYE');
      expect(recovered.draft.street, 'Büyükdere Cd');
      expect(recovered.manualDescriptionEdited, isTrue);

      // Expired after 25 hours -> auto-cleared
      final expired = await repo.loadIfFresh(
        now: t0.add(const Duration(hours: 25)),
      );
      expect(expired, isNull);
    });
  });
}

class _DelayedCountingKvStore extends InMemorySecureKvStore {
  int keyWriteCount = 0;

  @override
  Future<String?> read(String key) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (key == AesGcmCipher.masterKeyStorageKey) keyWriteCount++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await super.write(key, value);
  }
}
