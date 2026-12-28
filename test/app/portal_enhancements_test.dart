import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/core/validators/turkish_validators.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_template.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_complaint_screen.dart';
import 'package:sikayet_uygulamasi/features/submission/profile_capture_helper.dart';
import 'package:sikayet_uygulamasi/portals/cimer_adapter.dart';
import 'package:sikayet_uygulamasi/portals/edevlet_ebelediye_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';
import 'package:sikayet_uygulamasi/portals/portal_security_guard.dart';

class _MemProfileRepo implements ProfileRepository {
  UserProfile value;
  _MemProfileRepo(this.value);

  @override
  Future<void> clear() async => value = const UserProfile();

  @override
  Future<UserProfile> load() async => value;

  @override
  Future<void> save(UserProfile profile) async => value = profile;
}

class _MemHistoryRepo implements HistoryRepository {
  @override
  Future<void> add(ComplaintRecord record) async {}

  @override
  Future<void> clearAll() async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<String> exportJson() async => '[]';

  @override
  Future<int> importJson(String rawJson) async => 0;

  @override
  Future<List<ComplaintRecord>> loadAll() async => const [];

  @override
  Future<void> update(ComplaintRecord record) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EdevletEbelediyeAdapter uses official -4696 URL and shows only as fallback',
      () {
    const edevlet = EdevletEbelediyeAdapter();
    expect(
      edevlet.entryUrl,
      'https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696',
    );
    expect(edevlet.trackingUrl, edevlet.entryUrl);

    final registry = PortalRegistry();
    const tpl = ComplaintTemplate(
      id: 'sidewalk_repair',
      title: 'Kaldırım Onarımı',
      shortTitle: 'Kaldırım',
      category: 'yaya',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: [],
      bodyTemplate: 'Test {konum_satiri}',
      optionalPromptHint: '',
    );

    final besiktasIds = registry
        .availablePortalsFor(template: tpl, city: 'İSTANBUL', district: 'BEŞİKTAŞ')
        .map((p) => p.id)
        .toList();
    expect(besiktasIds, isNot(contains('edevlet_ebelediye')));

    final bagcilarIds = registry
        .availablePortalsFor(template: tpl, city: 'İSTANBUL', district: 'BAĞCILAR')
        .map((p) => p.id)
        .toList();
    expect(bagcilarIds, contains('edevlet_ebelediye'));

    final ankaraIds = registry
        .availablePortalsFor(template: tpl, city: 'ANKARA', district: 'ÇANKAYA')
        .map((p) => p.id)
        .toList();
    expect(ankaraIds, contains('edevlet_ebelediye'));
  });

  test('CimerPortalAdapter auto-runs on cimer.gov.tr and builds identity payload',
      () {
    const cimer = CimerPortalAdapter();
    expect(cimer.autoRunAutofillOnLoad, isTrue);

    const profile = UserProfile(
      firstName: 'Deniz',
      lastName: 'Yılmaz',
      identityNumber: '10000000146',
      birthDay: '5',
      birthMonth: 'Mart',
      birthYear: '1992',
      phoneNumber: '0532 123 45 67',
      autoCheckConsents: true,
    );
    const tpl = ComplaintTemplate(
      id: 't',
      title: 'Başlık',
      shortTitle: 'Başlık',
      category: 'yaya',
      defaultPortals: ['cimer'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: [],
      bodyTemplate: 'Test metni',
      optionalPromptHint: '',
    );
    final draft = ComplaintDraft(
      templateId: 't',
      renderedDescription: 'Test başvuru açıklaması en az 20 karakter.',
    );
    final payload = cimer.buildFillPayload(
      profile: profile,
      draft: draft,
      template: tpl,
    );
    expect(payload['tc'], '10000000146');
    expect(payload['firstName'], 'Deniz');
    expect(payload['lastName'], 'Yılmaz');
    expect(payload['birthDateIso'], '1992-03-05');
    expect(payload['phone'], '5321234567');
    expect(payload['autoCheckConsents'], isTrue);
  });

  test('ProfileCaptureHelper validates, masks, diffs missing fields, and applies safely',
      () {
    final valid = CapturedProfileFields.fromRawMap({
      'tc': '10000000146',
      'fullName': 'Deniz Can Yılmaz',
      'phone': '0532 123 45 67',
      'email': 'deniz@example.com',
      'birthDateIso': '1992-03-05',
    });
    expect(valid.identityNumber, '10000000146');
    expect(valid.firstName, 'Deniz Can');
    expect(valid.lastName, 'Yılmaz');
    expect(valid.phoneNumber, '5321234567');
    expect(valid.email, 'deniz@example.com');
    expect(valid.birthDay, '5');
    expect(valid.birthMonth, 'Mart');
    expect(valid.birthYear, '1992');
    expect(valid.summaryLines().join('\n'), contains('100******46'));

    final invalid = CapturedProfileFields.fromRawMap({
      'tc': '12345678900',
      'phone': 'abc',
      'email': 'not-an-email',
      'birthDateIso': '1850-01-01',
    });
    expect(invalid.isEmpty, isTrue);

    const existing = UserProfile(firstName: 'Mevcut');
    final diff = valid.diffMissingFrom(existing);
    expect(diff.firstName, isEmpty);
    expect(diff.lastName, 'Yılmaz');
    expect(diff.identityNumber, '10000000146');

    final applied = diff.applyTo(existing);
    expect(applied.firstName, 'Mevcut');
    expect(applied.lastName, 'Yılmaz');
    expect(applied.identityNumber, '10000000146');
    expect(applied.normalizedPhone, '5321234567');
    expect(applied.email, 'deniz@example.com');
    expect(applied.birthMonth, 'Mart');
  });

  testWidgets('complaint screen offers "Yine de Portalı Aç" when only profile fields are missing',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      profileRepo: _MemProfileRepo(
        const UserProfile(defaultNeighborhood: 'ABBASAĞA'),
      ),
      historyRepo: _MemHistoryRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(
      MaterialApp(
        home: QuickComplaintScreen(
          controller: controller,
          resume: SavedDraftEntry(
            draft: ComplaintDraft(
              templateId: 'sidewalk_parking_vehicle',
              selectedPortals: const ['ihbar_112'],
              // The detail has to be chosen before anything can be sent.
              selectedSubOptionId: 'on_sidewalk',
              neighborhood: 'ABBASAĞA',
            ),
            savedAt: DateTime.now(),
            manualDescriptionEdited: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final submitBtn = find.text('112 İhbar formunu aç ve doldur');
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    // First dialog is optional photo advice for parking template; continue without photo.
    if (find.text('Fotoğrafsız devam et').evaluate().isNotEmpty) {
      await tester.tap(find.text('Fotoğrafsız devam et'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Profil bilgileri eksik'), findsOneWidget);
    expect(find.text('Yine de portalı aç'), findsOneWidget);
    await tester.tap(find.text('Geri dön'));
    await tester.pumpAndSettle();
  });

  testWidgets('a text the site would refuse is shown before the button is pressed',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      profileRepo: _MemProfileRepo(
        const UserProfile(defaultNeighborhood: 'ABBASAĞA'),
      ),
      historyRepo: _MemHistoryRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(
      MaterialApp(
        home: QuickComplaintScreen(
          controller: controller,
          resume: SavedDraftEntry(
            draft: ComplaintDraft(
              templateId: 'sidewalk_parking_vehicle',
              selectedPortals: const ['ihbar_112'],
              // The detail has to be chosen before anything can be sent.
              selectedSubOptionId: 'on_sidewalk',
              neighborhood: 'ABBASAĞA',
              portalDescriptions: const {'ihbar_112': 'Çok kısa'},
            ),
            savedAt: DateTime.now(),
            manualDescriptionEdited: false,
            manual112Edited: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        '112 İhbar açıklaması en az 50 karakter olmalıdır (şu an: 8).',
      ),
      findsOneWidget,
    );
    expect(find.text('Eksik: Başvuru metni'), findsOneWidget);
    expect(find.text('112 İhbar formunu aç ve doldur'), findsNothing);
  });

  test('PortalSecurityGuard accepts only verified e-Belediye service origin and rejects spoofs',
      () {
    const edevlet = EdevletEbelediyeAdapter();
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('https://isteksikayet.belediye.gov.tr/EDevletTalep'),
        edevlet,
      ),
      isTrue,
    );
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('https://vatandas.ebelediye.gov.tr/talep'),
        edevlet,
      ),
      isFalse,
    );
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('https://uygulama.icisleri.gov.tr/'),
        edevlet,
      ),
      isFalse,
    );
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('https://evilbelediye.gov.tr/'),
        edevlet,
      ),
      isFalse,
    );
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('http://www.belediye.gov.tr/'),
        edevlet,
      ),
      isFalse,
    );
    // turkiye.gov.tr is strictly zero-JS authHostnames (navigation-only).
    expect(
      PortalSecurityGuard.isAllowedOrigin(
        Uri.parse('https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696'),
        edevlet,
      ),
      isFalse,
    );
    expect(
      PortalSecurityGuard.isAllowedAuthOrigin(
        Uri.parse('https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696'),
        edevlet,
      ),
      isTrue,
    );
    expect(edevlet.autoRunAutofillOnLoad, isTrue);
    final payload = edevlet.buildFillPayload(
      profile: const UserProfile(),
      draft: ComplaintDraft(
        templateId: 't',
        city: 'İSTANBUL',
        district: 'ADALAR',
        neighborhood: 'HEYBELİADA',
        renderedDescription: 'Kaldırım işgali hakkında başvuru.',
      ),
      template: const ComplaintTemplate(
        id: 't',
        title: 'Kaldırım İşgali',
        shortTitle: 'İşgal',
        category: 'yaya',
        defaultPortals: ['edevlet_ebelediye'],
        besiktasContentType: 'ŞİKAYET',
        requiresPlate: false,
        keywords: [],
        bodyTemplate: 'Test',
        optionalPromptHint: '',
      ),
    );
    expect(payload['municipality'], 'ADALAR BELEDİYE BAŞKANLIĞI');
    expect(
      payload['municipalityCandidates'],
      containsAll(['ADALAR BELEDİYE BAŞKANLIĞI', 'ADALAR BELEDİYESİ']),
    );
    expect(payload['contentType'], 'ŞİKAYET');
    expect(payload['neighborhood'], 'HEYBELİADA');
  });

  test('Turkish ID serial validator, UserProfile serialization, and masked capture',
      () {
    expect(TurkishValidators.isValidTurkishIdSerial('a12b34567'), isTrue);
    expect(TurkishValidators.normalizeTurkishIdSerial('a12-b34567'), 'A12B34567');
    expect(TurkishValidators.isValidTurkishIdSerial('123456789'), isFalse);
    expect(TurkishValidators.isValidTurkishIdSerial('ABCDEFGHI'), isFalse);
    expect(TurkishValidators.isValidTurkishIdSerial('A12B34'), isFalse);

    const p = UserProfile(
      idSerialNumber: 'A12B34567',
      requireBiometricForSensitive: true,
    );
    expect(p.hasValidIdSerial, isTrue);
    final roundTrip = UserProfile.fromJson(p.toJson());
    expect(roundTrip.idSerialNumber, 'A12B34567');
    expect(roundTrip.requireBiometricForSensitive, isTrue);

    final captured = CapturedProfileFields.fromRawMap({
      'idSerialNumber': 'a12b34567',
    });
    expect(captured.idSerialNumber, 'A12B34567');
    expect(captured.summaryLines().single, contains('A12****67'));

    final badSerial = CapturedProfileFields.fromRawMap({
      'idSerialNumber': 'INVALID',
    });
    expect(badSerial.isEmpty, isTrue);
  });

  test('CimerPortalAdapter includes targetInstitution and fallbackInstitution',
      () {
    const cimer = CimerPortalAdapter();
    const tpl = ComplaintTemplate(
      id: 't',
      title: 'Başlık',
      shortTitle: 'Başlık',
      category: 'yaya',
      defaultPortals: ['cimer'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: [],
      bodyTemplate: 'Test metni',
      optionalPromptHint: '',
    );
    final payload = cimer.buildFillPayload(
      profile: const UserProfile(),
      draft: ComplaintDraft(
        templateId: 't',
        city: 'İSTANBUL',
        district: 'BEŞİKTAŞ',
        renderedDescription: 'Test başvuru açıklaması en az 20 karakter.',
      ),
      template: tpl,
    );
    expect(payload['targetInstitution'], 'BEŞİKTAŞ BELEDİYE BAŞKANLIĞI');
    expect(payload['fallbackInstitution'], 'İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI');
    expect(
      payload['targetInstitutions'],
      containsAll(['BEŞİKTAŞ BELEDİYESİ', 'İSTANBUL VALİLİĞİ', 'İÇİŞLERİ BAKANLIĞI']),
    );
    expect(CapturedProfileFields.maskIdSerial('a12b34567'), 'A12****67');
  });
}
