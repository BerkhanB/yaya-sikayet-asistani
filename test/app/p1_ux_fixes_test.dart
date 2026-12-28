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
import 'package:sikayet_uygulamasi/features/quick/quick_address_editor.dart';
import 'package:sikayet_uygulamasi/features/shared/searchable_option_field.dart';

class _FakeGeocodingService implements GeocodingService {
  ResolvedAddress? nextGps;
  int gpsCalls = 0;

  @override
  Future<List<ResolvedAddress>> searchPlaces(String query) async => const [];

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes) async =>
      const ExifPhotoInfo();

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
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
    bool usePhoneService = false,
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

Widget _addressEditor(AppController controller) => MaterialApp(
      home: QuickAddressEditor(
        controller: controller,
        initial: null,
        coordinatesAreUncertain: false,
      ),
    );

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
    await tester.pumpWidget(_addressEditor(controller));
    await tester.pumpAndSettle();

    // Tap GPS Bul to populate coordinates + address
    final gpsBtn = find.text('Konumumu bul');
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

  testWidgets('S-21: switching city to ANKARA exposes free-text district field',
      (tester) async {
    final controller = await _createInitializedController(tester);
    await tester.pumpWidget(_addressEditor(controller));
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
      find.byKey(const ValueKey('address_district_text_field')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('address_district_text_field')),
      'ÇANKAYA',
    );
    await tester.pumpAndSettle();
    expect(find.text('ÇANKAYA'), findsOneWidget);
  });

}
