import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/core/platform/file_bytes_factory.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';
import 'package:sikayet_uygulamasi/data/storage/incident_photo_store_factory.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_complaint_screen.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_photo.dart';
import 'package:sikayet_uygulamasi/main.dart';

/// Secure store wrapper that lets tests pause a write in-flight to reproduce
/// autosave vs. clearSavedDraft race conditions.
class _FakePhotoStore extends PlatformIncidentPhotoStore {
  int clearAllCalls = 0;
  Completer<void>? clearAllGate;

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
    if (clearAllGate != null && !clearAllGate!.isCompleted) {
      await clearAllGate!.future;
    }
  }
}

class _DelayedWriteSecureStore extends InMemorySecureKvStore {
  Completer<void>? writeGate;

  @override
  Future<void> write(String key, String value) async {
    if (writeGate != null && !writeGate!.isCompleted) {
      await writeGate!.future;
    }
    await super.write(key, value);
  }
}

class _ControllableGeocodingService implements GeocodingService {
  Completer<ResolvedAddress?>? gpsCompleter;
  ExifPhotoInfo nextExif = const ExifPhotoInfo();
  int readPhotoExifCalls = 0;
  int resolveCurrentLocationCalls = 0;

  @override
  Future<List<ResolvedAddress>> searchPlaces(String query) async => const [];

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes) async {
    readPhotoExifCalls++;
    return nextExif;
  }

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async {
    resolveCurrentLocationCalls++;
    if (gpsCompleter != null) return gpsCompleter!.future;
    return null;
  }

  @override
  Future<ResolvedAddress?> reverseGeocode(
    double latitude,
    double longitude,
    List<String> officialNeighborhoods, {
    LocationSource source = LocationSource.gps,
    DateTime? takenAt,
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async {
    return ResolvedAddress(
      latitude: latitude,
      longitude: longitude,
      source: source,
      takenAt: takenAt,
    );
  }
}

void main() {
  test('UserProfile defaults allowExternalGeocoding to false', () {
    const fresh = UserProfile();
    expect(fresh.allowExternalGeocoding, isFalse);

    final fromEmptyJson = UserProfile.fromJson(const {});
    expect(fromEmptyJson.allowExternalGeocoding, isFalse);
  });

  test('FreeGeocodingService makes zero HTTP calls when external geocoding is off',
      () async {
    var httpCalled = false;
    final mockHttp = MockClient((request) async {
      httpCalled = true;
      return http.Response('{}', 200);
    });
    final service = FreeGeocodingService(httpClient: mockHttp);

    final addr = await service.reverseGeocode(
      41.042,
      29.006,
      const ['ABBASAĞA'],
    );
    expect(httpCalled, isFalse);
    expect(addr, isNotNull);
    expect(addr!.latitude, 41.042);
    expect(addr.neighborhood, isEmpty);
  });

  test(
      'P0: Deleting a draft prevents an older in-flight autosave from resurrecting it',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = _DelayedWriteSecureStore();
    final controller = AppController(secureStore: store);
    await controller.initialize();

    final draft = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      neighborhood: 'NİSBETİYE',
      street: 'Büyükdere Cd',
      userNote: 'Silinmesi gereken taslak',
    );

    // Pause the master-key write during autosave, then clear while in flight!
    store.writeGate = Completer<void>();
    final pendingAutosave = controller.autosaveDraft(draft);

    // Clear draft before the older autosave completes.
    final clearFuture = controller.clearSavedDraft();
    store.writeGate!.complete();

    await Future.wait([pendingAutosave, clearFuture]);

    // Draft MUST stay cleared!
    final recovered = await controller.draftRepo.loadIfFresh();
    expect(recovered, isNull);
  });

  test(
      'P0: Concurrent autosaveDraft calls NEVER delete each other and keep latest draft',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = _DelayedWriteSecureStore();
    final controller = AppController(secureStore: store);
    await controller.initialize();

    final draft1 = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      neighborhood: 'NİSBETİYE',
      street: 'İlk Sokak',
      userNote: 'Birinci taslak',
    );
    final draft2 = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      neighborhood: 'NİSBETİYE',
      street: 'İkinci Cadde',
      userNote: 'İkinci güncel taslak',
    );

    store.writeGate = Completer<void>();
    final save1 = controller.autosaveDraft(draft1);
    final save2 = controller.autosaveDraft(draft2);
    store.writeGate!.complete();

    await Future.wait([save1, save2]);

    final recovered = await controller.draftRepo.loadIfFresh();
    expect(recovered, isNotNull);
    expect(recovered!.draft.street, 'İkinci Cadde');
    expect(recovered.draft.userNote, 'İkinci güncel taslak');
  });

  test(
      'P0: autosaveDraft is blocked while wipeAllLocalData is still in progress',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemorySecureKvStore();
    final photoStore = _FakePhotoStore()..clearAllGate = Completer<void>();
    final controller = AppController(
      secureStore: store,
      photoStore: photoStore,
    );
    await controller.initialize();

    final wipeFuture = controller.wipeAllLocalData();
    expect(controller.isWipingLocalData, isTrue);

    // Attempt to autosave a new draft while wipe is mid-flight -> must be rejected!
    final duringWipeDraft = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      neighborhood: 'NİSBETİYE',
      street: 'Silme Sırasında Gelen Sokak',
      userNote: 'Yazılmamalı',
    );
    await controller.autosaveDraft(duringWipeDraft);

    photoStore.clearAllGate!.complete();
    await wipeFuture;

    expect(controller.isWipingLocalData, isFalse);
    expect(await controller.draftRepo.loadIfFresh(), isNull);
    expect(await store.read('sikayet_master_aes256_key_v1'), isNull);
  });

  test(
      'Per-portal submittedDescription is stored separately under one Incident',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(secureStore: InMemorySecureKvStore());
    await controller.initialize();

    final tpl = controller.templateById('sidewalk_parking_vehicle')!;
    final draft = ComplaintDraft(
      templateId: tpl.id,
      neighborhood: 'NİSBETİYE',
      street: 'BÜYÜKDERE CADDESİ',
      renderedDescription: 'Belediye için ayrıntılı yönetmelik metni.',
      portalDescriptions: const {
        'besiktas_bel': 'Belediye için ayrıntılı yönetmelik metni.',
        'ihbar_112':
            'Beşiktaş Nisbetiye Büyükdere Caddesi kaldırımında 34 ABC 123 plakalı araç yaya geçişini tamamen kapatmaktadır.',
      },
    );

    await controller.recordIncidentSubmission(
      incidentId: 'inc_split_1',
      draft: draft,
      template: tpl,
      portalId: 'ihbar_112',
      trackingNumber: '112-01',
    );
    await controller.recordIncidentSubmission(
      incidentId: 'inc_split_1',
      draft: draft,
      template: tpl,
      portalId: 'besiktas_bel',
      trackingNumber: 'BEL-01',
    );

    expect(controller.history, hasLength(1));
    final incident = controller.history.first;
    expect(
      incident.submissionFor('ihbar_112')?.submittedDescription,
      contains('34 ABC 123'),
    );
    expect(
      incident.submissionFor('besiktas_bel')?.submittedDescription,
      'Belediye için ayrıntılı yönetmelik metni.',
    );
  });

  testWidgets(
      'P1: A slow GPS answer does NOT replace the address typed meanwhile',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final geo = _ControllableGeocodingService()
      ..gpsCompleter = Completer<ResolvedAddress?>();
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      geocodingService: geo,
    );
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fotoğrafsız bildir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Adres bulunuyor…'), findsOneWidget);

    // GPS is still searching, so the user types the address.
    await tester.tap(find.text('Elle yaz'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BEŞİKTAŞ').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Mahalle *'),
      'BEBEK',
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Cadde / Sokak'),
      'YAZILAN SOKAK',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();

    // Now the stale GPS response arrives
    geo.gpsCompleter!.complete(
      const ResolvedAddress(
        latitude: 41.045,
        longitude: 29.005,
        neighborhood: 'ABBASAĞA',
        street: 'STALE CADDESİ',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('STALE CADDESİ'), findsNothing);
    expect(find.text('YAZILAN SOKAK'), findsOneWidget);
  });

  testWidgets(
      'Storage decryption warning banner is surfaced when encrypted storage fails',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'sikayet_complaint_history_enc_v2': 'v1:corrupted:ciphertext:blob',
    });
    final store = InMemorySecureKvStore();
    final controller = AppController(secureStore: store);
    await tester.runAsync(() => controller.initialize());

    expect(controller.storageWarning, isNotNull);

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Şifreli depolama uyarısı'), findsOneWidget);
  });

  testWidgets(
      'P1: Reusing a prior complaint does NOT carry over stale photos or verified plates into new draft',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(secureStore: InMemorySecureKvStore());
    await tester.runAsync(() => controller.initialize());

    final oldRec = ComplaintRecord(
      id: 'inc_old_photo',
      createdAt: DateTime(2026, 12, 20, 9, 0),
      templateId: 'sidewalk_parking_vehicle',
      templateTitle: 'Kaldırım İşgali (Hatalı Park)',
      category: 'yaya_guvenligi',
      neighborhood: 'NİSBETİYE',
      street: 'BÜYÜKDERE CADDESİ',
      plates: const ['34 OLD 999'],
      description: 'Eski şikayet açıklaması',
      photoPaths: const ['/tmp/old_day_photo.jpg'],
      submissions: [
        PortalSubmission(
          portalId: 'ihbar_112',
          submittedAt: DateTime(2026, 12, 20, 9, 5),
          submittedDescription: 'Eski 112 metni',
        ),
      ],
    );
    await tester.runAsync(() => controller.historyRepo.add(oldRec));
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    // Switch to Geçmiş tab and tap "Yeniden Kullan"
    await tester.tap(find.text('Geçmiş'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yeniden kullan'));
    await tester.pumpAndSettle();

    // Old photo is not attached, and old plate appears ONLY as unverified (not auto-inserted into text!)
    expect(
      find.textContaining('Yeni bir olaysa tarihi değiştirin ve fotoğraf ekleyin'),
      findsOneWidget,
    );
    expect(find.text('34 OLD 999'), findsOneWidget);
    expect(find.text('Plakayı kontrol edin'), findsOneWidget);
    // It must not count as confirmed, on screen or in the text.
    expect(find.text('Doğrulandı'), findsNothing);
    // The text is there once the user has said which kind it is.
    await tester.tap(find.text('Kaldırım üzerinde'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Metni oku'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Metni oku'));
    await tester.pumpAndSettle();
    expect(find.textContaining('34 OLD 999'), findsOneWidget);
  });

  testWidgets(
      'P0: wipeAllLocalData immediately closes an open complaint',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final photoStore = _FakePhotoStore();
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      photoStore: photoStore,
      geocodingService: _ControllableGeocodingService(),
    );
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fotoğrafsız bildir'));
    await tester.pumpAndSettle();

    // Type a sensitive note, choose a topic, and let autosave complete.
    final noteField =
        find.widgetWithText(TextField, 'Ara veya sorunu kısaca yazın');
    await tester.enterText(noteField, 'Silinmesi gereken gizli not');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();
    expect(find.text('Silinmesi gereken gizli not'), findsOneWidget);

    // Wipe all local data (as triggered from settings)
    final wipeFuture = controller.wipeAllLocalData();
    await tester.pumpAndSettle();
    await wipeFuture;
    await tester.pumpAndSettle();

    // The open complaint must be gone, on screen and in storage.
    expect(photoStore.clearAllCalls, 1);
    expect(find.text('Silinmesi gereken gizli not'), findsNothing);
    expect(await controller.draftRepo.loadIfFresh(), isNull);
  });

  testWidgets(
      'P1: Photo older than 6h without EXIF GPS does NOT overwrite location with live GPS',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final tmpDir = Directory.systemTemp.createTempSync('sikayet_old_photo_');
    final tmpFile = File('${tmpDir.path}${Platform.pathSeparator}old.png');
    // Valid 1x1 transparent PNG so Image.memory & decodeImageFromList succeed
    tmpFile.writeAsBytesSync(const <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);
    addTearDown(() {
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    final geo = _ControllableGeocodingService()
      ..nextExif = ExifPhotoInfo(
        takenAt: DateTime.now().subtract(const Duration(hours: 12)),
      );
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      geocodingService: geo,
    );
    await tester.runAsync(() => controller.initialize());
    final preRead = await tester.runAsync(() => readLocalFileBytes(tmpFile.path));
    expect(preRead, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: QuickComplaintScreen(
          controller: controller,
          photos: [QuickPhoto(path: tmpFile.path, bytes: preRead!)],
        ),
      ),
    );
    // Flush sequential real-I/O steps (file.exists() -> file.readAsBytes())
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.text('Tüm konuları göster'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();
    expect(geo.readPhotoExifCalls, 1);
    expect(geo.resolveCurrentLocationCalls, 0);
    expect(
      find.textContaining('Fotoğraf 6 saatten eski ve içinde konum yok'),
      findsAtLeastNWidgets(1),
    );
    // Drain autosave timer cleanly before test teardown.
    await tester.pump(const Duration(seconds: 1));
  });
}
