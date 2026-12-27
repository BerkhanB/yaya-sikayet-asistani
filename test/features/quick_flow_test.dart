import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_draft_builder.dart';
import 'package:sikayet_uygulamasi/main.dart';

/// 1x1 PNG; the fakes below decide what the "photo" contains.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

DetectedPlateBox _box(String plate, double width) => DetectedPlateBox(
      plate: plate,
      left: 1000,
      top: 2000,
      width: width,
      height: width / 4.6,
      imageWidth: 3000,
      imageHeight: 4000,
    );

class _FakePlates implements PlateRecognitionService {
  List<DetectedPlateBox> boxes;
  _FakePlates(this.boxes);

  @override
  bool get isSupported => true;

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(String p) async =>
      boxes;

  @override
  Future<List<String>> recognizePlatesFromPath(String p) async =>
      boxes.map((b) => b.plate).toList();
}

/// Offline until address lookup is allowed, like the real service.
class _FakeGeo implements GeocodingService {
  DateTime? takenAt;

  /// Dates of the next photos read, before falling back to [takenAt].
  final List<DateTime?> nextTakenAt = [];
  int gpsCalls = 0;

  ResolvedAddress _address(bool allowed, LocationSource source) => allowed
      ? ResolvedAddress(
          latitude: 41.0766,
          longitude: 29.0434,
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          neighborhood: 'BEBEK',
          street: 'ÖRNEK SOKAK',
          source: source,
        )
      : ResolvedAddress(
          latitude: 41.0766,
          longitude: 29.0434,
          city: '',
          district: '',
          source: source,
        );

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List bytes) async =>
      ExifPhotoInfo(
        takenAt: nextTakenAt.isEmpty ? takenAt : nextTakenAt.removeAt(0),
      );

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
  }) async {
    gpsCalls++;
    return _address(allowExternalService, LocationSource.gps);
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
      _address(allowExternalService, source);
}

class _FakeShare implements ShareIntakeService {
  final stream = StreamController<List<String>>.broadcast();

  @override
  bool get isSupported => true;

  @override
  Future<List<String>> getInitialSharedPhotoPaths() async => const [];

  @override
  Stream<List<String>> get sharedPhotoPathsStream => stream.stream;

  @override
  void dispose() => stream.close();
}

/// File reads and platform replies need real async steps between frames.
Future<void> _settleRealWork(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pumpAndSettle();
}

class _App {
  final AppController controller;
  final _FakeShare share;
  final _FakeGeo geo;
  final String photoPath;

  _App(this.controller, this.share, this.geo, this.photoPath);

  Future<void> sharePhoto(WidgetTester tester) async {
    share.stream.add([photoPath]);
    await _settleRealWork(tester);
  }
}

Future<_App> _start(
  WidgetTester tester, {
  List<DetectedPlateBox> boxes = const [],
  UserProfile profile = const UserProfile(allowExternalGeocoding: true),
  DateTime? takenAt,
  List<ComplaintRecord> history = const [],
  String? savedNote,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final share = _FakeShare();
  final geo = _FakeGeo()..takenAt = takenAt;
  final controller = AppController(
    secureStore: InMemorySecureKvStore(),
    plateService: _FakePlates(boxes),
    geocodingService: geo,
    shareIntakeService: share,
  );
  late Directory dir;
  await tester.runAsync(() async {
    dir = await Directory.systemTemp.createTemp('quick_flow');
    await File('${dir.path}/shared.png').writeAsBytes(_png);
    await controller.profileRepo.save(profile);
    for (final r in history) {
      await controller.historyRepo.add(r);
    }
    if (savedNote != null) {
      await controller.draftRepo.save(
        ComplaintDraft(
          templateId: 'sidewalk_parking_vehicle',
          selectedPortals: const ['ihbar_112'],
          neighborhood: 'BEBEK',
          street: 'ESKİ SOKAK',
          userNote: savedNote,
          observedAt: DateTime.now(),
        ),
      );
    }
    await controller.initialize();
  });
  addTearDown(() => dir.deleteSync(recursive: true));
  await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
  await tester.pumpAndSettle();
  return _App(controller, share, geo, '${dir.path}/shared.png');
}

Future<void> _startWithoutPhoto(WidgetTester tester) async {
  await tester.tap(find.text('Fotoğrafsız bildir'));
  await tester.pumpAndSettle();
}

const _noteLabel = 'Kısaca yazın (isteğe bağlı)';

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _reveal(WidgetTester tester, Finder target) async {
  // Start from the top: the part may be above the visible area.
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    target,
    100,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

/// Opens the editor of one part of the check screen.
Future<void> _edit(WidgetTester tester, String action) async {
  final button = find.byWidgetPredicate(
    (w) => w is Text && w.semanticsLabel == action,
  );
  await _reveal(tester, button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// The complaint exactly as it would be sent, read from its protected copy.
Future<SavedDraftEntry> _prepared(WidgetTester tester, _App app) async {
  final saved = await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    return app.controller.draftRepo.loadIfFresh();
  });
  return saved!;
}

/// Shares a parking photo and goes to the check screen.
Future<_App> _startAtCheck(WidgetTester tester, {DateTime? takenAt}) async {
  final app = await _start(
    tester,
    boxes: [_box('34 ABC 123', 900)],
    takenAt: takenAt,
  );
  await app.sharePhoto(tester);
  await tester.tap(find.text('Evet, park ihlali'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Kaldırıma'));
  await tester.pumpAndSettle();
  return app;
}

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

const _submitLabel = '112 İhbar formunu aç ve doldur';
final _justNow = DateTime.now().subtract(const Duration(minutes: 1));

void main() {
  testWidgets('shared photo with a large plate reaches the 112 button in one tap',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);

    expect(find.text('Bu araç park ihlali mi yapıyor?'), findsOneWidget);
    expect(find.text('34 ABC 123'), findsOneWidget);

    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    expect(find.text('Neye engel oluyor?'), findsWidgets);
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();

    expect(find.text('ÖRNEK SOKAK'), findsOneWidget);
    await _reveal(tester, find.text('112 İhbar Web (Emniyet)'));
    // The next tap opens the official form.
    expect(_button(tester, _submitLabel).onPressed, isNotNull);

    await _reveal(tester, find.text('Gönderilecek metni oku'));
    await tester.tap(find.text('Gönderilecek metni oku'));
    await tester.pumpAndSettle();
    expect(find.textContaining('34 ABC 123'), findsWidgets);
  });

  testWidgets('photo without a readable plate asks for the topic and never adds a plate',
      (tester) async {
    final app = await _start(
      tester,
      boxes: const [],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);

    expect(find.text('Fotoğrafta ne var?'), findsOneWidget);
    await tester.tap(find.text('Su Birikintisi / Zemin'));
    await tester.pumpAndSettle();
    expect(find.text('Plaka girilmedi'), findsNothing);
  });

  testWidgets('photo with a distant readable plate suggests parking directly',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 FAR 01', 120)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);

    expect(find.text('34 FAR 01'), findsWidgets);
    expect(find.text('Bu araç park ihlali mi yapıyor?'), findsOneWidget);
    expect(find.text('Evet, park ihlali'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Hayır, başka bir konu'),
      findsOneWidget,
    );
    await tester.tap(find.text('Hayır, başka bir konu'));
    await tester.pumpAndSettle();
    expect(find.text('Fotoğrafta ne var?'), findsOneWidget);
    await tester.tap(find.text('Su Birikintisi / Zemin'));
    await tester.pumpAndSettle();
    expect(find.text('34 FAR 01'), findsNothing);
  });

  testWidgets('parking topic chosen without a plate says that the plate is missing',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();
    expect(find.text('Plaka girilmedi'), findsOneWidget);
  });

  testWidgets('last used parking answer comes first', (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      history: [
        ComplaintRecord(
          id: 'inc_ramp',
          createdAt: DateTime(2026, 12, 20),
          templateId: 'sidewalk_parking_ramp',
          templateTitle: 'Rampa',
          category: 'hatali_park',
          description: 'Örnek',
        ),
      ],
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    final ramp = tester.getTopLeft(find.text('Engelli rampasına')).dy;
    final sidewalk = tester.getTopLeft(find.text('Kaldırıma')).dy;
    expect(ramp, lessThan(sidewalk));
    expect(find.text('En son bunu seçtiniz'), findsOneWidget);
  });

  testWidgets('undated photo: address must be confirmed before sending',
      (tester) async {
    final app = await _start(tester, boxes: [_box('34 ABC 123', 900)]);
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();

    expect(_button(tester, _submitLabel).onPressed, isNull);
    await tester.tap(find.text('Fotoğraf bu adreste çekildi'));
    await tester.pumpAndSettle();
    expect(_button(tester, _submitLabel).onPressed, isNotNull);
  });

  testWidgets('old photo without location never uses GPS or the home address',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: DateTime.now().subtract(const Duration(days: 2)),
      profile: const UserProfile(
        allowExternalGeocoding: true,
        defaultNeighborhood: 'ETİLER',
        defaultStreet: 'EV SOKAK',
      ),
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();

    expect(app.geo.gpsCalls, 0);
    expect(find.text('Adres bulunamadı'), findsOneWidget);
    expect(find.textContaining('ETİLER'), findsNothing);
    expect(find.textContaining('EV SOKAK'), findsNothing);
    expect(find.text(_submitLabel), findsNothing);

    // The missing address is typed here; the home address is not suggested.
    await tester.tap(find.text('Adresi yaz'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ETİLER'), findsNothing);
    expect(_button(tester, 'Adresi kaydet').onPressed, isNull);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BEŞİKTAŞ').last);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Mahalle *'), 'BEBEK');
    await tester.pumpAndSettle();
    await _save(tester, 'Adresi kaydet');
    expect(find.text('BEBEK'), findsOneWidget);
    expect(_button(tester, _submitLabel).onPressed, isNotNull);
  });

  testWidgets('address lookup is asked once and only then switched on',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      profile: const UserProfile(),
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();

    expect(app.controller.profile.allowExternalGeocoding, isFalse);
    await _reveal(tester, find.text('İzin ver ve adresi bul'));
    await tester.tap(find.text('İzin ver ve adresi bul'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pumpAndSettle();
    expect(app.controller.profile.allowExternalGeocoding, isTrue);
    expect(find.text('ÖRNEK SOKAK'), findsOneWidget);
  });

  testWidgets('a shared photo does not touch the unfinished complaint',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      savedNote: 'İlk aracın notu',
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await _save(tester, 'Adresi kaydet');
    expect((await _prepared(tester, app)).draft.userNote, 'İlk aracın notu');

    // Only one can be kept, so leaving says that this one will be deleted.
    await tester.binding.handlePopRoute(); // check -> parkingObstacle
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // parkingObstacle -> parkingQuestion
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bu şikayet silinsin mi?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Bu araç park ihlali mi yapıyor?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();

    expect(find.text('Devam Et'), findsOneWidget);
    final saved = await _prepared(tester, app);
    expect(saved.draft.userNote, 'İlk aracın notu');
    expect(saved.draft.street, 'ESKİ SOKAK');
  });

  testWidgets('a shared photo can be added to the unfinished complaint',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      savedNote: 'İlk aracın notu',
    );
    await app.sharePhoto(tester);
    await _reveal(tester, find.text('Yarım kalan şikayete ekle'));
    await tester.tap(find.text('Yarım kalan şikayete ekle'));
    await _settleRealWork(tester);

    expect(find.text('Kontrol edin'), findsOneWidget);
    expect(find.text('ESKİ SOKAK'), findsOneWidget);
    final saved = await _prepared(tester, app);
    expect(saved.draft.userNote, 'İlk aracın notu');
    expect(saved.draft.photoPaths, [app.photoPath]);
    // The photo's plate is not taken over without asking.
    expect(saved.draft.plateCandidates, isEmpty);
  });

  testWidgets('a second complaint opened on top never replaces the first one',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BİRİNCİ SOKAK');
    await _save(tester, 'Adresi kaydet');

    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelli rampasına'));
    await tester.pumpAndSettle();
    final saved = (await _prepared(tester, app)).draft;
    expect(saved.templateId, 'sidewalk_parking_vehicle');
    expect(saved.street, 'BİRİNCİ SOKAK');
  });

  testWidgets('complaint without a photo: topic from the note, then the check screen',
      (tester) async {
    final app = await _start(tester);
    await _startWithoutPhoto(tester);
    expect(find.text('Sorun nedir?'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, _noteLabel),
      'Yağmurda su birikintisi oluyor',
    );
    await tester.pumpAndSettle();
    // The matching topic comes first.
    expect(
      tester.widget<ListTile>(find.byType(ListTile).first).title,
      isA<Text>().having((t) => t.data, 'title', 'Su Birikintisi / Zemin'),
    );
    await tester.tap(find.text('Su Birikintisi / Zemin'));
    await tester.pumpAndSettle();

    // The user may be reporting from home: the phone's place needs a yes.
    expect(find.text('Sorun bu adreste'), findsOneWidget);
    final next = find.byType(FilledButton).last;
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await _reveal(tester, find.text('Sorun bu adreste'));
    await tester.tap(find.text('Sorun bu adreste'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);

    final draft = (await _prepared(tester, app)).draft;
    expect(draft.photoPaths, isEmpty);
    expect(draft.selectedPortals, ['besiktas_bel']);
    expect(
      draft.renderedDescription,
      contains('Ek Açıklama: Yağmurda su birikintisi oluyor'),
    );
  });

  testWidgets('without a photo the home address is never suggested',
      (tester) async {
    await _start(
      tester,
      profile: const UserProfile(
        defaultDistrict: 'KADIKÖY',
        defaultNeighborhood: 'ETİLER',
        defaultStreet: 'EV SOKAK',
      ),
    );
    await _startWithoutPhoto(tester);
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adresi yaz'));
    await tester.pumpAndSettle();
    for (final home in ['KADIKÖY', 'ETİLER', 'EV SOKAK']) {
      expect(find.text(home), findsNothing);
    }
  });

  testWidgets('plates and the car are entered by hand without a photo',
      (tester) async {
    final app = await _start(tester);
    await _startWithoutPhoto(tester);
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();

    await _edit(tester, 'Plaka ekle');
    await tester.enterText(find.byType(TextField), '34abc123');
    await tester.tap(find.text('Ekle').last);
    await tester.pumpAndSettle();
    expect(find.text('34 ABC 123'), findsOneWidget);

    await _reveal(tester, find.text('Başka plaka ekle'));
    await tester.tap(find.text('Başka plaka ekle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '06 XY 456');
    await tester.tap(find.text('Ekle').last);
    await tester.pumpAndSettle();

    await _reveal(tester, find.text('Marka / renk ekle'));
    await tester.tap(find.text('Marka / renk ekle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Beyaz Renault');
    await _save(tester, 'Kaydet');

    final draft = (await _prepared(tester, app)).draft;
    expect(draft.detectedPlates, ['34 ABC 123', '06 XY 456']);
    final text = draft.descriptionForPortal('ihbar_112');
    expect(text, contains('34 ABC 123, 06 XY 456 plakalı Beyaz Renault araç'));
  });

  testWidgets('each related open record can be left out of the text',
      (tester) async {
    ComplaintRecord open(String id, String tracking) => ComplaintRecord(
          id: id,
          createdAt: DateTime(2026, 12, 20),
          templateId: 'water_pooling_road_repair',
          templateTitle: 'Su Birikintisi',
          category: 'altyapi',
          description: 'Örnek',
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          neighborhood: 'BEBEK',
          street: 'ÖRNEK SOKAK',
          latitude: 41.0766,
          longitude: 29.0434,
          submissions: [
            PortalSubmission(
              portalId: 'besiktas_bel',
              submittedAt: DateTime(2026, 12, 20),
              submittedDescription: 'Örnek',
              trackingNumber: tracking,
            ),
          ],
        );
    final app = await _start(
      tester,
      takenAt: _justNow,
      history: [open('a', 'TAKIP-A'), open('b', 'TAKIP-B')],
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Su Birikintisi / Zemin'));
    await tester.pumpAndSettle();
    var text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, contains('TAKIP-A'));
    expect(text, contains('TAKIP-B'));

    await _reveal(tester, find.textContaining('Takip: TAKIP-A'));
    await tester.tap(find.textContaining('Takip: TAKIP-A'));
    await tester.pumpAndSettle();
    text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, isNot(contains('TAKIP-A')));
    expect(text, contains('TAKIP-B'));
  });

  testWidgets('S-06: the first dated photo sets the time and later ones do not',
      (tester) async {
    final app = await _start(tester);
    final first = DateTime(2026, 12, 26, 14, 15);
    app.geo.nextTakenAt.addAll([first, DateTime(2025, 1, 10, 8, 30)]);
    final second = '${app.photoPath}.second.png';
    await tester.runAsync(() => File(second).writeAsBytes(_png));
    app.share.stream.add([app.photoPath, second]);
    await _settleRealWork(tester);
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();
    expect(find.text('26.12.2026 14:15'), findsOneWidget);
    expect((await _prepared(tester, app)).draft.observedAt, first);
  });

  testWidgets('S-28: photo thumbnails are decoded small', (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    final thumbnail = tester.widget<Image>(find.byType(Image)).image;
    // Three times the 80 px thumbnail, not the camera's full resolution.
    expect(thumbnail, isA<ResizeImage>().having((r) => r.height, 'height', 240));
  });

  testWidgets('S-04, S-19: smaller changes also ask before replacing own text',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    const mine =
        'Kendi yazdığım metin: 34 ABC 123 plakalı araç kaldırımı tamamen kapatıyor.';
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField), mine);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');

    await _reveal(tester, find.byType(ChoiceChip).at(1));
    await tester.tap(find.byType(ChoiceChip).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Benim metnim kalsın'));
    await tester.pumpAndSettle();

    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Kapı No'), '42');
    await _save(tester, 'Adresi kaydet');
    if (find.text('Benim metnim kalsın').evaluate().isNotEmpty) {
      await tester.tap(find.text('Benim metnim kalsın'));
      await tester.pumpAndSettle();
    }
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.descriptionForPortal('ihbar_112'), mine);
    expect(draft.doorNo, '42');
  });

  testWidgets('the whole topic can be changed without leaving the check screen',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Konuyu değiştir');
    await tester.scrollUntilVisible(find.text('Su Birikintisi / Zemin'), 200);
    await tester.tap(find.text('Su Birikintisi / Zemin'));
    await tester.pumpAndSettle();

    expect(find.text('Kontrol edin'), findsOneWidget);
    expect(find.text('Su Birikintisi / Zemin'), findsOneWidget);
    // The institution follows the topic, and a car's plate is not about water.
    expect(find.text(_submitLabel), findsNothing);
    var draft = (await _prepared(tester, app)).draft;
    expect(draft.selectedPortals, ['besiktas_bel']);
    expect(draft.detectedPlates, isEmpty);
    expect(draft.renderedDescription, isNot(contains('34 ABC 123')));
    expect(draft.neighborhood, 'BEBEK');

    // Changing back brings the plate back.
    await _edit(tester, 'Konuyu değiştir');
    await tester.scrollUntilVisible(find.text('Kaldırıma Park'), -200);
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();
    draft = (await _prepared(tester, app)).draft;
    expect(draft.selectedPortals, ['ihbar_112']);
    expect(draft.detectedPlates, ['34 ABC 123']);
  });

  testWidgets('only the address changes in the address editor', (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'DENEME CADDESİ');
    await tester.enterText(_field('Kapı No'), '7');
    await _save(tester, 'Adresi kaydet');

    expect(find.text('Kontrol edin'), findsOneWidget);
    expect(find.text('DENEME CADDESİ No: 7'), findsOneWidget);
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.neighborhood, 'BEBEK');
    expect(draft.detectedPlates, ['34 ABC 123']);
    // Taken here a minute ago: the measured point still holds.
    expect(draft.latitude, 41.0766);
  });

  testWidgets('moving an undated photo to another street drops the phone location',
      (tester) async {
    final app = await _startAtCheck(tester);
    expect(_button(tester, _submitLabel).onPressed, isNull);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await _save(tester, 'Adresi kaydet');

    final draft = (await _prepared(tester, app)).draft;
    expect(draft.street, 'BAŞKA SOKAK');
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
    // The user has just written the address, so it is not asked again.
    expect(find.text('Fotoğraf bu adreste çekildi'), findsNothing);
    expect(_button(tester, _submitLabel).onPressed, isNotNull);
  });

  testWidgets('leaving the address editor without saving changes nothing',
      (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('ÖRNEK SOKAK'), findsOneWidget);
  });

  testWidgets('institutions are added and removed on their own', (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Kurumu değiştir');
    expect(find.textContaining('hatalı park cezası kesmez'), findsNothing);
    await tester.tap(find.textContaining('Beşiktaş Belediyesi').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('hatalı park cezası kesmez'), findsOneWidget);
    await _save(tester, 'Kurumu kaydet');
    expect(
      (await _prepared(tester, app)).draft.selectedPortals,
      ['ihbar_112', 'besiktas_bel'],
    );

    await _edit(tester, 'Kurumu değiştir');
    await tester.tap(find.text('112 İhbar Web (Emniyet)'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Beşiktaş Belediyesi').first);
    await tester.pumpAndSettle();
    // A complaint always needs somewhere to go.
    expect(_button(tester, 'Kurumu kaydet').onPressed, isNull);
  });

  testWidgets('a rewritten text is kept until the user agrees to renew it',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    const mine =
        'Kendi yazdığım metin: 34 ABC 123 plakalı araç kaldırımı tamamen kapatıyor.';
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField), 'kısa');
    await tester.pumpAndSettle();
    expect(_button(tester, 'Metni kaydet').onPressed, isNull);
    await tester.enterText(find.byType(TextField), mine);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    var saved = await _prepared(tester, app);
    expect(saved.draft.descriptionForPortal('ihbar_112'), mine);
    expect(saved.manual112Edited, isTrue);

    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Rampa Önü Park'));
    await tester.pumpAndSettle();
    expect(find.text('Metin de yenilensin mi?'), findsOneWidget);
    await tester.tap(find.text('Benim metnim kalsın'));
    await tester.pumpAndSettle();
    saved = await _prepared(tester, app);
    expect(saved.draft.descriptionForPortal('ihbar_112'), mine);

    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Kaldırıma Park'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Metni yenile'));
    await tester.pumpAndSettle();
    saved = await _prepared(tester, app);
    expect(saved.draft.descriptionForPortal('ihbar_112'), isNot(mine));
    expect(saved.draft.descriptionForPortal('ihbar_112'), contains('34 ABC 123'));
    expect(saved.manual112Edited, isFalse);
  });

  testWidgets('the time can be changed on its own', (tester) async {
    final taken = DateTime.now().subtract(const Duration(hours: 1));
    final app = await _startAtCheck(tester, takenAt: taken);
    await _edit(tester, 'Zamanı değiştir');
    final other = taken.day == 15 ? 14 : 15;
    // The month before is always in the past and always has both days.
    await tester.tap(find.byTooltip('Önceki ay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('$other'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    final draft = (await _prepared(tester, app)).draft;
    expect(
      draft.observedAt,
      DateTime(taken.year, taken.month - 1, other, taken.hour, taken.minute),
    );
    expect(draft.neighborhood, 'BEBEK');
  });

  testWidgets('removing a photo also removes the plate read from it',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    final second = '${app.photoPath}.second.png';
    await tester.runAsync(() => File(second).writeAsBytes(_png));
    app.share.stream.add([app.photoPath, second]);
    await _settleRealWork(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();
    final source = (await _prepared(tester, app))
        .draft
        .plateCandidates
        .single
        .sourcePhotoPath;
    expect(find.byTooltip('Fotoğrafı çıkar'), findsNWidgets(2));
    await tester.tap(
      source == app.photoPath
          ? find.byTooltip('Fotoğrafı çıkar').first
          : find.byTooltip('Fotoğrafı çıkar').last,
    );
    await _settleRealWork(tester);
    expect(find.text('Plaka girilmedi'), findsOneWidget);
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.photoPaths, hasLength(1));
    expect(draft.plateCandidates, isEmpty);
    // Going back must not show the car from the removed photo.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('part editors fit a small phone with large text', (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    // A layout overflow fails the test on its own.
    for (final action in [
      'Konuyu değiştir',
      'Adresi değiştir',
      'Kurumu değiştir',
      'Metni değiştir',
    ]) {
      await _edit(tester, action);
      expect(find.text('Kontrol edin'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(find.text('Kontrol edin'), findsOneWidget);
  });

  testWidgets('prepared complaint survives if Android closes the app',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return app.controller.draftRepo.loadIfFresh();
    });
    expect(saved?.draft.detectedPlates, ['34 ABC 123']);
    expect(saved?.draft.neighborhood, 'BEBEK');
  });

  testWidgets('photo button opens the camera screen with a gallery way out',
      (tester) async {
    await _start(tester);
    await tester.tap(find.byTooltip('Fotoğraf çekerek bildir'));
    await _settleRealWork(tester);
    // No camera exists in tests, so the screen must offer the gallery.
    expect(find.textContaining('Kamera açılamadı'), findsOneWidget);
    expect(find.text('Galeriden seç'), findsOneWidget);
  });

  testWidgets('start screen offers the camera first', (tester) async {
    await _start(tester);
    expect(find.text('Sorunun fotoğrafını çekin'), findsOneWidget);
    expect(find.byTooltip('Fotoğraf çekerek bildir'), findsOneWidget);
    expect(find.text('Fotoğrafsız bildir'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a complaint kept on leaving comes back exactly as it was',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'YENİ SOKAK');
    await _save(tester, 'Adresi kaydet');
    await _reveal(tester, find.text('Not ekle'));
    await tester.tap(find.text('Not ekle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Her sabah aynı yerde');
    await _save(tester, 'Kaydet');
    const mine =
        'Kendi yazdığım metin: 34 ABC 123 plakalı araç kaldırımı tamamen kapatıyor.';
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField), mine);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    final before = await _prepared(tester, app);

    await tester.binding.handlePopRoute(); // back to obstacle question
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // back to parking yes/no question
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sakla'));
    await tester.pumpAndSettle();
    expect(find.text('Sorunun fotoğrafını çekin'), findsOneWidget);

    await tester.tap(find.text('Devam Et'));
    await _settleRealWork(tester);
    expect(find.text('Kontrol edin'), findsOneWidget);
    final after = await _prepared(tester, app);
    expect(after.draft.toJson(), before.draft.toJson());
    expect(after.manual112Edited, isTrue);
    expect(after.draft.descriptionForPortal('ihbar_112'), mine);
  });

  testWidgets('a complaint deleted on leaving is gone', (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await tester.binding.handlePopRoute(); // check -> parkingObstacle
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // parkingObstacle -> parkingQuestion
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(find.text('Devam Et'), findsNothing);
    final saved = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      return app.controller.draftRepo.loadIfFresh();
    });
    expect(saved, isNull);
  });

  testWidgets('profile opened from history goes back to history',
      (tester) async {
    await _start(tester);
    await tester.tap(find.text('Geçmiş'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Şikayet Geçmişi'), findsOneWidget);
  });

  testWidgets('a complaint saved before closing continues from the start screen',
      (tester) async {
    await _start(tester, savedNote: 'Kapanmadan önceki not');
    await tester.tap(find.text('Devam Et'));
    await _settleRealWork(tester);
    expect(find.text('Kontrol edin'), findsOneWidget);
    expect(find.text('Kapanmadan önceki not'), findsOneWidget);
    expect(find.text('ESKİ SOKAK'), findsOneWidget);
  });

  testWidgets('a saved complaint can be cleared from the start screen',
      (tester) async {
    final app = await _start(tester, savedNote: 'Silinecek not');
    await tester.tap(find.text('Temizle'));
    await _settleRealWork(tester);
    expect(find.text('Devam Et'), findsNothing);
    expect(find.text('Fotoğrafsız bildir'), findsOneWidget);
    final saved = await tester.runAsync(app.controller.draftRepo.loadIfFresh);
    expect(saved, isNull);
  });

  testWidgets('start screen fits a small phone with large text',
      (tester) async {
    await _start(tester, savedNote: 'Not');
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    // A layout overflow fails the test on its own.
    await tester.scrollUntilVisible(
      find.text('Fotoğrafsız bildir'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await _startWithoutPhoto(tester);
    expect(find.text('Sorun nedir?'), findsOneWidget);
  });

  testWidgets('quick screens fit a small phone with large text', (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900), _box('34 XYZ 45', 500)],
    );
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    // A layout overflow fails the test on its own.
    await app.sharePhoto(tester);
    await tester.scrollUntilVisible(
      find.text('Evet, park ihlali'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Evet, park ihlali'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Kaldırıma'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('Kaldırıma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma'));
    await tester.pumpAndSettle();
    expect(find.text('Kontrol edin'), findsOneWidget);
    expect(find.textContaining('formunu aç ve doldur'), findsOneWidget);
  });

  test('builder leaves an unknown location empty and picks no institution',
      () async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      shareIntakeService: _FakeShare(),
    );
    await controller.initialize();
    final draft = QuickDraftBuilder.build(
      controller: controller,
      template: controller.templateById('sidewalk_parking_vehicle')!,
      subOptionId: 'on_sidewalk',
      photoPaths: const ['a.jpg'],
      observedAt: DateTime(2026, 12, 27, 18, 43),
      plates: const [
        PlateCandidate(
          plate: '34 ABC 123',
          sourcePhotoPath: 'a.jpg',
          isVerified: true,
        ),
      ],
    );
    expect(draft.city, '');
    expect(draft.district, '');
    expect(draft.neighborhood, '');
    expect(draft.selectedPortals, isEmpty);
    expect(draft.detectedPlates, ['34 ABC 123']);
  });
}
