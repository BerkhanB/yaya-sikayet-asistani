import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';
import 'package:sikayet_uygulamasi/data/storage/incident_photo_store_factory.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/composer/composer_screen.dart';
import 'package:sikayet_uygulamasi/features/profile/profile_screen.dart';
import 'package:sikayet_uygulamasi/features/submission/portal_submission_result.dart';
import 'package:sikayet_uygulamasi/features/submission/portal_webview_mobile.dart'
    as mobile_sub;
import 'package:sikayet_uygulamasi/features/submission/portal_webview_web.dart'
    as web_sub;

void main() {
  group('S-03: FreeGeocodingService neighborhood and unknown city/district', () {
    const besiktasMah = ['ABBASAĞA', 'ARNAVUTKÖY', 'CİHANNÜMA', 'MECİDİYE'];

    FreeGeocodingService serviceReturning(Map<String, dynamic> address) {
      return FreeGeocodingService(
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'display_name': address.values.where((v) => v.toString().isNotEmpty).join(', '),
              'address': address,
            }),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
    }

    test('does not map Şişli/Mecidiyeköy to Beşiktaş/MECİDİYE', () async {
      final service = serviceReturning({
        'province': 'İstanbul',
        'town': 'Şişli',
        'suburb': 'Mecidiyeköy',
      });
      final addr = await service.reverseGeocode(
        41.066,
        28.995,
        besiktasMah,
        allowExternalService: true,
      );
      expect(addr, isNotNull);
      expect(addr!.district, 'ŞİŞLİ');
      expect(addr.neighborhood, 'MECİDİYEKÖY');
    });

    test('does not map Arnavutköy/Boğazköy to Beşiktaş/ARNAVUTKÖY', () async {
      final service = serviceReturning({
        'province': 'İstanbul',
        'town': 'Arnavutköy',
        'suburb': 'Boğazköy',
      });
      final addr = await service.reverseGeocode(
        41.186,
        28.739,
        besiktasMah,
        allowExternalService: true,
      );
      expect(addr, isNotNull);
      expect(addr!.district, 'ARNAVUTKÖY');
      expect(addr.neighborhood, 'BOĞAZKÖY');
    });

    test('does not fabricate İSTANBUL/BEŞİKTAŞ when city/district missing',
        () async {
      final service = serviceReturning({
        'suburb': 'Merkez',
      });
      final addr = await service.reverseGeocode(
        39.920,
        32.854,
        besiktasMah,
        allowExternalService: true,
      );
      expect(addr, isNotNull);
      expect(addr!.city, '');
      expect(addr.district, '');
      expect(addr.neighborhood, 'MERKEZ');
    });

    test('uses official Beşiktaş list when district is Beşiktaş', () async {
      final service = serviceReturning({
        'province': 'İstanbul',
        'town': 'Beşiktaş',
        'suburb': 'Cihannüma Mahallesi',
      });
      final addr = await service.reverseGeocode(
        41.045,
        29.008,
        besiktasMah,
        allowExternalService: true,
      );
      expect(addr, isNotNull);
      expect(addr!.district, 'BEŞİKTAŞ');
      expect(addr.neighborhood, 'CİHANNÜMA');
    });
  });

  group('S-07 & S-08: AppController wipeAllLocalData and saveProfile', () {
    test('S-08: saveProfile does not mutate memory when repository save fails',
        () async {
      SharedPreferences.setMockInitialValues({});
      final failingRepo = _FailingProfileRepository(shouldFailSave: true);
      final controller = AppController(
        secureStore: InMemorySecureKvStore(),
        profileRepo: failingRepo,
      );
      await controller.initialize();
      const initial = UserProfile(firstName: 'Eski', lastName: 'Ad');
      failingRepo.shouldFailSave = false;
      await controller.saveProfile(initial);
      failingRepo.shouldFailSave = true;

      await expectLater(
        controller.saveProfile(const UserProfile(firstName: 'Yeni', lastName: 'Ad')),
        throwsException,
      );
      expect(controller.profile.firstName, 'Eski');
    });

    test(
        'S-07: wipeAllLocalData runs every step even if secureStore delete fails',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = _FailingDeleteSecureStore();
      final photoStore = _SpyPhotoStore();
      var webViewCleared = false;
      final controller = AppController(
        secureStore: store,
        photoStore: photoStore,
        webViewDataCleaner: () async {
          webViewCleared = true;
        },
      );
      await controller.initialize();
      await controller.historyRepo.add(
        ComplaintRecord(
          id: 'inc_123',
          createdAt: DateTime(2026, 12, 26),
          templateId: 'sidewalk_parking_vehicle',
          templateTitle: 'Test',
          category: 'yaya_guvenligi',
          description: 'Test',
        ),
      );
      controller.history = await controller.historyRepo.loadAll();
      expect(controller.history, hasLength(1));

      store.failDeletes = true;
      final result = await controller.wipeAllLocalData();

      expect(result.isComplete, isFalse);
      expect(result.failedSteps, isNotEmpty);
      expect(controller.history, isEmpty);
      expect(await controller.historyRepo.loadAll(), isEmpty);
      expect(photoStore.clearAllCalls, 1);
      expect(photoStore.clearTempCalls, 1);
      expect(webViewCleared, isTrue);
    });

    testWidgets(
        'S-08 widget: ProfileScreen shows error and keeps old profile when save fails',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final failingRepo = _FailingProfileRepository(shouldFailSave: false);
      final controller = AppController(
        secureStore: InMemorySecureKvStore(),
        profileRepo: failingRepo,
      );
      await tester.runAsync(() async {
        await controller.initialize();
        await controller.saveProfile(
          const UserProfile(
            firstName: 'Deniz',
            lastName: 'Yılmaz',
            identityNumber: '10000000146',
            phoneNumber: '5321234567',
          ),
        );
      });
      failingRepo.shouldFailSave = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProfileScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Ad *'),
        'Yeni',
      );
      final saveBtn = find.text('Profili Şifreli Kaydet');
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Profil kaydedilemedi'), findsOneWidget);
      expect(controller.profile.firstName, 'Deniz');
    });

    testWidgets(
        'S-07 widget: ProfileScreen reports partial wipe failure dialog',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _FailingDeleteSecureStore()..failDeletes = true;
      final controller = AppController(
        secureStore: store,
        photoStore: _SpyPhotoStore(),
        webViewDataCleaner: () async {},
      );
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProfileScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      final wipeBtn = find.text('Tüm Yerel Verileri Sil');
      await tester.scrollUntilVisible(
        wipeBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(wipeBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hepsini Sil'));
      await tester.pumpAndSettle();

      expect(find.text('Silme Kısmen Tamamlandı'), findsOneWidget);
    });
  });

  group('S-05 & S-08: Submission back confirmation, partial save, and errors',
      () {
    Future<AppController> createController({
      HistoryRepository? historyRepo,
    }) async {
      SharedPreferences.setMockInitialValues({});
      return AppController(
        secureStore: InMemorySecureKvStore(),
        historyRepo: historyRepo,
        photoStore: _SpyPhotoStore(),
      );
    }

    testWidgets(
        'S-05 mobile: back asks confirmation and partial save preserves remaining portal on same incident',
        (tester) async {
      final controller = await createController();
      await tester.runAsync(() => controller.initialize());
      final tpl = controller.templateById('sidewalk_parking_vehicle')!;
      final ibb = controller.portalRegistry.byId('ibb_whatsapp')!;
      final atasehir = controller.portalRegistry.byId('atasehir_whatsapp')!;
      final draft = ComplaintDraft(
        templateId: tpl.id,
        selectedPortals: [ibb.id, atasehir.id],
        neighborhood: 'CAFERAĞA',
        renderedDescription: 'Test açıklaması yeterince uzun olmalıdır.',
      );

      PortalSubmissionResult? poppedResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedResult =
                      await Navigator.of(ctx).push<PortalSubmissionResult>(
                    MaterialPageRoute(
                      builder: (_) => mobile_sub.PortalSubmissionScreen(
                        controller: controller,
                        portals: [ibb, atasehir],
                        draft: draft,
                        template: tpl,
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Back without saving -> shows confirmation dialog, stays on screen when Kal tapped.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Portal Ekranından Çıkılsın mı?'), findsOneWidget);
      await tester.tap(find.text('Kal'));
      await tester.pumpAndSettle();
      expect(poppedResult, isNull);

      // Save first portal -> advances to second portal.
      final save1Btn = find.text('Gönderdim — Sıradaki Kuruma Geç');
      await tester.scrollUntilVisible(
        save1Btn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save1Btn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gönderdim / Kaydet'));
      await tester.pumpAndSettle();

      // Now exit before saving second portal -> partial save dialog.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Gönderimden Çıkılsın mı?'), findsOneWidget);
      await tester.tap(find.text('Taslağı Koruyarak Çık'));
      await tester.pumpAndSettle();

      expect(poppedResult, isNotNull);
      expect(poppedResult!.completedPortalIds, ['ibb_whatsapp']);
      expect(poppedResult!.remainingPortalIds, ['atasehir_whatsapp']);
      expect(poppedResult!.hasRemaining, isTrue);

      // Resume with existingIncidentId and save second portal -> 1 incident, 2 submissions.
      PortalSubmissionResult? secondResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  secondResult =
                      await Navigator.of(ctx).push<PortalSubmissionResult>(
                    MaterialPageRoute(
                      builder: (_) => mobile_sub.PortalSubmissionScreen(
                        controller: controller,
                        portals: [atasehir],
                        draft: draft,
                        template: tpl,
                        existingIncidentId: poppedResult!.incidentId,
                      ),
                    ),
                  );
                },
                child: const Text('Resume'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      final save2Btn = find.text('Gönderdim / Kaydet');
      await tester.scrollUntilVisible(
        save2Btn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save2Btn);
      await tester.pumpAndSettle();
      // Dialog button also says 'Gönderdim / Kaydet' (last one is inside dialog).
      await tester.tap(find.text('Gönderdim / Kaydet').last);
      await tester.pumpAndSettle();

      expect(secondResult?.allCompleted, isTrue);
      expect(controller.history, hasLength(1));
      expect(controller.history.first.submissions, hasLength(2));
    });

    testWidgets(
        'S-05 web: back confirmation and partial save preserves remaining portal',
        (tester) async {
      final controller = await createController();
      await tester.runAsync(() => controller.initialize());
      final tpl = controller.templateById('sidewalk_parking_vehicle')!;
      final p1 = controller.portalRegistry.byId('ihbar_112')!;
      final p2 = controller.portalRegistry.byId('besiktas_bel')!;
      final draft = ComplaintDraft(
        templateId: tpl.id,
        selectedPortals: [p1.id, p2.id],
        neighborhood: 'ABBASAĞA',
        renderedDescription: 'Test açıklaması yeterince uzun olmalıdır.',
      );

      PortalSubmissionResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(ctx).push<PortalSubmissionResult>(
                    MaterialPageRoute(
                      builder: (_) => web_sub.PortalSubmissionScreen(
                        controller: controller,
                        portals: [p1, p2],
                        draft: draft,
                        template: tpl,
                      ),
                    ),
                  );
                },
                child: const Text('OpenWeb'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenWeb'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Portal Ekranından Çıkılsın mı?'), findsOneWidget);
      await tester.tap(find.text('Kal'));
      await tester.pumpAndSettle();

      final saveBtn = find.text('Gönderdim — Sıradaki Kuruma Geç');
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Gönderimden Çıkılsın mı?'), findsOneWidget);
      await tester.tap(find.text('Taslağı Koruyarak Çık'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.completedPortalIds, ['ihbar_112']);
      expect(result!.remainingPortalIds, ['besiktas_bel']);
    });

    testWidgets(
        'S-08 mobile submission: keeps tracking number visible on save error',
        (tester) async {
      final controller = await createController(
        historyRepo: _FailingHistoryRepository(),
      );
      await tester.runAsync(() => controller.initialize());
      final tpl = controller.templateById('sidewalk_parking_vehicle')!;
      final ibb = controller.portalRegistry.byId('ibb_whatsapp')!;
      final draft = ComplaintDraft(
        templateId: tpl.id,
        selectedPortals: [ibb.id],
        renderedDescription: 'Test açıklaması yeterince uzun olmalıdır.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: mobile_sub.PortalSubmissionScreen(
            controller: controller,
            portals: [ibb],
            draft: draft,
            template: tpl,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.text('Gönderdim / Kaydet');
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'TRK-998877');
      await tester.tap(find.text('Gönderdim / Kaydet').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Başvuru geçmişe kaydedilemedi'), findsOneWidget);
      expect(find.textContaining('TRK-998877'), findsOneWidget);
    });

    testWidgets(
        'S-08 web submission: keeps tracking number in field on save error',
        (tester) async {
      final controller = await createController(
        historyRepo: _FailingHistoryRepository(),
      );
      await tester.runAsync(() => controller.initialize());
      final tpl = controller.templateById('sidewalk_parking_vehicle')!;
      final p1 = controller.portalRegistry.byId('ihbar_112')!;
      final draft = ComplaintDraft(
        templateId: tpl.id,
        selectedPortals: [p1.id],
        renderedDescription: 'Test açıklaması yeterince uzun olmalıdır.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: web_sub.PortalSubmissionScreen(
            controller: controller,
            portals: [p1],
            draft: draft,
            template: tpl,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = find.byType(TextField);
      await tester.scrollUntilVisible(
        field,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, 'TRK-998877');
      final saveBtn = find.text('Gönderdim — Geçmişe Kaydet');
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Başvuru geçmişe kaydedilemedi'), findsOneWidget);
      final textField = tester.widget<TextField>(field);
      expect(textField.controller?.text, 'TRK-998877');
    });
  });

  group('S-01, S-04, S-06: ComposerScreen P0 fixes', () {
    void setPhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets(
        'S-01: coordinates-only GPS clears profile home address but preserves manual street',
        (tester) async {
      setPhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final geo = _StubGeocodingService()
        ..nextGps = const ResolvedAddress(
          latitude: 40.990,
          longitude: 29.028,
          source: LocationSource.gps,
        );
      final controller = AppController(
        secureStore: InMemorySecureKvStore(),
        geocodingService: geo,
      );
      await tester.runAsync(() async {
        await controller.initialize();
        await controller.saveProfile(
          const UserProfile(
            defaultCity: 'İSTANBUL',
            defaultDistrict: 'BEŞİKTAŞ',
            defaultNeighborhood: 'LEVENT',
            defaultStreet: 'EV SOKAĞI',
            allowExternalGeocoding: false,
          ),
        );
      });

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

      final gpsBtn = find.text('GPS Bul');
      await tester.ensureVisible(gpsBtn);
      await tester.tap(gpsBtn);
      await tester.pumpAndSettle();

      expect(find.text('Koordinat (GPS): 40.99000, 29.02800'), findsOneWidget);
      final districtFinder =
          find.byKey(const ValueKey('composer_district_text_field'));
      await tester.ensureVisible(districtFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(districtFinder).controller?.text, isEmpty);
      expect(find.textContaining('LEVENT'), findsNothing);
      expect(find.textContaining('EV SOKAĞI'), findsNothing);
      final streetFinder = find.widgetWithText(TextField, 'Cadde / Sokak');
      await tester.ensureVisible(streetFinder);
      await tester.pumpAndSettle();
      final streetField = tester.widget<TextField>(streetFinder);
      expect(streetField.controller?.text, isEmpty);

      // Now type manual street and tap GPS again -> must preserve manual street!
      await tester.enterText(streetFinder, 'MODA CADDESİ');
      await tester.pumpAndSettle();
      await tester.ensureVisible(gpsBtn);
      await tester.pumpAndSettle();
      await tester.tap(gpsBtn);
      await tester.pumpAndSettle();

      await tester.ensureVisible(streetFinder);
      await tester.pumpAndSettle();
      expect(streetField.controller?.text, 'MODA CADDESİ');
    });

    testWidgets(
        'S-04: editing Kapı No does not overwrite manually edited 112 text',
        (tester) async {
      setPhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final controller = AppController(
        secureStore: InMemorySecureKvStore(),
        geocodingService: _StubGeocodingService(),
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

      const custom112 =
          'Özel manuel 112 metni elli karakterden uzun olmak zorunda burada.';
      final besiktasChip = find.widgetWithText(FilterChip, 'Beşiktaş Belediyesi');
      await tester.scrollUntilVisible(
        besiktasChip,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(besiktasChip);
      await tester.pumpAndSettle();

      final ihbarFieldFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.startsWith('112 İhbar Web Metni') ?? false),
      );
      await tester.scrollUntilVisible(
        ihbarFieldFinder,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(ihbarFieldFinder, custom112);
      await tester.pumpAndSettle();

      final doorField = find.widgetWithText(TextField, 'Kapı No');
      await tester.scrollUntilVisible(
        doorField,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(doorField, '42');
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        ihbarFieldFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final ihbarField = tester.widget<TextField>(ihbarFieldFinder);
      expect(ihbarField.controller?.text, custom112);

      final muniFieldFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.startsWith('Belediye Açıklaması') ?? false),
      );
      await tester.scrollUntilVisible(
        muniFieldFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final muniField = tester.widget<TextField>(muniFieldFinder);
      expect(muniField.controller?.text, contains('42'));
    });

    testWidgets(
        'S-06: photo-add time, first EXIF wins over second photo, and edit button opens picker',
        (tester) async {
      setPhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final tempDir = Directory.systemTemp.createTempSync('p0_s06_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      // Valid 1x1 transparent PNG bytes so Image.memory decodes cleanly.
      const pngBytes = <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
      ];
      final p1 = File('${tempDir.path}${Platform.pathSeparator}p1.png')
        ..writeAsBytesSync(pngBytes);
      final p2 = File('${tempDir.path}${Platform.pathSeparator}p2.png')
        ..writeAsBytesSync(pngBytes);

      final geo = _StubGeocodingService()
        ..exifQueue.addAll([
          const ExifPhotoInfo(), // 1st photo (Case A): no EXIF
          ExifPhotoInfo(takenAt: DateTime(2026, 12, 26, 14, 15)), // Case C 1st photo: first EXIF
          ExifPhotoInfo(takenAt: DateTime(2025, 1, 10, 8, 30)), // Case C 2nd photo: must NOT overwrite
        ]);
      final controller = AppController(
        secureStore: InMemorySecureKvStore(),
        geocodingService: geo,
      );
      await tester.runAsync(() => controller.initialize());

      Future<void> flushFileIo() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      // Case A: select non-plate template first, then attach photo with no EXIF.
      List<String> incomingA = const [];
      late void Function(List<String>) setIncomingA;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) {
                setIncomingA = (paths) => setState(() => incomingA = paths);
                return ComposerScreen(
                  controller: controller,
                  incomingPhotoPaths: incomingA,
                  onIncomingConsumed: () {},
                  onReuseConsumed: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('İşletme İşgali'));
      await tester.pumpAndSettle();
      setIncomingA([p1.path]);
      await tester.pump();
      await flushFileIo();
      expect(find.textContaining('Fotoğraf ekleme anı'), findsOneWidget);

      // Case B: edit button exists and opens DatePicker.
      final editBtn = find.byKey(const ValueKey('edit_observed_at_btn'));
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      // Case C: fresh composer, non-plate template, 1st EXIF photo sets time, 2nd does NOT overwrite it.
      List<String> incomingC = const [];
      late void Function(List<String>) setIncomingC;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('fresh_case_c'),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) {
                setIncomingC = (paths) => setState(() => incomingC = paths);
                return ComposerScreen(
                  controller: controller,
                  incomingPhotoPaths: incomingC,
                  onIncomingConsumed: () {},
                  onReuseConsumed: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('İşletme İşgali'));
      await tester.pumpAndSettle();
      setIncomingC([p1.path, p2.path]);
      await tester.pump();
      await flushFileIo();
      expect(find.textContaining('26.12.2026 14:15 (EXIF)'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

class _FailingHistoryRepository implements HistoryRepository {
  @override
  Future<List<ComplaintRecord>> loadAll() async => [];

  @override
  Future<void> add(ComplaintRecord record) async {
    throw Exception('history write failed');
  }

  @override
  Future<void> update(ComplaintRecord record) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<void> clearAll() async {}

  @override
  Future<String> exportJson() async => '[]';

  @override
  Future<int> importJson(String rawJson) async => 0;
}

class _StubGeocodingService implements GeocodingService {
  ResolvedAddress? nextGps;
  final List<ExifPhotoInfo> exifQueue = [];

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes) async {
    if (exifQueue.isNotEmpty) return exifQueue.removeAt(0);
    return const ExifPhotoInfo();
  }

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
  }) async =>
      nextGps;

  @override
  Future<ResolvedAddress?> reverseGeocode(
    double latitude,
    double longitude,
    List<String> officialNeighborhoods, {
    LocationSource source = LocationSource.gps,
    DateTime? takenAt,
    bool allowExternalService = false,
  }) async {
    return ResolvedAddress(
      latitude: latitude,
      longitude: longitude,
      source: source,
      takenAt: takenAt,
    );
  }
}

class _FailingProfileRepository implements ProfileRepository {
  UserProfile _stored = const UserProfile();
  bool shouldFailSave;

  _FailingProfileRepository({required this.shouldFailSave});

  @override
  Future<UserProfile> load() async => _stored;

  @override
  Future<void> save(UserProfile profile) async {
    if (shouldFailSave) throw Exception('disk full');
    _stored = profile;
  }

  @override
  Future<void> clear() async {
    _stored = const UserProfile();
  }
}

class _FailingDeleteSecureStore extends InMemorySecureKvStore {
  bool failDeletes = false;

  @override
  Future<void> delete(String key) async {
    if (failDeletes) throw Exception('keystore delete error');
    await super.delete(key);
  }

  @override
  Future<void> deleteAll() async {
    if (failDeletes) throw Exception('keystore deleteAll error');
    await super.deleteAll();
  }
}

class _SpyPhotoStore extends PlatformIncidentPhotoStore {
  int clearAllCalls = 0;
  int clearTempCalls = 0;

  @override
  Future<List<String>> persistPhotos({
    required String incidentId,
    required List<String> sourcePaths,
  }) async =>
      sourcePaths;

  @override
  Future<void> deleteIncidentPhotos(String incidentId) async {}

  @override
  Future<void> clearAll() async {
    clearAllCalls++;
  }

  @override
  Future<void> clearTemporaryPhotos() async {
    clearTempCalls++;
  }
}
