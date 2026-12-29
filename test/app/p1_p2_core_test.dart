import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/core/geo/geo_utils.dart';
import 'package:sikayet_uygulamasi/core/validators/turkish_validators.dart';
import 'package:sikayet_uygulamasi/data/history/history_matcher.dart';
import 'package:sikayet_uygulamasi/data/storage/incident_photo_store_factory.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/home/home_shell.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Changed: nothing ever asked the user for ACCESS_MEDIA_LOCATION, so it had
  // no effect, and the stores forbid permissions that no feature uses.
  test('S-09: the manifest declares only permissions the app uses', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final declared = RegExp(
      r'<uses-permission android:name="android\.permission\.(\w+)" />',
    ).allMatches(manifest).map((m) => m.group(1)).toSet();
    expect(declared, {
      'INTERNET',
      'ACCESS_FINE_LOCATION',
      'ACCESS_COARSE_LOCATION',
      'USE_BIOMETRIC',
      'CAMERA',
    });
  });

  test('S-26: Info.plist declares camera, photo library, and location usage strings',
      () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('NSCameraUsageDescription'));
    expect(plist, contains('NSPhotoLibraryUsageDescription'));
    expect(plist, contains('NSLocationWhenInUseUsageDescription'));
  });

  test('S-11: TurkishValidators enforces official Karayolları Trafik Yönetmeliği plate rules',
      () {
    // Valid formats
    expect(TurkishValidators.formatTurkishPlate('34 A 1234'), '34 A 1234');
    expect(TurkishValidators.formatTurkishPlate('34 A 12345'), '34 A 12345');
    expect(TurkishValidators.formatTurkishPlate('34 AB 123'), '34 AB 123');
    expect(TurkishValidators.formatTurkishPlate('06 AB 1234'), '06 AB 1234');
    expect(TurkishValidators.formatTurkishPlate('35 ABC 12'), '35 ABC 12');
    expect(TurkishValidators.formatTurkishPlate('35 ABC 123'), '35 ABC 123');

    // Invalid formats
    expect(TurkishValidators.formatTurkishPlate('asdf'), isNull);
    expect(TurkishValidators.formatTurkishPlate('34 ABC 1234'), isNull);
    expect(TurkishValidators.formatTurkishPlate('34 A 123'), isNull);
    expect(TurkishValidators.formatTurkishPlate('34 ABC 123 EXTRA'), isNull);

    // Foreign / special plausibility helper
    expect(TurkishValidators.isPlausibleForeignOrSpecialPlate('asdf'), isFalse);
    expect(TurkishValidators.isPlausibleForeignOrSpecialPlate('B AB 1234'), isTrue);
  });

  test('S-13: CitationFormatter uses distinct wording for plate-only match', () {
    final rec = ComplaintRecord(
      id: 'inc_1',
      createdAt: DateTime(2026, 11, 10),
      submissions: [
        PortalSubmission(
          portalId: 'ihbar_112',
          trackingNumber: '112-55',
          status: ComplaintStatus.submitted,
          submittedAt: DateTime(2026, 11, 10),
        ),
      ],
      templateId: 'sidewalk_parking_vehicle',
      templateTitle: 'Hatalı Park',
      category: 'yaya_guvenligi',
      plates: const ['34 ABC 123'],
      description: 'Önceki ihbar',
    );
    final plateCitation = CitationFormatter.formatPriorCitations(
      [rec],
      plateOnlyMatch: true,
      matchedPlate: '34 ABC 123',
    );
    expect(plateCitation, contains('34 ABC 123 plakalı araç'));
    expect(plateCitation, isNot(contains('Bu konu/konum hakkında')));

    final locCitation = CitationFormatter.formatPriorCitations([rec]);
    expect(locCitation, contains('Bu konu/konum hakkında'));
  });

  test('S-16: UserProfile.isReadyFor112 requires valid email and missingFieldsFor reports gaps',
      () {
    final registry = PortalRegistry();
    final p112 = registry.byId('ihbar_112')!;
    final pBes = registry.byId('besiktas_bel')!;

    const noEmail = UserProfile(
      firstName: 'Deniz',
      lastName: 'Yılmaz',
      identityNumber: '10000000146',
      phoneNumber: '5321234567',
      birthDay: '15',
      birthMonth: 'Mart',
      birthYear: '1992',
      email: '',
    );
    expect(noEmail.isReadyFor112, isFalse);
    expect(noEmail.isReadyForBesiktas, isTrue);

    final withEmail = noEmail.copyWith(email: 'deniz@example.com');
    expect(withEmail.isReadyFor112, isTrue);

    final draftNoMah = ComplaintDraft(templateId: 'sidewalk_parking_vehicle');
    final missing = noEmail.missingFieldsFor(
      portals: [p112, pBes],
      draft: draftNoMah,
      isWeb: false,
    );
    expect(missing, contains('Olay Mahallesi'));
    expect(missing, contains('Geçerli E-Posta (112)'));
  });

  testWidgets('S-22: HomeShell shows retry screen when AppController.initialize fails',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final failingStore = InMemorySecureKvStore()..failReads = true;
    final controller = AppController(
      secureStore: failingStore,
      profileRepo: _ThrowOnLoadProfileRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    expect(controller.isInitialized, isFalse);
    expect(controller.initError, isNotNull);

    await tester.pumpWidget(
      MaterialApp(home: HomeShell(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Yeniden dene'), findsOneWidget);
    expect(find.textContaining('Uygulama başlatılamadı'), findsOneWidget);
  });

  test('S-23: recordIncidentSubmission exposes lastPhotoPersistWarning when photo copy fails',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      photoStore: _FailingPhotoStore(),
    );
    await controller.initialize();
    final tpl = controller.templateById('sidewalk_parking_vehicle')!;
    final draft = ComplaintDraft(
      templateId: tpl.id,
      photoPaths: const ['/tmp/missing.jpg'],
      renderedDescription: 'Test açıklama',
    );
    await controller.recordIncidentSubmission(
      incidentId: 'inc_photo_warn',
      draft: draft,
      template: tpl,
      portalId: 'ihbar_112',
      trackingNumber: '123',
    );
    expect(controller.lastPhotoPersistWarning, isNotNull);
    expect(controller.lastPhotoPersistWarning, contains('kopyalanamadı'));
  });

  test('S-27: formatNeighborhoodDisplay never duplicates Mahallesi suffix', () {
    expect(
      GeoUtils.formatNeighborhoodDisplay('CAFERAĞA MAHALLESİ'),
      'CAFERAĞA MAHALLESİ',
    );
    expect(
      GeoUtils.formatNeighborhoodDisplay('CAFERAĞA'),
      'CAFERAĞA Mahallesi',
    );
    expect(GeoUtils.formatNeighborhoodDisplay('MODA MAH.'), 'MODA MAH.');
  });

  test('S-32: templates avoid unobserved certainty phrasing', () {
    final raw = File('assets/templates/pedestrian_templates.json').readAsStringSync();
    final list = jsonDecode(raw) as List<dynamic>;
    for (final t in list) {
      final body = (t['bodyTemplate'] ?? '').toString();
      expect(body, isNot(contains('inmeye zorlamıştır')));
      expect(body, isNot(contains('inmek zorunda kalmaktadır')));
    }
  });
}

class _ThrowOnLoadProfileRepo implements ProfileRepository {
  @override
  Future<UserProfile> load() async {
    throw StateError('Simulated startup failure');
  }

  @override
  Future<void> save(UserProfile profile) async {}

  @override
  Future<void> clear() async {}
}

class _FailingPhotoStore extends PlatformIncidentPhotoStore {
  @override
  Future<PhotoPersistResult> persistPhotosWithReport({
    required String incidentId,
    required List<String> sourcePaths,
  }) async {
    return const PhotoPersistResult(
      savedPaths: [],
      failedCount: 1,
      error: 'Disk dolu',
    );
  }
}
