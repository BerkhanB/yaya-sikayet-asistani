import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_template.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/portals/besiktas_adapter.dart';
import 'package:sikayet_uygulamasi/portals/ihbar112_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';
import 'package:sikayet_uygulamasi/portals/portal_security_guard.dart';

class _TestAuthPortal extends PortalAdapter {
  const _TestAuthPortal();

  @override
  String get id => 'test_auth_portal';
  @override
  String get displayName => 'Test Auth Portal';
  @override
  String get shortName => 'Test';
  @override
  String get entryUrl => 'https://cozummerkezi.ibb.istanbul/';
  @override
  String? get trackingUrl => null;
  @override
  Set<String> get allowedHostnames => const {'cozummerkezi.ibb.istanbul'};
  @override
  Set<String> get authHostnames => const {'giris.ibb.istanbul'};
  @override
  PortalRole get role => PortalRole.metropolitanMunicipality;
  @override
  PortalCoverage get coverage => const PortalCoverage(city: 'İSTANBUL');
  @override
  PortalAuthMode get authMode => PortalAuthMode.none;
  @override
  PortalVerificationMode get verificationMode => PortalVerificationMode.none;
  @override
  PortalFillCapability get fillCapability => PortalFillCapability.webViewAutofill;
  @override
  String get autofillScriptAsset => '';
  @override
  int get minDescriptionLength => 10;
  @override
  int get maxDescriptionLength => 2000;
  @override
  String get humanStepNote => '';
  @override
  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) =>
      const {};
  @override
  String buildClipboardSummary({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) =>
      '';
}

void main() {
  const besiktas = BesiktasPortalAdapter();
  const ihbar112 = Ihbar112PortalAdapter();

  group('PortalSecurityGuard.isAllowedUrlString', () {
    test('allows exact official HTTPS portal origins', () {
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'https://bridge360.besiktas.bel.tr/web-ticket.html?tscf=1',
          besiktas,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'https://ihbar.ng112.gov.tr/form',
          ihbar112,
        ),
        isTrue,
      );
    });

    test('blocks HTTP downgrade, redirects, and spoofed hostnames', () {
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'http://bridge360.besiktas.bel.tr/web-ticket.html',
          besiktas,
        ),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'https://bridge360.besiktas.bel.tr.evil.com/web-ticket.html',
          besiktas,
        ),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'https://evil.com/?next=https://bridge360.besiktas.bel.tr',
          besiktas,
        ),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'https://bridge360.besiktas.bel.tr/web-ticket.html',
          ihbar112,
        ),
        isFalse,
      );
      expect(PortalSecurityGuard.isAllowedUrlString('', besiktas), isFalse);
      expect(PortalSecurityGuard.isAllowedUrlString(null, besiktas), isFalse);
    });
  });

  test('rejects unexpected HTTPS ports and unsigned bridge messages', () {
    expect(PortalSecurityGuard.isAllowedUrlString('https://bridge360.besiktas.bel.tr:8443/', besiktas), isFalse);
    expect(PortalSecurityGuard.isAllowedUrlString('https://bridge360.besiktas.bel.tr:443/', besiktas), isTrue);
    final token = PortalSecurityGuard.newBridgeToken();
    expect(PortalSecurityGuard.unwrapBridgeMessage('{"message":"x"}', token), isNull);
    expect(PortalSecurityGuard.unwrapBridgeMessage('{"token":"$token","message":"x"}', token), 'x');
  });

  group('PortalSecurityGuard.isAllowedNavigation', () {
    test('allows official host on main frame and CAPTCHA hosts only on subframes',
        () {
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-konumu'),
          ihbar112,
          isMainFrame: true,
        ),
        isTrue,
      );
      // CAPTCHA hosts allowed in subframe, BLOCKED in main frame!
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('https://newassets.hcaptcha.com/captcha/v1/test'),
          ihbar112,
          isMainFrame: false,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('https://newassets.hcaptcha.com/captcha/v1/test'),
          ihbar112,
          isMainFrame: true,
        ),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('https://www.google.com/recaptcha/api2/anchor'),
          besiktas,
          isMainFrame: false,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('about:blank'),
          besiktas,
          isMainFrame: false,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse('about:blank'),
          besiktas,
          isMainFrame: true,
        ),
        isFalse,
      );
    });

    test('allows authHostnames for main-frame navigation only, never for autofill', () {
      const authPortal = _TestAuthPortal();
      final loginUri = Uri.parse('https://giris.ibb.istanbul/');
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          loginUri,
          authPortal,
          isMainFrame: true,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          loginUri,
          authPortal,
          isMainFrame: false,
        ),
        isFalse,
      );
      // Autofill JS, bridge messages, and file upload MUST stay blocked on auth hosts!
      expect(PortalSecurityGuard.isAllowedOrigin(loginUri, authPortal), isFalse);
      expect(
        PortalSecurityGuard.isAllowedUrlString(loginUri.toString(), authPortal),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(
          'http://giris.ibb.istanbul/',
          authPortal,
        ),
        isFalse,
      );
    });

    test('allows Zeytinburnu HTTPS :8880 origin and blocks HTTP downgrade', () {
      final zeytinburnu = PortalRegistry().byId('zeytinburnu_bel')!;
      const httpsUrl = 'https://ulakbel.zeytinburnu.bel.tr:8880/WebBasvuru//#/';
      const httpUrl = 'http://ulakbel.zeytinburnu.bel.tr:8880/WebBasvuru//#/';
      expect(
        PortalSecurityGuard.isAllowedUrlString(httpsUrl, zeytinburnu),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          Uri.parse(httpsUrl),
          zeytinburnu,
          isMainFrame: true,
        ),
        isTrue,
      );
      expect(
        PortalSecurityGuard.isAllowedUrlString(httpUrl, zeytinburnu),
        isFalse,
      );
    });

    test('CIMER allows e-Devlet main-frame navigation but strictly blocks JS/file origin on e-Devlet', () {
      final cimer = PortalRegistry().byId('cimer')!;
      final edevletUri = Uri.parse('https://giris.turkiye.gov.tr/Giris/gir');
      final cimerUri = Uri.parse('https://www.cimer.gov.tr/');

      expect(
        PortalSecurityGuard.isAllowedNavigation(
          edevletUri,
          cimer,
          isMainFrame: true,
        ),
        isTrue,
      );
      expect(PortalSecurityGuard.isAllowedOrigin(edevletUri, cimer), isFalse);
      expect(
        PortalSecurityGuard.isAllowedUrlString(edevletUri.toString(), cimer),
        isFalse,
      );
      expect(
        PortalSecurityGuard.isAllowedNavigation(
          cimerUri,
          cimer,
          isMainFrame: true,
        ),
        isTrue,
      );
      expect(PortalSecurityGuard.isAllowedOrigin(cimerUri, cimer), isTrue);
    });

    test('blocks dangerous schemes and arbitrary redirects on all frames', () {
      for (final isMain in [true, false]) {
        expect(
          PortalSecurityGuard.isAllowedNavigation(
            Uri.parse('file:///etc/passwd'),
            ihbar112,
            isMainFrame: isMain,
          ),
          isFalse,
        );
        expect(
          PortalSecurityGuard.isAllowedNavigation(
            Uri.parse('javascript:alert(1)'),
            besiktas,
            isMainFrame: isMain,
          ),
          isFalse,
        );
        expect(
          PortalSecurityGuard.isAllowedNavigation(
            Uri.parse('intent://scan/#Intent;end'),
            besiktas,
            isMainFrame: isMain,
          ),
          isFalse,
        );
        expect(
          PortalSecurityGuard.isAllowedNavigation(
            Uri.parse('https://phishing.example.com/login'),
            ihbar112,
            isMainFrame: isMain,
          ),
          isFalse,
        );
      }
    });
  });

  group('PortalSecurityGuard.validateDescriptions', () {
    test('enforces per-portal min and max character limits', () {
      final shortDraft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        renderedDescription: 'Kısa',
        portalDescriptions: const {
          'besiktas_bel': 'Kısa',
          'ihbar_112': 'Çok kısa 112 metni',
        },
      );
      final issues = PortalSecurityGuard.validateDescriptions(
        shortDraft,
        const [ihbar112, besiktas],
      );
      expect(issues, hasLength(2));
      expect(issues.any((i) => i.portalId == 'ihbar_112' && i.minLength == 50), isTrue);
      expect(issues.any((i) => i.portalId == 'besiktas_bel' && i.minLength == 10), isTrue);

      final tooLongDraft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        renderedDescription: 'A' * 2001,
        portalDescriptions: {
          'besiktas_bel': 'A' * 2001,
          'ihbar_112': 'B' * 3001,
        },
      );
      final longIssues = PortalSecurityGuard.validateDescriptions(
        tooLongDraft,
        const [ihbar112, besiktas],
      );
      expect(longIssues, hasLength(2));

      final validDraft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        renderedDescription: 'Belediye için yeterli uzunlukta dilekçe metni.',
        portalDescriptions: const {
          'besiktas_bel': 'Belediye için yeterli uzunlukta dilekçe metni.',
          'ihbar_112':
              'Beşiktaş Nisbetiye Büyükdere Caddesi üzerinde kaldırıma park eden 34 ABC 123 plakalı araç yaya geçişini engellemektedir.',
        },
      );
      expect(
        PortalSecurityGuard.validateDescriptions(
          validDraft,
          const [ihbar112, besiktas],
        ),
        isEmpty,
      );
    });
  });

  group('PortalSecurityGuard.buildGuardedAutofillScript', () {
    test('wraps adapter and payload in atomic in-page HTTPS hostname check',
        () {
      final js = PortalSecurityGuard.buildGuardedAutofillScript(
        adapterScript: 'window.__sikayetAutofill = async () => ({ ok: true });',
        payload: const {'identityNumber': '10000000146'},
        portal: ihbar112,
      );
      expect(js, contains('"ihbar.ng112.gov.tr"'));
      expect(js, contains("__proto !== 'https:'"));
      // Updated for wildcard subdomain pattern matching (*.domain) in PortalSecurityGuard.
      expect(js, contains('!__hostOk'));
      // Origin guard check MUST appear before the adapter script & payload invocation!
      expect(
        js.indexOf('!__hostOk'),
        lessThan(js.indexOf('window.__sikayetAutofill(')),
      );
    });
  });

  group('PortalSecurityGuard.isFileSelectorOriginStillValid', () {
    test('rejects file attachment if URL or navigation epoch changed during pick',
        () {
      expect(
        PortalSecurityGuard.isFileSelectorOriginStillValid(
          preUrl: 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-detayi',
          postUrl: 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-detayi',
          preEpoch: 3,
          postEpoch: 3,
          portal: ihbar112,
        ),
        isTrue,
      );
      // Background redirect to spoofed host during gallery pick -> BLOCK!
      expect(
        PortalSecurityGuard.isFileSelectorOriginStillValid(
          preUrl: 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-detayi',
          postUrl: 'https://evil.example.com/upload',
          preEpoch: 3,
          postEpoch: 3,
          portal: ihbar112,
        ),
        isFalse,
      );
      // Navigation epoch changed while picker was open -> BLOCK!
      expect(
        PortalSecurityGuard.isFileSelectorOriginStillValid(
          preUrl: 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-detayi',
          postUrl: 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-detayi',
          preEpoch: 3,
          postEpoch: 4,
          portal: ihbar112,
        ),
        isFalse,
      );
    });
  });

  group('AutofillExecutionReport.parse', () {
    test('reports mandatory failure and names only the first problem', () {
      const json = '''
      {
        "ok": false,
        "fields": [
          {"key": "identityNumber", "label": "T.C.", "status": "filled", "mandatory": true, "detail": ""},
          {"key": "street", "label": "Cadde / Sokak", "status": "ambiguous", "mandatory": false, "detail": "2 eşleşme"},
          {"key": "description", "label": "Açıklama", "status": "missing", "mandatory": true, "detail": ""}
        ],
        "warnings": ["Açıklama doldurulamadı"]
      }
      ''';
      final report = AutofillExecutionReport.parse(json);
      expect(report.ok, isFalse);
      expect(report.problem!.key, 'street');
      expect(
        report.guidance,
        'Cadde / Sokak: sayfada işaretli kutuyu tamamlayın.',
      );
      expect(report.warnings, contains('Açıklama doldurulamadı'));
    });
  });
}
