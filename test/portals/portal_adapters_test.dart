import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/data/history/history_matcher.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_template.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/portals/besiktas_adapter.dart';
import 'package:sikayet_uygulamasi/portals/bridge360_adapter.dart';
import 'package:sikayet_uygulamasi/portals/cimer_adapter.dart';
import 'package:sikayet_uygulamasi/portals/edevlet_ebelediye_adapter.dart';
import 'package:sikayet_uygulamasi/portals/esenler_adapter.dart';
import 'package:sikayet_uygulamasi/portals/ihbar112_adapter.dart';
import 'package:sikayet_uygulamasi/portals/istanbul_portals.dart';
import 'package:sikayet_uygulamasi/portals/portal_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';
import 'package:sikayet_uygulamasi/portals/ulakbel_adapter.dart';
import 'package:sikayet_uygulamasi/portals/universal_ebelediye_adapter.dart';
import 'package:sikayet_uygulamasi/portals/whatsapp_adapter.dart';

void main() {
  const sampleProfile = UserProfile(
    firstName: 'Deniz',
    lastName: 'Yılmaz',
    identityNumber: '10000000146',
    birthDay: '15',
    birthMonth: 'Mart',
    birthYear: '1992',
    phoneNumber: '0532 123 45 67',
    email: 'deniz@example.com',
    defaultNeighborhood: 'ABBASAĞA',
  );

  const sampleTemplate = ComplaintTemplate(
    id: 'sidewalk_parking_vehicle',
    title: 'Kaldırım İşgali (Hatalı Park / Araç)',
    shortTitle: 'Hatalı Park',
    category: 'yaya_guvenligi',
    defaultPortals: ['ihbar_112', 'besiktas_bel'],
    besiktasContentType: 'ŞİKAYET',
    requiresPlate: true,
    keywords: ['kaldırım', 'park', 'araç', 'plaka'],
    bodyTemplate: 'Test',
    optionalPromptHint: '',
  );

  final sampleDraft = ComplaintDraft(
    templateId: sampleTemplate.id,
    neighborhood: 'CİHANNÜMA',
    street: 'BARBAROS BULVARI',
    doorNo: '12',
    extraAddress: 'Kafe önü, kaldırım.',
    renderedDescription: 'Test şikayet açıklaması',
  );

  test('BesiktasPortalAdapter formats fullName and normalized 10-digit phone',
      () {
    const adapter = BesiktasPortalAdapter();
    final payload = adapter.buildFillPayload(
      profile: sampleProfile,
      draft: sampleDraft,
      template: sampleTemplate,
    );
    expect(payload['contentType'], 'ŞİKAYET');
    expect(payload['fullName'], 'Deniz Yılmaz');
    expect(payload['phone'], '5321234567');
    expect(payload['neighborhood'], 'CİHANNÜMA');
    expect(payload['street'], 'BARBAROS BULVARI');
    expect(payload['description'], 'Test şikayet açıklaması');
  });

  test('Ihbar112PortalAdapter splits name/surname and strips punctuation', () {
    const adapter = Ihbar112PortalAdapter();
    final payload = adapter.buildFillPayload(
      profile: sampleProfile,
      draft: sampleDraft,
      template: sampleTemplate,
    );
    expect(payload['firstName'], 'Deniz');
    expect(payload['lastName'], 'Yılmaz');
    expect(payload['phone'], '5321234567');
    expect(payload['securityUnit'], 'EMNİYET');
    expect((payload['address'] as String).contains(','), isFalse);
    expect((payload['address'] as String).contains('.'), isFalse);
  });

  test('Adapters use per-portal description overrides when present', () {
    final dualDraft = sampleDraft.copyWith(
      portalDescriptions: const {
        'ihbar_112': 'Kısa 112 acil ihbar metni.',
        'besiktas_bel': 'Detaylı belediye dilekçe metni.',
      },
    );
    const adapter112 = Ihbar112PortalAdapter();
    const adapterBel = BesiktasPortalAdapter();

    final p112 = adapter112.buildFillPayload(
      profile: sampleProfile,
      draft: dualDraft,
      template: sampleTemplate,
    );
    final pBel = adapterBel.buildFillPayload(
      profile: sampleProfile,
      draft: dualDraft,
      template: sampleTemplate,
    );

    expect(p112['description'], 'Kısa 112 acil ihbar metni.');
    expect(pBel['description'], 'Detaylı belediye dilekçe metni.');
  });

  test('Ihbar112PortalAdapter respects shareFullAddressWith112 privacy toggle',
      () {
    const adapter112 = Ihbar112PortalAdapter();
    final privateProfile = sampleProfile.copyWith(
      defaultDistrict: 'BEŞİKTAŞ',
      defaultAddress: 'Nisbetiye Mah. Gizli Ev Sk. No:5',
      shareFullAddressWith112: false,
    );
    final openProfile = privateProfile.copyWith(shareFullAddressWith112: true);

    final pPrivate = adapter112.buildFillPayload(
      profile: privateProfile,
      draft: sampleDraft,
      template: sampleTemplate,
    );
    final pOpen = adapter112.buildFillPayload(
      profile: openProfile,
      draft: sampleDraft,
      template: sampleTemplate,
    );

    expect(pPrivate['personalAddress'], 'İSTANBUL BEŞİKTAŞ');
    expect((pPrivate['personalAddress'] as String).length, greaterThanOrEqualTo(10));
    expect(pPrivate['personalAddress'], isNot(contains('Nisbetiye')));
    expect(pPrivate['personalAddress'], isNot(contains('Gizli')));
    expect(pOpen['personalAddress'], 'Nisbetiye Mah Gizli Ev Sk No:5');
  });

  test('Ihbar112PortalAdapter pads very short city+district to at least 10 chars', () {
    const adapter112 = Ihbar112PortalAdapter();
    final shortProfile = sampleProfile.copyWith(
      defaultCity: 'VAN',
      defaultDistrict: 'TUŞBA',
      defaultAddress: '',
      shareFullAddressWith112: false,
    );
    final payload = adapter112.buildFillPayload(
      profile: shortProfile,
      draft: sampleDraft,
      template: sampleTemplate,
    );
    final addr = payload['personalAddress'] as String;
    expect(addr.length, greaterThanOrEqualTo(10));
    expect(addr, contains('VAN'));
    expect(addr, contains('TUŞBA'));
  });

  test('PortalCoverage.matchesLocation handles Turkish case and diacritics', () {
    const besiktasCov = PortalCoverage(city: 'İSTANBUL', district: 'BEŞİKTAŞ');
    const sisliCov = PortalCoverage(city: 'İSTANBUL', district: 'ŞİŞLİ');
    const kadikoyCov = PortalCoverage(city: 'İSTANBUL', district: 'KADIKÖY');
    const ibbCov = PortalCoverage(city: 'İSTANBUL');

    expect(besiktasCov.matchesLocation(city: 'İstanbul', district: 'Beşiktaş'), isTrue);
    expect(besiktasCov.matchesLocation(city: 'istanbul', district: 'besiktas'), isTrue);
    expect(sisliCov.matchesLocation(city: 'İSTANBUL', district: 'Şişli'), isTrue);
    expect(kadikoyCov.matchesLocation(city: 'ISTANBUL', district: 'Kadiköy'), isTrue);
    expect(kadikoyCov.matchesLocation(city: 'İSTANBUL', district: 'BEŞİKTAŞ'), isFalse);
    expect(ibbCov.matchesLocation(city: 'İstanbul', district: 'Adalar'), isTrue);
    expect(ibbCov.matchesLocation(city: 'ANKARA', district: 'ÇANKAYA'), isFalse);
  });

  test('PortalRegistry registers 21 Bridge360 districts, WhatsApp lines, and 112 with unique IDs', () {
    final registry = PortalRegistry();
    expect(kIstanbulDistricts, hasLength(39));
    expect(kIstanbulBridge360Adapters, hasLength(21));
    expect(kIstanbulUlakbelAdapters, hasLength(8));
    expect(kIstanbulUniversalAdapters, hasLength(3));
    expect(kIstanbulCustomWebAdapters, hasLength(1));
    expect(kNationalPortalAdapters, hasLength(2));

    final ids = registry.all.map((a) => a.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final a in registry.all) {
      final uri = Uri.parse(a.entryUrl);
      expect(uri.scheme, 'https', reason: 'Portal ${a.id} must use HTTPS');
      expect(a.allowedHostnames, isNotEmpty);
    }
    expect(registry.byId('besiktas_bel'), isNotNull);
    expect(registry.byId('kadikoy_bel'), isNotNull);
    expect(registry.byId('sisli_bel'), isNotNull);
    expect(registry.byId('ibb_whatsapp'), isNotNull);
    expect(registry.byId('ihbar_112'), isNotNull);
  });

  test('PortalRegistry resolves available and default portals by role and location', () {
    final registry = PortalRegistry();
    const municipalOnlyTemplate = ComplaintTemplate(
      id: 'broken_sidewalk',
      title: 'Bozuk Kaldırım',
      shortTitle: 'Kaldırım',
      category: 'altyapi',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: ['kaldırım'],
      bodyTemplate: 'Test',
      optionalPromptHint: '',
    );
    const parkingOnly112Template = ComplaintTemplate(
      id: 'sidewalk_parking',
      title: 'Hatalı Park',
      shortTitle: 'Park',
      category: 'yaya_guvenligi',
      defaultPortals: ['ihbar_112'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: true,
      keywords: ['park'],
      bodyTemplate: 'Test',
      portalBodyTemplates: {'ihbar_112': 'Kısa ihbar'},
      optionalPromptHint: '',
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'KADIKÖY',
      ),
      ['kadikoy_bel'],
    );
    // e-Devlet e-Belediye is shown only when no direct web district portal exists.
    expect(
      registry
          .availablePortalsFor(
            template: municipalOnlyTemplate,
            city: 'İSTANBUL',
            district: 'KADIKÖY',
          )
          .map((p) => p.id)
          .toList(),
      ['kadikoy_bel', 'ibb_whatsapp', 'cimer'],
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: parkingOnly112Template,
        city: 'İSTANBUL',
        district: 'BEŞİKTAŞ',
      ),
      ['ihbar_112'],
    );
    expect(
      registry
          .availablePortalsFor(
            template: parkingOnly112Template,
            city: 'İSTANBUL',
            district: 'BEŞİKTAŞ',
          )
          .map((p) => p.id)
          .toList(),
      ['ihbar_112', 'besiktas_bel', 'ibb_whatsapp', 'cimer'],
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'BAĞCILAR',
      ),
      ['bagcilar_whatsapp'],
    );
    expect(
      registry
          .availablePortalsFor(
            template: municipalOnlyTemplate,
            city: 'İSTANBUL',
            district: 'BAĞCILAR',
          )
          .map((p) => p.id)
          .toList(),
      ['bagcilar_whatsapp', 'ibb_whatsapp', 'cimer', 'edevlet_ebelediye'],
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'ADALAR',
      ),
      ['ibb_whatsapp'],
    );
  });

  test('on an ana arter the metropolitan municipality comes first', () {
    ComplaintTemplate topic(List<String> portals) => ComplaintTemplate(
          id: 'x',
          title: 'x',
          shortTitle: 'x',
          category: 'x',
          defaultPortals: portals,
          besiktasContentType: 'ŞİKAYET',
          requiresPlate: false,
          keywords: const [],
          bodyTemplate: 'x',
          optionalPromptHint: '',
        );
    final registry = PortalRegistry();
    List<String> defaults(List<String> portals, {required bool onMainRoad}) =>
        registry.resolveDefaultPortalIds(
          template: topic(portals),
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          onMainRoad: onMainRoad,
        );
    expect(defaults(['besiktas_bel'], onMainRoad: true), ['ibb_whatsapp']);
    expect(defaults(['besiktas_bel'], onMainRoad: false), ['besiktas_bel']);
    // Parking stays with 112 wherever it is.
    expect(defaults(['ihbar_112'], onMainRoad: true), ['ihbar_112']);
  });

  test('a building site on an ana arter: first the district, then İBB', () {
    const site = ComplaintTemplate(
      id: 'site',
      title: 'x',
      shortTitle: 'x',
      category: 'x',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: [],
      bodyTemplate: 'x',
      optionalPromptHint: '',
      subOptions: [
        TemplateSubOption(
          id: 'building',
          label: 'x',
          text: 'x',
          isDistrictMatter: true,
        ),
        TemplateSubOption(id: 'digging', label: 'x', text: 'x'),
      ],
    );
    List<String> defaults(
      String subOptionId, {
      required bool onMainRoad,
      String district = 'BEŞİKTAŞ',
    }) =>
        PortalRegistry().resolveDefaultPortalIds(
          template: site,
          city: 'İSTANBUL',
          district: district,
          onMainRoad: onMainRoad,
          subOptionId: subOptionId,
        );
    expect(
      defaults('building', onMainRoad: true),
      ['besiktas_bel', 'ibb_whatsapp'],
    );
    expect(defaults('building', onMainRoad: false), ['besiktas_bel']);
    expect(defaults('digging', onMainRoad: true), ['ibb_whatsapp']);
    // Adalar has no form of its own: İBB is not listed twice.
    expect(
      defaults('building', onMainRoad: true, district: 'ADALAR'),
      ['ibb_whatsapp'],
    );
  });

  test('traffic lights go to the metropolitan municipality first', () {
    const signalTemplate = ComplaintTemplate(
      id: 'signal',
      title: 'Yaya Işığı',
      shortTitle: 'Yaya Işığı',
      category: 'trafik',
      defaultPortals: [kMetropolitanPortal],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: ['ışık'],
      bodyTemplate: 'Test',
      optionalPromptHint: '',
    );
    final registry = PortalRegistry();
    List<String> defaults(PortalRegistry r, String city, String district) =>
        r.resolveDefaultPortalIds(
          template: signalTemplate,
          city: city,
          district: district,
        );

    for (final district in ['BEŞİKTAŞ', 'KADIKÖY', 'BAĞCILAR']) {
      expect(defaults(registry, 'İSTANBUL', district), ['ibb_whatsapp']);
    }
    // The district can still be chosen by the user.
    expect(
      registry
          .availablePortalsFor(
            template: signalTemplate,
            city: 'İSTANBUL',
            district: 'BEŞİKTAŞ',
          )
          .map((p) => p.id),
      ['besiktas_bel', 'ibb_whatsapp', 'cimer'],
    );
    // Without a metropolitan channel the district, then a national one, is next.
    final withoutMetropolitan = PortalRegistry(
      adapters: [
        for (final a in registry.all)
          if (a.role != PortalRole.metropolitanMunicipality) a,
      ],
    );
    expect(
      defaults(withoutMetropolitan, 'İSTANBUL', 'BEŞİKTAŞ'),
      ['besiktas_bel'],
    );
    expect(
      withoutMetropolitan
          .byId(defaults(registry, 'ANKARA', 'ÇANKAYA').single)!
          .role,
      PortalRole.nationalPortal,
    );
  });

  test('Bridge360PortalAdapter sets v2 and SMS OTP flags for Sisli/Beykoz/Kadikoy', () {
    final registry = PortalRegistry();
    final sisli = registry.byId('sisli_bel') as Bridge360PortalAdapter;
    final kadikoy = registry.byId('kadikoy_bel') as Bridge360PortalAdapter;
    final beykoz = registry.byId('beykoz_bel') as Bridge360PortalAdapter;

    expect(sisli.config.isV2, isTrue);
    expect(sisli.config.requiresSmsOtp, isTrue);
    expect(sisli.verificationMode, PortalVerificationMode.recaptchaAndSmsOtp);
    expect(kadikoy.config.requiresSmsOtp, isTrue);
    expect(beykoz.entryUrl, contains('tscf=3'));

    final payload = sisli.buildFillPayload(
      profile: sampleProfile,
      draft: sampleDraft.copyWith(district: 'ŞİŞLİ'),
      template: sampleTemplate,
    );
    expect(payload['portalName'], 'Şişli Belediyesi');
    expect(payload['isV2'], isTrue);
    expect(payload['requiresSmsOtp'], isTrue);
    expect(payload['phone'], '5321234567');
  });

  test('WhatsAppPortalAdapter builds valid wa.me launch URIs', () {
    final registry = PortalRegistry();
    final ibb = registry.byId('ibb_whatsapp') as WhatsAppPortalAdapter;

    // S-31: unified WhatsApp URI creation through prepareLaunch
    final withText = ibb
        .prepareLaunch(
          profile: sampleProfile,
          draft: sampleDraft,
          template: sampleTemplate,
          includePrefilledText: true,
        )
        .uri;
    expect(withText.scheme, 'https');
    expect(withText.host, 'wa.me');
    expect(withText.path, '/905521530034');
    expect(withText.queryParameters['text'], 'Test şikayet açıklaması');

    final empty = ibb
        .prepareLaunch(
          profile: sampleProfile,
          draft: sampleDraft,
          template: sampleTemplate,
          includePrefilledText: false,
        )
        .uri;
    expect(empty.toString(), 'https://wa.me/905521530034');

    // Long description (>1500 chars) must NOT be silently truncated in wa.me ?text=
    final longText = 'Uzun dilekçe cümlesi. ' * 100; // 2200 chars
    final longDraft = sampleDraft.copyWith(renderedDescription: longText);
    final plan = ibb.prepareLaunch(
      profile: sampleProfile,
      draft: longDraft,
      template: sampleTemplate,
      includePrefilledText: true,
    );
    expect(plan.omittedPrefillDueToLength, isTrue);
    expect(plan.fullMessage, longText.trim());
    expect(plan.uri.toString(), 'https://wa.me/905521530034');
    expect(plan.uri.queryParameters.containsKey('text'), isFalse);
  });

  test('CitationFormatter resolves display names across all registered portals', () {
    expect(CitationFormatter.portalDisplayName('kadikoy_bel'), 'Kadıköy Belediyesi');
    expect(
      CitationFormatter.portalDisplayName('ibb_whatsapp'),
      'İBB Çözüm Merkezi (WhatsApp 153)',
    );
    expect(
      CitationFormatter.portalDisplayName('besiktas_bel'),
      'Beşiktaş Belediyesi',
    );
    expect(
      CitationFormatter.portalDisplayName('kagithane_bel'),
      'Kağıthane Belediyesi',
    );
    expect(
      CitationFormatter.portalDisplayName('esenyurt_bel'),
      'Esenyurt Belediyesi',
    );
  });

  test('PortalRegistry resolves Universal and ulakBELL defaults and prioritizes WebView over WhatsApp', () {
    final registry = PortalRegistry();
    const municipalOnlyTemplate = ComplaintTemplate(
      id: 'broken_sidewalk',
      title: 'Bozuk Kaldırım',
      shortTitle: 'Kaldırım',
      category: 'altyapi',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: ['kaldırım'],
      bodyTemplate: 'Test',
      optionalPromptHint: '',
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'KAĞITHANE',
      ),
      ['kagithane_bel'],
    );
    // e-Devlet e-Belediye is shown only when no direct web district portal exists.
    expect(
      registry
          .availablePortalsFor(
            template: municipalOnlyTemplate,
            city: 'İSTANBUL',
            district: 'KAĞITHANE',
          )
          .map((p) => p.id)
          .toList(),
      ['kagithane_bel', 'ibb_whatsapp', 'cimer'],
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'ESENYURT',
      ),
      ['esenyurt_bel'],
    );
    expect(
      registry
          .availablePortalsFor(
            template: municipalOnlyTemplate,
            city: 'İSTANBUL',
            district: 'ESENYURT',
          )
          .map((p) => p.id)
          .toList(),
      [
        'esenyurt_bel',
        'esenyurt_whatsapp',
        'ibb_whatsapp',
        'cimer',
      ],
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'ZEYTİNBURNU',
      ),
      ['zeytinburnu_bel'],
    );
    expect(registry.byId('zeytinburnu_bel')?.entryUrl, contains(':8880'));
  });

  test('UniversalEbelediyeAdapter formats DD.MM.YYYY birthDate, splits name, and expands street', () {
    final registry = PortalRegistry();
    final kagithane = registry.byId('kagithane_bel') as UniversalEbelediyeAdapter;
    final sancaktepe =
        registry.byId('sancaktepe_bel') as UniversalEbelediyeAdapter;

    expect(sancaktepe.verificationMode, PortalVerificationMode.recaptchaAndSmsOtp);
    expect(kagithane.verificationMode, PortalVerificationMode.recaptchaV2);

    final payload = kagithane.buildFillPayload(
      profile: sampleProfile.copyWith(birthDay: '5', birthMonth: 'Mart', birthYear: '1992'),
      draft: sampleDraft.copyWith(district: 'KAĞITHANE', street: 'büyükdere cd'),
      template: sampleTemplate,
    );
    expect(payload['birthDate'], '05.03.1992');
    expect(payload['firstName'], 'Deniz');
    expect(payload['lastName'], 'Yılmaz');
    expect(payload['phone'], '5321234567');
    expect(payload['street'], 'BÜYÜKDERE CADDESİ');
    expect(payload['subject'], sampleTemplate.title);
  });

  test('UlakbelPortalAdapter formats 3-part and DD.MM.YYYY dates, incidentAddress, and flags', () {
    final registry = PortalRegistry();
    final esenyurt = registry.byId('esenyurt_bel') as UlakbelPortalAdapter;
    final bahcelievler =
        registry.byId('bahcelievler_bel') as UlakbelPortalAdapter;

    expect(esenyurt.config.isWebForm, isTrue);
    expect(esenyurt.verificationMode, PortalVerificationMode.imageCaptcha);
    expect(
      bahcelievler.verificationMode,
      PortalVerificationMode.imageCaptchaAndSmsOtp,
    );

    final payload = esenyurt.buildFillPayload(
      profile: sampleProfile.copyWith(birthDay: '5', birthMonth: 'Mart', birthYear: '1992'),
      draft: sampleDraft.copyWith(district: 'ESENYURT', neighborhood: 'CUMHURİYET'),
      template: sampleTemplate,
    );
    expect(payload['birthDayPadded'], '05');
    expect(payload['birthMonthNumber'], '03');
    expect(payload['birthDate'], '05.03.1992');
    expect(payload['isWebForm'], isTrue);
    expect(payload['incidentAddress'], contains('CUMHURİYET Mahallesi'));
    expect(payload['incidentAddress'], contains('BARBAROS BULVARI'));
  });

  test('EsenlerPortalAdapter resolves default for ESENLER and formats payload', () {
    final registry = PortalRegistry();
    final esenler = registry.byId('esenler_bel') as EsenlerPortalAdapter;
    const municipalOnlyTemplate = ComplaintTemplate(
      id: 'broken_sidewalk',
      title: 'Bozuk Kaldırım',
      shortTitle: 'Kaldırım',
      category: 'altyapi',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: ['kaldırım'],
      bodyTemplate: 'Test',
      optionalPromptHint: '',
    );

    expect(
      registry.resolveDefaultPortalIds(
        template: municipalOnlyTemplate,
        city: 'İSTANBUL',
        district: 'ESENLER',
      ),
      ['esenler_bel'],
    );
    final payload = esenler.buildFillPayload(
      profile: sampleProfile,
      draft: sampleDraft.copyWith(district: 'ESENLER', street: 'büyükdere cd'),
      template: municipalOnlyTemplate,
    );
    expect(payload['phone'], '5321234567');
    expect(payload['street'], 'BÜYÜKDERE CADDESİ');
    expect(payload['subject'], 'Bozuk Kaldırım');
    expect(payload['description'], 'Test şikayet açıklaması');
  });

  test('CimerPortalAdapter requires manual e-Devlet auth and builds copy snippets', () {
    const cimer = CimerPortalAdapter();
    // CİMER now auto-runs on cimer.gov.tr direct form while staying zero-JS on turkiye.gov.tr.
    expect(cimer.authMode, PortalAuthMode.edevletManual);
    expect(cimer.autoRunAutofillOnLoad, isTrue);
    expect(cimer.supportsAssistedJsFill, isTrue);

    final snippets = cimer.buildCopySnippets(
      profile: sampleProfile,
      draft: sampleDraft.copyWith(
        city: 'İSTANBUL',
        district: 'ADALAR',
        detectedPlates: const ['34 ABC 123'],
      ),
      template: sampleTemplate,
    );
    final labels = snippets.map((s) => s.label).toList();
    expect(labels, containsAll(['Başvuru Metni', 'Kurum Adı', 'İBB', 'Adres', 'Plaka']));
    expect(
      snippets.firstWhere((s) => s.label == 'Kurum Adı').text,
      'ADALAR BELEDİYE BAŞKANLIĞI',
    );
  });

  test('EdevletEbelediyeAdapter injects zero JS on turkiye.gov.tr and runs guided fill on belediye.gov.tr', () {
    final registry = PortalRegistry();
    const ebelediye = EdevletEbelediyeAdapter();
    // turkiye.gov.tr moved to strictly zero-JS authHostnames; guided JS runs only on isteksikayet.belediye.gov.tr.
    expect(ebelediye.supportsAssistedJsFill, isTrue);
    expect(ebelediye.autofillScriptAsset, 'assets/adapters/edevlet_ebelediye.js');
    expect(ebelediye.authHostnames, contains('www.turkiye.gov.tr'));
    expect(ebelediye.allowedHostnames, contains('isteksikayet.belediye.gov.tr'));
    expect(ebelediye.authMode, PortalAuthMode.edevletManual);

    final snippets = ebelediye.buildCopySnippets(
      profile: sampleProfile,
      draft: sampleDraft.copyWith(city: 'İSTANBUL', district: 'SİLİVRİ'),
      template: sampleTemplate,
    );
    expect(snippets.map((s) => s.label), containsAll(['Başvuru Metni', 'Belediye', 'Adres']));

    const municipalOnlyTemplate = ComplaintTemplate(
      id: 'broken_sidewalk',
      title: 'Bozuk Kaldırım',
      shortTitle: 'Kaldırım',
      category: 'altyapi',
      defaultPortals: ['besiktas_bel'],
      besiktasContentType: 'ŞİKAYET',
      requiresPlate: false,
      keywords: ['kaldırım'],
      bodyTemplate: 'Test',
      optionalPromptHint: '',
    );
    final fallback = registry.resolveDefaultPortalIds(
      template: municipalOnlyTemplate,
      city: 'ANKARA',
      district: 'ÇANKAYA',
    );
    expect(fallback, ['cimer']);
  });

  group('S-02: incident location never falls back to profile home address', () {
    const homeProfile = UserProfile(
      firstName: 'Deniz',
      lastName: 'Yılmaz',
      identityNumber: '10000000146',
      birthDay: '15',
      birthMonth: 'Mart',
      birthYear: '1992',
      phoneNumber: '0532 123 45 67',
      email: 'deniz@example.com',
      defaultCity: 'İSTANBUL',
      defaultDistrict: 'BEŞİKTAŞ',
      defaultNeighborhood: 'LEVENT',
      defaultStreet: 'EV SOKAĞI',
      defaultAddress: 'Levent Mah. Ev Sokağı No:9',
      shareFullAddressWith112: false,
    );

    final emptyLocationDraft = ComplaintDraft(
      templateId: sampleTemplate.id,
      city: 'İSTANBUL',
      district: 'KADIKÖY',
      neighborhood: '',
      street: '',
      doorNo: '',
      extraAddress: '',
      renderedDescription: 'Test şikayet açıklaması',
    );

    test('Ihbar112PortalAdapter keeps empty incident location empty', () {
      const adapter = Ihbar112PortalAdapter();
      final p = adapter.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft,
        template: sampleTemplate,
      );
      expect(p['neighborhood'], '');
      expect(p['street'], '');
      expect(p['address'], '');
      expect(p['personalAddress'], 'İSTANBUL BEŞİKTAŞ');

      final blankCityDistrict = emptyLocationDraft.copyWith(
        city: '',
        district: '',
      );
      final pBlank = adapter.buildFillPayload(
        profile: homeProfile,
        draft: blankCityDistrict,
        template: sampleTemplate,
      );
      expect(pBlank['city'], '');
      expect(pBlank['district'], '');
      expect(pBlank['neighborhood'], '');
      expect(pBlank['street'], '');
      expect(pBlank['address'], '');
    });

    test('Bridge360PortalAdapter keeps empty incident location empty', () {
      final registry = PortalRegistry();
      final kadikoy = registry.byId('kadikoy_bel') as Bridge360PortalAdapter;
      final p = kadikoy.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft,
        template: sampleTemplate,
      );
      expect(p['neighborhood'], '');
      expect(p['street'], '');

      const besiktas = BesiktasPortalAdapter();
      final pBes = besiktas.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft.copyWith(district: 'BEŞİKTAŞ'),
        template: sampleTemplate,
      );
      expect(pBes['neighborhood'], '');
      expect(pBes['street'], '');
    });

    test('UlakbelPortalAdapter keeps empty incident location empty', () {
      final registry = PortalRegistry();
      final esenyurt = registry.byId('esenyurt_bel') as UlakbelPortalAdapter;
      final p = esenyurt.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft.copyWith(district: 'ESENYURT'),
        template: sampleTemplate,
      );
      expect(p['neighborhood'], '');
      expect(p['incidentAddress'], '');
    });

    test('UniversalEbelediyeAdapter keeps empty incident location empty', () {
      final registry = PortalRegistry();
      final kagithane =
          registry.byId('kagithane_bel') as UniversalEbelediyeAdapter;
      final p = kagithane.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft.copyWith(district: 'KAĞITHANE'),
        template: sampleTemplate,
      );
      expect(p['neighborhood'], '');
      expect(p['street'], '');
    });

    test('EsenlerPortalAdapter keeps empty incident location empty', () {
      const esenler = EsenlerPortalAdapter();
      final p = esenler.buildFillPayload(
        profile: homeProfile,
        draft: emptyLocationDraft.copyWith(district: 'ESENLER'),
        template: sampleTemplate,
      );
      expect(p['neighborhood'], '');
      expect(p['street'], '');
    });
  });

  test('trackingUrl is null when municipality portal has no dedicated tracking page',
      () {
    expect(const BesiktasPortalAdapter().trackingUrl, isNull);
    for (final adapter in [
      ...kIstanbulBridge360Adapters,
      ...kIstanbulUlakbelAdapters,
      ...kIstanbulUniversalAdapters,
    ]) {
      expect(
        adapter.trackingUrl,
        isNull,
        reason: '${adapter.id} must not fall back to entryUrl for trackingUrl',
      );
    }
    expect(const CimerPortalAdapter().trackingUrl, isNotNull);
    expect(const EsenlerPortalAdapter().trackingUrl, isNotNull);
    expect(const EdevletEbelediyeAdapter().trackingUrl, isNotNull);
  });
}
