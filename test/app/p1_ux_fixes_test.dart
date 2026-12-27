import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/aes_gcm_cipher.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/composer/composer_screen.dart';
import 'package:sikayet_uygulamasi/features/shared/searchable_option_field.dart';

class _FakeGeocodingService implements GeocodingService {
  ResolvedAddress? nextGps;
  int gpsCalls = 0;

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes) async =>
      const ExifPhotoInfo();

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
  }) async {
    gpsCalls++;
    return nextGps;
  }

  @override
  Future<ResolvedAddress?> reverseGeocode(
    double latitude,
    double longitude,
    List<String> officialNeighborhoods, {
    LocationSource source = LocationSource.gps,
    DateTime? takenAt,
    bool allowExternalService = false,
  }) async =>
      nextGps;
}

class _InMemoryProfileRepo implements ProfileRepository {
  UserProfile current;

  _InMemoryProfileRepo([this.current = const UserProfile()]);

  @override
  Future<void> clear() async => current = const UserProfile();

  @override
  Future<UserProfile> load() async => current;

  @override
  Future<void> save(UserProfile profile) async => current = profile;
}

class _InMemoryHistoryRepo implements HistoryRepository {
  final List<ComplaintRecord> items;

  _InMemoryHistoryRepo([List<ComplaintRecord>? items])
      : items = List.of(items ?? const []);

  @override
  Future<void> add(ComplaintRecord record) async => items.insert(0, record);

  @override
  Future<void> clearAll() async => items.clear();

  @override
  Future<void> delete(String id) async => items.removeWhere((e) => e.id == id);

  @override
  Future<String> exportJson() async => '[]';

  @override
  Future<int> importJson(String rawJson) async => 0;

  @override
  Future<List<ComplaintRecord>> loadAll() async => List.unmodifiable(items);

  @override
  Future<void> update(ComplaintRecord record) async {
    final idx = items.indexWhere((e) => e.id == record.id);
    if (idx >= 0) items[idx] = record;
  }
}

Future<AppController> _createInitializedController(
  WidgetTester tester, {
  GeocodingService? geocodingService,
  UserProfile initialProfile = const UserProfile(),
  List<ComplaintRecord> history = const [],
  LocalDraftRepository? draftRepo,
  SecureKeyValueStore? secureStore,
  bool resetMockPrefs = true,
}) async {
  if (resetMockPrefs) {
    SharedPreferences.setMockInitialValues({});
  }
  final store = secureStore ?? InMemorySecureKvStore();
  final controller = AppController(
    secureStore: store,
    profileRepo: _InMemoryProfileRepo(initialProfile),
    historyRepo: _InMemoryHistoryRepo(history),
    draftRepo:
        draftRepo ?? LocalDraftRepository(secureStore: store, cipher: AesGcmCipher(store)),
    geocodingService: geocodingService ?? _FakeGeocodingService(),
  );
  await tester.runAsync(() => controller.initialize());
  return controller;
}

Widget _wrapComposer(
  AppController controller, {
  List<String> incomingPhotoPaths = const [],
}) {
  return MaterialApp(
    home: Scaffold(
      body: ComposerScreen(
        controller: controller,
        incomingPhotoPaths: incomingPhotoPaths,
        onIncomingConsumed: () {},
        onReuseConsumed: () {},
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('S-10: manual neighborhood/street edit preserves GPS and blocks overwrite',
      (tester) async {
    final geo = _FakeGeocodingService()
      ..nextGps = const ResolvedAddress(
        latitude: 41.07812,
        longitude: 29.01134,
        city: 'İSTANBUL',
        district: 'BEŞİKTAŞ',
        neighborhood: 'SİNANPAŞA',
        street: 'Barbaros Bulvarı',
        source: LocationSource.gps,
      );
    final controller = await _createInitializedController(
      tester,
      geocodingService: geo,
    );
    await tester.pumpWidget(_wrapComposer(controller));
    await tester.pumpAndSettle();

    // Tap GPS Bul to populate coordinates + address
    final gpsBtn = find.text('GPS Bul');
    await tester.scrollUntilVisible(
      gpsBtn,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(gpsBtn);
    await tester.pumpAndSettle();
    expect(find.text('Koordinat (GPS): 41.07812, 29.01134'), findsOneWidget);

    // Manually edit neighborhood — coordinates must remain
    final mahField = find.widgetWithText(TextField, 'Mahalle *');
    await tester.scrollUntilVisible(
      mahField,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(mahField, 'CİHANNÜMA');
    await tester.pumpAndSettle();
    expect(find.text('Koordinat (GPS): 41.07812, 29.01134'), findsOneWidget);

    // Subsequent GPS lookup must NOT overwrite user-edited neighborhood
    geo.nextGps = const ResolvedAddress(
      latitude: 41.05000,
      longitude: 29.01000,
      city: 'İSTANBUL',
      district: 'BEŞİKTAŞ',
      neighborhood: 'ABBASAĞA',
      street: 'Bağdat Caddesi',
      source: LocationSource.gps,
    );
    await tester.scrollUntilVisible(
      gpsBtn,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(gpsBtn);
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(gpsBtn);
    await tester.pumpAndSettle();
    expect(find.text('CİHANNÜMA'), findsOneWidget);
    expect(find.text('ABBASAĞA'), findsNothing);
    expect(find.textContaining('Elle girdiğiniz adres korundu'), findsOneWidget);

    // Explicit clear coords button removes coordinates
    final clearBtn = find.byKey(const ValueKey('clear_coords_btn'));
    await tester.scrollUntilVisible(
      clearBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();
    expect(find.text('Koordinat (GPS): 41.07812, 29.01134'), findsNothing);
  });

  testWidgets('S-12: saving profile updates untouched draft district, not touched draft',
      (tester) async {
    final controller = await _createInitializedController(tester);
    await tester.pumpWidget(_wrapComposer(controller));
    await tester.pumpAndSettle();

    final locHeader = find.textContaining('3. Konum (');
    await tester.scrollUntilVisible(
      locHeader,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('3. Konum (BEŞİKTAŞ)'), findsOneWidget);

    // Untouched draft updates when profile district changes
    await tester.runAsync(
      () => controller.saveProfile(
        controller.profile.copyWith(defaultDistrict: 'KADIKÖY'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('3. Konum (KADIKÖY)'), findsOneWidget);

    // Touch the draft note so it is no longer untouched
    final noteField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.labelText?.startsWith('Kısa notunuz') ?? false),
    );
    await tester.scrollUntilVisible(
      noteField,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(noteField, 'Kullanıcı notu');
    await tester.pumpAndSettle();

    await tester.runAsync(
      () => controller.saveProfile(
        controller.profile.copyWith(defaultDistrict: 'ÜSKÜDAR'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      locHeader,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('3. Konum (KADIKÖY)'), findsOneWidget);
    expect(find.textContaining('3. Konum (ÜSKÜDAR)'), findsNothing);
  });

  testWidgets('S-19: changing sub-option prompts before overwriting manual text',
      (tester) async {
    final controller = await _createInitializedController(tester);
    await tester.pumpWidget(_wrapComposer(controller));
    await tester.pumpAndSettle();

    // Scroll to 112 description text field (default for sidewalk_parking_vehicle)
    final descField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          ((w.decoration?.labelText?.startsWith('112 İhbar Web Metni') ?? false) ||
              (w.decoration?.labelText?.startsWith('Belediye Açıklaması') ?? false)),
    );
    await tester.scrollUntilVisible(
      descField,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(descField.first, 'Elle yazılmış özel açıklama metni.');
    await tester.pumpAndSettle();

    // Scroll back up to Durum Detayı chips and tap the second option
    final subOptHeader = find.text('Durum Detayı (metni otomatik uyarlar):');
    await tester.scrollUntilVisible(
      subOptHeader,
      -400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(subOptHeader);
    await tester.pumpAndSettle();
    final chips = find.byType(ChoiceChip);
    await tester.tap(chips.at(1));
    await tester.pumpAndSettle();

    expect(find.text('Elle Düzenlenen Metin Değiştirilecek'), findsOneWidget);
    await tester.tap(find.text('İptal'));
    await tester.pumpAndSettle();

    // Scroll back down to verify manual text was preserved
    await tester.scrollUntilVisible(
      descField,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Elle yazılmış özel açıklama metni.'), findsOneWidget);
  });

  testWidgets('S-20: pending recovered draft is not overwritten by autosave',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemorySecureKvStore();
    final cipher = AesGcmCipher(store);
    final draftRepo = LocalDraftRepository(secureStore: store, cipher: cipher);
    final originalDraft = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      city: 'İSTANBUL',
      district: 'KADIKÖY',
      neighborhood: 'CAFERAĞA',
      userNote: 'Eski yarım kalan taslak notu',
      observedAt: DateTime.now(),
    );
    await tester.runAsync(() => draftRepo.save(originalDraft));

    final controller = await _createInitializedController(
      tester,
      secureStore: store,
      draftRepo: draftRepo,
      resetMockPrefs: false,
    );
    expect(controller.pendingRecoveredDraft, isNotNull);

    await tester.pumpWidget(_wrapComposer(controller));
    await tester.pumpAndSettle();

    // Edit note field without dismissing banner
    final noteField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.labelText?.startsWith('Kısa notunuz') ?? false),
    );
    await tester.scrollUntilVisible(
      noteField,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(noteField, 'Yeni geçici metin');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    final reloaded = await tester.runAsync(() => draftRepo.loadIfFresh());
    expect(reloaded, isNotNull);
    expect(reloaded!.draft.userNote, 'Eski yarım kalan taslak notu');
  });

  testWidgets('S-21: switching city to ANKARA exposes free-text district field',
      (tester) async {
    final controller = await _createInitializedController(tester);
    await tester.pumpWidget(_wrapComposer(controller));
    await tester.pumpAndSettle();

    final cityField = find.widgetWithText(TextField, 'İl *');
    await tester.scrollUntilVisible(
      cityField,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(SearchableOptionField), findsWidgets);

    await tester.enterText(cityField, 'ANKARA');
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('composer_district_text_field')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('composer_district_text_field')),
      'ÇANKAYA',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('3. Konum (ANKARA / ÇANKAYA)'), findsOneWidget);
  });

  testWidgets('S-28: photo thumbnail uses ResizeImage with cacheWidth 180',
      (tester) async {
    // Minimal 1x1 transparent PNG
    final pngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    final tmpDir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('yaya_s28_'),
    );
    final imgFile = File('${tmpDir!.path}${Platform.pathSeparator}test.png');
    await tester.runAsync(() => imgFile.writeAsBytes(pngBytes));

    final controller = await _createInitializedController(tester);
    List<String> incoming = const [];
    late void Function(List<String>) setIncoming;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          setIncoming = (paths) => setState(() => incoming = paths);
          return _wrapComposer(
            controller,
            incomingPhotoPaths: incoming,
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    // Switch to non-plate template so PlateVerificationDialog doesn't interrupt.
    await tester.tap(find.text('İşletme İşgali'));
    await tester.pumpAndSettle();

    setIncoming([imgFile.path]);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    final photoHeader = find.text('2. Fotoğraf & Plaka');
    await tester.scrollUntilVisible(
      photoHeader,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Fotoğrafa dokunarak plaka'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final thumbImages = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(thumbImages, isNotEmpty);
    final provider = thumbImages.first.image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, 180);

    await tester.runAsync(() => tmpDir.delete(recursive: true));
  });
}
