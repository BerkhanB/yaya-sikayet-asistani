import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_template.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/composer/composer_screen.dart';
import 'package:sikayet_uygulamasi/features/submission/profile_capture_helper.dart';
import 'package:sikayet_uygulamasi/portals/cimer_adapter.dart';
import 'package:sikayet_uygulamasi/portals/edevlet_ebelediye_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';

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

  testWidgets('ComposerScreen offers "Yine de Portalı Aç" when only profile fields are missing',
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
        home: Scaffold(
          body: ComposerScreen(
            controller: controller,
            incomingPhotoPaths: const [],
            onIncomingConsumed: () {},
            onReuseConsumed: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final submitBtn = find.text('Portalı Aç ve Otomatik Doldur');
    await tester.scrollUntilVisible(
      submitBtn,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(submitBtn);
    await tester.pumpAndSettle();
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    // First dialog is optional photo advice for parking template; continue without photo.
    if (find.text('Fotoğrafsız Devam Et').evaluate().isNotEmpty) {
      await tester.tap(find.text('Fotoğrafsız Devam Et'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Profil Bilgileri Eksik'), findsOneWidget);
    expect(find.text('Yine de Portalı Aç'), findsOneWidget);
    await tester.tap(find.text('Geri Dön'));
    await tester.pumpAndSettle();
  });
}
