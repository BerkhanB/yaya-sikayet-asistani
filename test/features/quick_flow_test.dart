import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/app/app_icon_settings.dart';
import 'package:sikayet_uygulamasi/app/theme_settings.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_draft_builder.dart';
import 'package:sikayet_uygulamasi/features/shared/app_widgets.dart';
import 'package:sikayet_uygulamasi/main.dart';
import 'package:sikayet_uygulamasi/portals/portal_security_guard.dart';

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

  /// Holds the answer back, like a slow phone.
  Completer<void>? gate;
  final List<String> readPaths = [];
  _FakePlates(this.boxes);

  @override
  bool get isSupported => true;

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(String p) async {
    readPaths.add(p);
    await gate?.future;
    return boxes;
  }

  @override
  Future<List<String>> recognizePlatesFromPath(String p) async =>
      boxes.map((b) => b.plate).toList();
}

/// Offline until address lookup is allowed, like the real service.
class _FakeGeo implements GeocodingService {
  DateTime? takenAt;
  String street = 'ÖRNEK SOKAK';

  /// Dates of the next photos read, before falling back to [takenAt].
  final List<DateTime?> nextTakenAt = [];
  int gpsCalls = 0;

  /// The phone gives no position, e.g. without permission.
  bool hasGps = true;

  ResolvedAddress _address(bool allowed, LocationSource source) => allowed
      ? ResolvedAddress(
          latitude: 41.0766,
          longitude: 29.0434,
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          neighborhood: 'BEBEK',
          street: street,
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
  Future<List<ResolvedAddress>> searchPlaces(String query) async => const [];

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List bytes) async =>
      ExifPhotoInfo(
        takenAt: nextTakenAt.isEmpty ? takenAt : nextTakenAt.removeAt(0),
      );

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async {
    gpsCalls++;
    if (!hasGps) return null;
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
    bool usePhoneService = false,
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
  final _FakePlates plates;
  final String photoPath;

  _App(this.controller, this.share, this.geo, this.plates, this.photoPath);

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
  Completer<void>? readingGate,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final share = _FakeShare();
  final geo = _FakeGeo()..takenAt = takenAt;
  final plates = _FakePlates(boxes)..gate = readingGate;
  final controller = AppController(
    secureStore: InMemorySecureKvStore(),
    plateService: plates,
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
  return _App(controller, share, geo, plates, '${dir.path}/shared.png');
}

Future<void> _startWithoutPhoto(WidgetTester tester) async {
  await tester.tap(find.text('Fotoğrafsız bildir'));
  await tester.pumpAndSettle();
}

const _searchLabel = 'Ara veya sorunu kısaca yazın';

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

Finder _change(String action) => find.byWidgetPredicate(
      (w) => w is Text && w.semanticsLabel == action,
    );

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

/// Goes from the photo to the car, its plate and its place.
Future<void> _openParking(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Hatalı Park'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Hatalı Park'));
  await tester.pumpAndSettle();
}

/// "Bad parking", and the plate was read correctly.
Future<void> _confirmParking(WidgetTester tester) async {
  await _openParking(tester);
  await tester.ensureVisible(find.text('Doğru'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Doğru'));
  await tester.pumpAndSettle();
}

Future<void> _tapPlace(WidgetTester tester, String place) async {
  await tester.ensureVisible(find.text(place));
  await tester.pumpAndSettle();
  await tester.tap(find.text(place));
  await tester.pumpAndSettle();
}

/// Chooses a topic for a photo from the list of all topics.
Future<void> _chooseTopic(WidgetTester tester, String topic) async {
  await tester.ensureVisible(find.text('Tüm konuları göster'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tüm konuları göster'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(topic));
  await tester.pumpAndSettle();
}

/// Finds a topic that lies in a closed category.
Future<void> _chooseTopicByName(WidgetTester tester, String topic) async {
  await tester.ensureVisible(find.text('Tüm konuları göster'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tüm konuları göster'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, topic);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, topic).first);
  await tester.pumpAndSettle();
}

/// Opens a part that is closed until it is wanted.
Future<void> _unfold(WidgetTester tester, String button) async {
  await _reveal(tester, find.text(button));
  await tester.tap(find.text(button));
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester, String page) async {
  await tester.tap(find.byTooltip('Ayarlar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(page));
  await tester.pumpAndSettle();
}

/// Shares a parking photo and goes to the check screen.
Future<_App> _startAtCheck(
  WidgetTester tester, {
  DateTime? takenAt,
  UserProfile profile = const UserProfile(allowExternalGeocoding: true),
}) async {
  final app = await _start(
    tester,
    profile: profile,
    boxes: [_box('34 ABC 123', 900)],
    takenAt: takenAt,
  );
  await app.sharePhoto(tester);
  await _confirmParking(tester);
  await _tapPlace(tester, 'Kaldırıma');
  return app;
}

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

/// What has a frame around it, or null.
Widget? _markedAnswer(WidgetTester tester) => tester
    .widgetList<MarkedAnswer>(find.byType(MarkedAnswer))
    .where((m) => m.isMarked)
    .firstOrNull
    ?.child;

const _submitLabel = '112 İhbar formunu aç ve doldur';

/// The same button while something still waits for the user.
const _missingLabel = 'Eksik bilgileri kontrol et';

/// Everything the official forms ask for; made up.
const _fullProfile = UserProfile(
  allowExternalGeocoding: true,
  firstName: 'Deniz',
  lastName: 'Yılmaz',
  identityNumber: '10000000146',
  birthDay: '15',
  birthMonth: 'Mart',
  birthYear: '1992',
  phoneNumber: '5321234567',
  email: 'deniz@example.com',
);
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

    // A readable plate only suggests the topic; every other one is there too.
    expect(find.text('Önerilen konu'), findsOneWidget);
    expect(find.text('Plaka tespit edildi'), findsOneWidget);
    expect(find.text('Kaldırım İşgali'), findsOneWidget);
    expect(find.text('34 ABC 123'), findsNothing);

    await _openParking(tester);
    expect(find.text('Tespit edilen plaka'), findsOneWidget);
    expect(find.text('34 ABC 123'), findsOneWidget);
    await tester.ensureVisible(find.text('Doğru'));
    await tester.tap(find.text('Doğru'));
    await tester.pumpAndSettle();
    expect(find.text('Doğrulandı'), findsOneWidget);
    expect(find.text('Araç nereye park etmiş?'), findsOneWidget);
    await _tapPlace(tester, 'Kaldırıma');

    expect(find.text('ÖRNEK SOKAK'), findsOneWidget);
    await _reveal(tester, find.text('112 İhbar Web (Emniyet)'));
    // The next tap opens the official form.
    expect(_button(tester, _submitLabel).onPressed, isNotNull);

    await _unfold(tester, 'Metni oku');
    expect(find.textContaining('34 ABC 123 plakalı'), findsOneWidget);
  });

  testWidgets('photo without a readable plate asks for the topic and never adds a plate',
      (tester) async {
    final app = await _start(
      tester,
      boxes: const [],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);

    // No plate is nothing to warn about.
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
    expect(find.text('Önerilen konu'), findsNothing);
    expect(find.textContaining('tespit edil'), findsNothing);
    await _chooseTopic(tester, 'Su birikintisi, bozuk kaldırım');
    expect(find.textContaining('Plaka'), findsNothing);
  });

  testWidgets('photo with a distant readable plate suggests parking directly',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 FAR 01', 120)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);

    expect(find.text('Önerilen konu'), findsOneWidget);
    await _chooseTopic(tester, 'Su birikintisi, bozuk kaldırım');
    expect(find.text('34 FAR 01'), findsNothing);
    expect(find.textContaining('Plaka'), findsNothing);
  });

  // Was shown in the error colour; a missing plate is optional.
  testWidgets('parking topic chosen without a plate only offers to add one',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await _chooseTopic(tester, 'Kaldırıma park');
    // Which kind it is changes the text, so the user says it.
    await _tapPlace(tester, 'Kaldırım üzerinde');
    expect(find.text('Plaka eklenmedi'), findsOneWidget);
    expect(_change('Plaka ekle'), findsOneWidget);
    expect(_button(tester, _submitLabel).onPressed, isNotNull);
  });

  testWidgets('the topic is chosen while the photo is still being read',
      (tester) async {
    final gate = Completer<void>();
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      readingGate: gate,
    );
    // Letters of the test font are about twice as wide as on a phone.
    tester.view.physicalSize = const Size(700, 892);
    await app.sharePhoto(tester);
    expect(find.text('Plaka aranıyor…'), findsOneWidget);
    // Nothing is suggested before the photo was read to its end.
    expect(find.text('Önerilen konu'), findsNothing);
    expect(_markedAnswer(tester), isNull);
    final before = tester.getRect(find.text('Kaldırım İşgali'));
    gate.complete();
    await _settleRealWork(tester);
    // Nothing moves away under the finger when the plate is found.
    expect(find.text('Önerilen konu'), findsOneWidget);
    expect(_markedAnswer(tester), isA<ChoiceTile>());
    expect(tester.getRect(find.text('Kaldırım İşgali')), before);
  });

  testWidgets('frequent topics look like the others and come after parking',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    final tiles = tester.widgetList<ChoiceTile>(find.byType(ChoiceTile));
    expect(tiles.first.title, 'Hatalı Park');
    final frequent = tiles.skip(1).take(3);
    expect(frequent.map((t) => t.subtitle).toSet(), {'Sık kullanılan'});
    // Parking has its own answer at the top.
    expect(frequent.map((t) => t.title), isNot(contains('Kaldırıma park')));
    expect(tiles.skip(4).map((t) => t.title), [
      'Kaldırım İşgali',
      'Yaya Altyapısı & Güvenlik',
      'Temizlik, Bitki & Aydınlatma',
    ]);
    expect(find.byType(ActionChip), findsNothing);

    // One tap chooses the topic itself.
    final title = find.text(frequent.first.title);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    // As the topic and above the summary.
    expect(title, findsWidgets);
  });

  testWidgets('a plate found after the topic was chosen waits for a yes',
      (tester) async {
    final gate = Completer<void>();
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      readingGate: gate,
    );
    await app.sharePhoto(tester);
    await tester.tap(find.text('Hatalı Park'));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Kaldırıma'));
    await tester.tap(find.text('Kaldırıma'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Plaka aranıyor…'), findsOneWidget);
    gate.complete();
    await _settleRealWork(tester);

    expect(find.text('Plakayı kontrol edin'), findsOneWidget);
    var draft = (await _prepared(tester, app)).draft;
    expect(draft.detectedPlates, isEmpty);
    expect(
      draft.descriptionForPortal('ihbar_112'),
      isNot(contains('34 ABC 123')),
    );
    await _reveal(tester, find.text('Doğru'));
    await _save(tester, 'Doğru');
    draft = (await _prepared(tester, app)).draft;
    expect(draft.descriptionForPortal('ihbar_112'), contains('34 ABC 123'));
  });

  testWidgets('the plate is asked before the page goes on to the address',
      (tester) async {
    final app = await _start(tester, boxes: [_box('34 ABC 123', 900)]);
    await app.sharePhoto(tester);
    await _openParking(tester);
    await _tapPlace(tester, 'Kaldırıma');
    final button = tester.getRect(find.text(_missingLabel));
    expect(tester.getRect(find.text('Plakayı kontrol edin')).top, greaterThan(56));
    expect(tester.getRect(find.text('Doğru')).bottom, lessThan(button.top));
    await _save(tester, 'Doğru');
    expect(tester.getRect(find.text('Adres doğru')).bottom, lessThan(button.top));
    expect(tester.getRect(find.text('Adresi kontrol edin')).top, greaterThan(56));
  });

  testWidgets('photos are not searched for plates when no car is meant',
      (tester) async {
    final gate = Completer<void>();
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
      readingGate: gate,
    );
    final second = '${app.photoPath}.second.png';
    await tester.runAsync(() => File(second).writeAsBytes(_png));
    app.share.stream.add([app.photoPath, second]);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.ensureVisible(find.text('Tüm konuları göster'));
    await tester.tap(find.text('Tüm konuları göster'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Su birikintisi, bozuk kaldırım'));
    await tester.pump(const Duration(seconds: 1));
    gate.complete();
    await _settleRealWork(tester);
    expect(app.plates.readPaths, [app.photoPath]);
    expect(find.textContaining('Plaka'), findsNothing);

    // A car after all: now the other photo is read, too.
    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Kaldırıma park').first);
    await _settleRealWork(tester);
    expect(app.plates.readPaths, [app.photoPath, second]);
    expect(find.text('Plakayı kontrol edin'), findsOneWidget);
  });

  for (final (topic, detail, portal, inText) in const [
    (
      'Sabit pano veya direk engeli',
      'Reklam panosu / raket / büfe',
      'besiktas_bel',
      'reklam panosu',
    ),
    (
      'Alçak tente, tabela veya klima',
      'Alçak tente / sarkık tabela',
      'besiktas_bel',
      'tente',
    ),
    (
      'Yaya ışığı arızası',
      'Yaya yeşil süresi çok kısa',
      'ibb_whatsapp',
      'süresinin uzatılmasını',
    ),
  ]) {
    testWidgets('"$topic" never deals with a plate in the photo',
        (tester) async {
      final gate = Completer<void>();
      final app = await _start(
        tester,
        boxes: [_box('34 ABC 123', 900)],
        takenAt: _justNow,
        readingGate: gate,
      );
      final second = '${app.photoPath}.second.png';
      await tester.runAsync(() => File(second).writeAsBytes(_png));
      app.share.stream.add([app.photoPath, second]);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.ensureVisible(find.text('Tüm konuları göster'));
      await tester.tap(find.text('Tüm konuları göster'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextField).last, topic);
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.widgetWithText(ListTile, topic));
      await tester.tap(find.widgetWithText(ListTile, topic));
      await tester.pump(const Duration(seconds: 1));
      gate.complete();
      await _settleRealWork(tester);

      // Only the reading that ran before the topic was known.
      expect(app.plates.readPaths, [app.photoPath]);
      expect(find.textContaining('Plaka'), findsNothing);
      await _tapPlace(tester, detail);
      expect(find.textContaining('Plaka'), findsNothing);
      final draft = (await _prepared(tester, app)).draft;
      expect(draft.plateCandidates, isEmpty);
      expect(draft.detectedPlates, isEmpty);
      expect(draft.selectedPortals, [portal]);
      expect(draft.renderedDescription, contains(inText));
      expect(draft.renderedDescription, isNot(contains('34 ABC 123')));
    });
  }

  testWidgets('a photo without a topic is kept and continued', (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _save(tester, 'Sakla');
    await _settleRealWork(tester);
    expect(find.text('Konu henüz seçilmedi'), findsOneWidget);

    await tester.ensureVisible(find.text('Devam et'));
    await tester.tap(find.text('Devam et'));
    await _settleRealWork(tester);
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
    await _chooseTopic(tester, 'Su birikintisi, bozuk kaldırım');
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.templateId, 'water_pooling_road_repair');
    expect(draft.photoPaths, [app.photoPath]);
    expect(draft.street, 'ÖRNEK SOKAK');
  });

  testWidgets('a photo survives if Android closes the app before a topic',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    final saved = await _prepared(tester, app);
    expect(saved.draft.templateId, '');
    expect(saved.draft.photoPaths, [app.photoPath]);
  });

  testWidgets('a frequent topic starts from the first screen', (tester) async {
    final app = await _start(tester);
    await tester.ensureVisible(find.text('Kaldırıma park'));
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    // Which kind it is was not asked yet, so the answers are open.
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(find.text('Fotoğraf eklenmedi'), findsOneWidget);
    await tester.ensureVisible(find.text('Yaya yolunda'));
    await tester.tap(find.text('Yaya yolunda'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(
      (await _prepared(tester, app)).draft.templateId,
      'sidewalk_parking_vehicle',
    );
  });

  testWidgets('other parking problems reach the official text',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await _openParking(tester);
    expect(find.text('Plaka tespit edilemedi.'), findsOneWidget);
    await _tapPlace(tester, 'Diğer park ihlalleri');
    await _tapPlace(tester, 'Kavşak / köşe dönüşünde');
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.templateId, 'sidewalk_parking_crosswalk');
    expect(
      draft.descriptionForPortal('ihbar_112').toLowerCase(),
      contains('kavşa'),
    );
  });

  testWidgets('topics are searched by name; a short search is no note',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await tester.ensureVisible(find.text('Tüm konuları göster'));
    await tester.tap(find.text('Tüm konuları göster'));
    await tester.pumpAndSettle();
    await tester.enterText(_field(_searchLabel), 'duba');
    await tester.pumpAndSettle();
    expect(find.text('Yazdığım başvuru metnine de eklensin'), findsNothing);
    await tester.tap(find.text('Kaldırıma duba talebi'));
    await tester.pumpAndSettle();
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.templateId, 'sidewalk_bollard_request');
    expect(draft.userNote, isEmpty);
  });

  testWidgets('a described problem stays out of the text when not wanted',
      (tester) async {
    final app = await _start(tester);
    await _startWithoutPhoto(tester);
    await tester.enterText(_field(_searchLabel), 'kaldırımda su birikintisi var');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yazdığım başvuru metnine de eklensin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Su birikintisi, bozuk kaldırım'));
    await tester.pumpAndSettle();
    expect((await _prepared(tester, app)).draft.userNote, isEmpty);
  });

  testWidgets('the review says that nothing has been sent yet',
      (tester) async {
    await _startAtCheck(tester, profile: _fullProfile);
    final ready = find.text('Hazır, henüz gönderilmedi');
    // The address still needs an answer, and that is said before any tap.
    expect(ready, findsNothing);
    expect(find.text('Eksik: Olay konumu'), findsOneWidget);
    expect(find.text(_submitLabel), findsNothing);
    await _save(tester, 'Adres doğru');
    expect(ready, findsOneWidget);
    // Then the way to the button is shown in its place.
    await tester.ensureVisible(find.text('Metin uygun'));
    await _save(tester, 'Metin uygun');
    expect(ready, findsNothing);
    expect(find.text('Metin tamam, sıradaki adım'), findsOneWidget);
  });

  testWidgets('a detail that changes the text is never chosen for the user',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await _chooseTopic(tester, 'Kaldırıma park');
    ChoiceChip chip(String label) =>
        tester.widget(find.widgetWithText(ChoiceChip, label));
    expect(chip('Kaldırım üzerinde').selected, isFalse);
    // No text yet: it would describe something nobody has said.
    expect(find.text('Başvuru metni'), findsNothing);
    expect(find.text('Eksik: Konu ayrıntısı'), findsOneWidget);
    await _save(tester, _missingLabel);
    expect(
      find.text('Devam etmek için sorunun hangisi olduğunu seçin.'),
      findsOneWidget,
    );
  });

  testWidgets('a continued complaint asks for a detail that was never chosen',
      (tester) async {
    await _start(tester, savedNote: 'Not');
    await tester.ensureVisible(find.text('Devam et'));
    await tester.tap(find.text('Devam et'));
    await _settleRealWork(tester);
    expect(find.text('Hangisi? Birini seçin'), findsOneWidget);
    await _tapPlace(tester, 'Yaya yolunda');
    expect(find.text('Hangisi? Birini seçin'), findsNothing);
    expect(find.text('Başvuru metni'), findsOneWidget);
  });

  testWidgets('missing personal details are said before the button is pressed',
      (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    expect(
      find.text('Kişisel bilgileriniz eksik, formda siz yazarsınız'),
      findsOneWidget,
    );
    // They can be typed on the official form, so they do not block.
    expect(_button(tester, _submitLabel).onPressed, isNotNull);
    await _edit(tester, 'Kişisel bilgileri tamamla');
    expect(find.text('Kişisel bilgiler'), findsOneWidget);
  });

  testWidgets('an arrow leads back to the next step when it is out of view',
      (tester) async {
    await _startAtCheck(tester);
    tester.view.physicalSize = const Size(412, 640);
    await tester.pumpAndSettle();
    await _save(tester, _missingLabel);
    final arrow = find.text('Sonraki adım');
    // The page is at the address question itself.
    expect(arrow, findsNothing);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(arrow, findsOneWidget);
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
    await _save(tester, 'Adres doğru');

    // Then the text: its answer is below the text the user reads.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await _save(tester, 'Metin uygun');
    // Only the button is left, and that is always in view.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(arrow, findsNothing);
  });

  testWidgets('topics can be searched right on the photo page', (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await tester.tap(_field(_searchLabel));
    await tester.pumpAndSettle();
    expect(find.text('Şikayet konusu'), findsOneWidget);
    // Ready to type, without another tap.
    tester.testTextInput.enterText('duba');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaldırıma duba talebi').first);
    await tester.pumpAndSettle();
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
  });

  testWidgets('five parking places look the same and keep their order',
      (tester) async {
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
    await _confirmParking(tester);
    const labels = [
      'Kaldırıma',
      'Engelli rampasına',
      'Yaya geçidine',
      'Durağa',
      // Everything else that is about a parked car.
      'Diğer park ihlalleri',
    ];
    final tiles = [
      for (final label in labels)
        tester.getRect(find.widgetWithText(ChoiceTile, label)),
    ];
    expect(find.byType(ChoiceTile), findsNWidgets(labels.length));
    for (var i = 1; i < tiles.length; i++) {
      expect(tiles[i].size, tiles.first.size);
      expect(tiles[i].top, greaterThan(tiles[i - 1].top));
    }
  });

  for (final (label, templateId, subOptionId, inText) in const [
    ('Yaya geçidine', 'sidewalk_parking_crosswalk', 'on_crosswalk', 'geçi'),
    ('Durağa', 'sidewalk_parking_crosswalk', 'at_bus_stop', 'dura'),
  ]) {
    testWidgets('parking place "$label" reaches the official text',
        (tester) async {
      final app = await _start(
        tester,
        boxes: [_box('34 ABC 123', 900)],
        takenAt: _justNow,
      );
      await app.sharePhoto(tester);
      await _confirmParking(tester);
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final draft = (await _prepared(tester, app)).draft;
      expect(draft.templateId, templateId);
      expect(draft.selectedSubOptionId, subOptionId);
      expect(
        draft.descriptionForPortal('ihbar_112').toLowerCase(),
        contains(inText),
      );
    });
  }

  testWidgets('a misread plate is corrected next to the question about the place',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await _openParking(tester);
    await _tapPlace(tester, 'Düzenle');
    expect(find.widgetWithText(TextField, '34 ABC 123'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '34');
    await tester.tap(find.text('Plakayı kaydet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Geçersiz plaka biçimi'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '34abc128');
    await tester.tap(find.text('Plakayı kaydet'));
    await tester.pumpAndSettle();
    await _tapPlace(tester, 'Kaldırıma');
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.detectedPlates, ['34 ABC 128']);
    expect(draft.plateCandidates.single.sourcePhotoPath, app.photoPath);
  });

  testWidgets('an unknown plate is skipped with one tap and not asked again',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await _openParking(tester);
    await _tapPlace(tester, 'Plakayı bilmiyorum');
    expect(find.text('Plakasız devam edebilirsiniz.'), findsOneWidget);
    await _tapPlace(tester, 'Kaldırıma');
    expect((await _prepared(tester, app)).draft.plateCandidates, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Araç nereye park etmiş?'), findsOneWidget);
    expect(find.text('Tespit edilen plaka'), findsNothing);
  });

  testWidgets('another car in the photo is chosen by tapping it',
      (tester) async {
    DetectedPlateBox at(String plate, double left, double width) =>
        DetectedPlateBox(
          plate: plate,
          left: left,
          top: 2000,
          width: width,
          height: width / 4.6,
          imageWidth: 3000,
          imageHeight: 4000,
        );
    final app = await _start(
      tester,
      boxes: [at('34 ABC 123', 300, 300), at('34 XYZ 45', 2200, 200)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await _openParking(tester);
    expect(find.text('34 ABC 123'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('34 XYZ 45')));
    await tester.pumpAndSettle();
    expect(find.text('34 XYZ 45'), findsOneWidget);
    expect(find.text('34 ABC 123'), findsNothing);
  });

  testWidgets('the keyboard moves without building the hidden pages again',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await _openParking(tester);
    await _tapPlace(tester, 'Düzenle');
    var builds = 0;
    debugOnRebuildDirtyWidget = (_, _) => builds++;
    const steps = 30;
    for (var i = 1; i <= steps; i++) {
      tester.view.viewInsets = FakeViewPadding(bottom: i * 10.0);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    // It was about 2500 for each step while the hidden pages took part.
    expect(builds / steps, lessThan(150));
  });

  testWidgets('undated photo: the page goes to the address and asks about it',
      (tester) async {
    await _startAtCheck(tester);
    expect(find.text('Adresi kontrol edin'), findsOneWidget);
    expect(find.textContaining('Fotoğrafta konum yok'), findsOneWidget);
    // Fully in view above the main button, without any scrolling by the user.
    final answer = tester.getRect(find.text('Yanlış, düzelt'));
    final next = tester.getRect(find.text(_missingLabel));
    expect(answer.bottom, lessThan(next.top));
    expect(tester.getRect(find.text('Adresi kontrol edin')).top, greaterThan(56));

    await tester.tap(find.text('Adres doğru'));
    await tester.pumpAndSettle();
    expect(find.text('Adres doğru'), findsNothing);
    expect(find.text('Yanlış, düzelt'), findsNothing);
    expect(find.text('Adresi kontrol edin'), findsNothing);
    expect(_change('Adresi değiştir'), findsOneWidget);
  });

  testWidgets('sending without the address answer goes back to it with an error',
      (tester) async {
    await _startAtCheck(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_missingLabel));
    await tester.pumpAndSettle();
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    final error = find.text(
      'Devam etmek için adresin doğru olup olmadığını seçin.',
    );
    expect(tester.getRect(error).top, greaterThan(56));
    expect(
      tester.getRect(find.text('Adres doğru')).bottom,
      lessThan(tester.getRect(find.text(_missingLabel)).top),
    );
    await tester.tap(find.text('Adres doğru'));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });

  testWidgets('a corrected address is not asked again', (tester) async {
    final app = await _startAtCheck(tester);
    await tester.tap(find.text('Yanlış, düzelt'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Cadde / Sokak'), 'DOĞRU SOKAK');
    await _save(tester, 'Adresi onayla');
    expect(find.text('Adres doğru'), findsNothing);
    expect(find.text('Yanlış, düzelt'), findsNothing);
    expect(_change('Adresi değiştir'), findsOneWidget);
    expect((await _prepared(tester, app)).draft.street, 'DOĞRU SOKAK');
  });

  testWidgets('cancelling the correction keeps the question', (tester) async {
    await _startAtCheck(tester);
    await tester.tap(find.text('Yanlış, düzelt'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Adres doğru'), findsOneWidget);
  });

  testWidgets('a photo that proves the place asks nothing', (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    expect(find.text('Adres doğru'), findsNothing);
    expect(find.text('Adresi kontrol edin'), findsNothing);
  });

  testWidgets('the topic is shown with its main category', (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Engelli rampasına park'));
    await tester.pumpAndSettle();
    expect(find.text('Hatalı Park'), findsOneWidget);
    // At the top and in its row.
    expect(find.text('Engelli rampasına park'), findsNWidgets(2));
  });

  testWidgets('trying again asks the phone and says when it has no position',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    app.geo.hasGps = false;
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'Masa, tabela veya eşya işgali');
    expect(app.geo.gpsCalls, 1);
    await _unfold(tester, 'Tekrar dene');
    expect(app.geo.gpsCalls, 2);
    expect(find.textContaining('uygulamanın konum iznini'), findsOneWidget);
    app.geo.hasGps = true;
    await _unfold(tester, 'Tekrar dene');
    expect(find.text('Adres bulunamadı'), findsNothing);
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
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');

    expect(app.geo.gpsCalls, 0);
    expect(find.text('Adres bulunamadı'), findsOneWidget);
    expect(find.textContaining('ETİLER'), findsNothing);
    expect(find.textContaining('EV SOKAK'), findsNothing);
    expect(find.text(_submitLabel), findsNothing);

    // The missing address is typed here; the home address is not suggested.
    await tester.tap(find.text('Adresi yaz'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ETİLER'), findsNothing);
    // Saving too early says what is missing instead of doing nothing.
    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();
    expect(find.text('İlçeyi seçin'), findsOneWidget);
    expect(find.text('Mahalleyi seçin veya yazın'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BEŞİKTAŞ').last);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Mahalle *'), 'BEBEK');
    await tester.pumpAndSettle();
    await _save(tester, 'Adresi onayla');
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
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');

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
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await _save(tester, 'Adresi onayla');
    expect((await _prepared(tester, app)).draft.userNote, 'İlk aracın notu');

    // Only one can be kept, so leaving says that this one will be deleted.
    await tester.binding.handlePopRoute(); // check -> parking
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // parking -> topics
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bu şikayet silinsin mi?'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();

    expect(find.text('Devam et'), findsOneWidget);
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

    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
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
    await _save(tester, 'Adresi onayla');

    await app.sharePhoto(tester);
    await _confirmParking(tester);
    await _tapPlace(tester, 'Engelli rampasına');
    final saved = (await _prepared(tester, app)).draft;
    expect(saved.templateId, 'sidewalk_parking_vehicle');
    expect(saved.street, 'BİRİNCİ SOKAK');
  });

  testWidgets('complaint without a photo: topic from the note, then the check screen',
      (tester) async {
    final app = await _start(tester);
    await _startWithoutPhoto(tester);
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, _searchLabel),
      'Yağmurda su birikintisi oluyor',
    );
    await tester.pumpAndSettle();
    // The matching topic comes first, under the question about the note.
    expect(
      tester.widget<ListTile>(find.byType(ListTile).at(1)).title,
      isA<Text>().having((t) => t.data, 'title', 'Su birikintisi, bozuk kaldırım'),
    );
    // The user sees that the words go into the text and can say no.
    expect(find.text('Yazdığım başvuru metnine de eklensin'), findsOneWidget);
    await tester.tap(find.text('Su birikintisi, bozuk kaldırım'));
    await tester.pumpAndSettle();

    await _tapPlace(tester, 'Kaldırımda su birikintisi');
    // The user may be reporting from home: the phone's place needs a yes.
    await tester.tap(find.text('Adres doğru'));
    await tester.pumpAndSettle();
    expect(find.text('Adres doğru'), findsNothing);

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
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();
    await _tapPlace(tester, 'Kaldırım üzerinde');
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
    await tester.tap(find.text('Kaldırıma park'));
    await tester.pumpAndSettle();

    await _edit(tester, 'Plaka ekle');
    await tester.enterText(find.byType(TextField), '34abc123');
    await _save(tester, 'Plakayı kaydet');
    expect(find.text('34 ABC 123'), findsOneWidget);

    await _unfold(tester, 'Ek bilgi ekle');
    await _unfold(tester, 'Başka plaka ekle');
    await tester.enterText(find.byType(TextField), '06 XY 456');
    await _save(tester, 'Plakayı kaydet');

    await _unfold(tester, 'Marka / renk ekle');
    await tester.enterText(find.byType(TextField), 'Beyaz Renault');
    await _save(tester, 'Kaydet');

    final draft = (await _prepared(tester, app)).draft;
    expect(draft.detectedPlates, ['34 ABC 123', '06 XY 456']);
    final text = draft.descriptionForPortal('ihbar_112');
    expect(text, contains('34 ABC 123, 06 XY 456 plakalı Beyaz Renault araçların'));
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
    await _chooseTopic(tester, 'Su birikintisi, bozuk kaldırım');
    var text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, contains('TAKIP-A'));
    expect(text, contains('TAKIP-B'));

    expect(find.text('2 ilgili kayıt'), findsOneWidget);
    expect(find.textContaining('TAKIP-A'), findsNothing);
    await _unfold(tester, 'Kayıtları göster');
    await _reveal(tester, find.textContaining('Takip: TAKIP-A'));
    await tester.tap(find.textContaining('Takip: TAKIP-A'));
    await tester.pumpAndSettle();
    text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, isNot(contains('TAKIP-A')));
    expect(text, contains('TAKIP-B'));
  });

  testWidgets('another topic nearby is mentioned only when the user wants it',
      (tester) async {
    final app = await _start(
      tester,
      takenAt: _justNow,
      history: [
        ComplaintRecord(
          id: 'parking',
          createdAt: DateTime(2026, 12, 20),
          templateId: 'sidewalk_parking_vehicle',
          templateTitle: 'Kaldırıma park',
          category: 'yaya_guvenligi',
          description: 'Örnek',
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          neighborhood: 'BEBEK',
          street: 'ÖRNEK SOKAK',
          latitude: 41.0766,
          longitude: 29.0434,
          portalId: 'ihbar_112',
          trackingNumber: 'TAKIP-P',
        ),
      ],
    );
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'Masa, tabela veya eşya işgali');
    var text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, isNot(contains('TAKIP-P')));

    expect(find.text('1 ilgili kayıt'), findsOneWidget);
    await _unfold(tester, 'Kayıtları göster');
    await _reveal(tester, find.textContaining('Yakında, başka konu'));
    await tester.tap(find.textContaining('Yakında, başka konu'));
    await tester.pumpAndSettle();
    text = (await _prepared(tester, app)).draft.renderedDescription;
    expect(text, contains('başka konuda başvuru yapılmıştır'));
    expect(text, contains('TAKIP-P'));
    expect(text, isNot(contains('sorun devam etmektedir')));
  });

  testWidgets('on an ana arter the büyükşehir is suggested, with the reason',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    app.geo.street = 'NİSBETİYE CADDESİ';
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'Masa, tabela veya eşya işgali');
    expect(
      (await _prepared(tester, app)).draft.selectedPortals,
      ['ibb_whatsapp'],
    );
    expect(find.textContaining('Ana arter: büyükşehir'), findsOneWidget);
    await _edit(tester, 'Kurumu değiştir');
    expect(find.textContaining('Bu yol ana arter'), findsOneWidget);
    // The district can still be chosen.
    await tester.tap(find.textContaining('Beşiktaş Belediyesi').first);
    await tester.pumpAndSettle();
    await _save(tester, 'Seçimi kaydet');
    expect(
      (await _prepared(tester, app)).draft.selectedPortals,
      unorderedEquals(['ibb_whatsapp', 'besiktas_bel']),
    );

    // That choice was for the ana arter; a side street is suggested anew.
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await tester.pumpAndSettle();
    await _save(tester, 'Adresi onayla');
    expect(
      (await _prepared(tester, app)).draft.selectedPortals,
      ['besiktas_bel'],
    );
    expect(find.textContaining('Ana arter: büyükşehir'), findsNothing);
  });

  testWidgets('on an ana arter a building site goes to the district first, then to İBB',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    app.geo.street = 'NİSBETİYE CADDESİ';
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'İnşaatta yaya yolu yok');
    Future<List<String>> portals() async =>
        (await _prepared(tester, app)).draft.selectedPortals;

    await _unfold(tester, 'İnşaat şantiyesi');
    expect(await portals(), ['besiktas_bel', 'ibb_whatsapp']);
    expect(find.textContaining('de yetkili olabilir'), findsOneWidget);
    await _edit(tester, 'Kurumu değiştir');
    expect(find.text('Önerilen'), findsNWidgets(2));
    // Saving would make it the user's own choice.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // The chosen detail opens the list again.
    await _unfold(tester, 'İnşaat şantiyesi');
    await _unfold(tester, 'Bina yıkım / dönüşüm');
    expect(await portals(), ['besiktas_bel', 'ibb_whatsapp']);
    await _unfold(tester, 'Bina yıkım / dönüşüm');
    await _unfold(tester, 'Altyapı / kazı çalışması');
    expect(await portals(), ['ibb_whatsapp']);
    expect(find.textContaining('Ana arter: büyükşehir'), findsOneWidget);
  });

  testWidgets('every text fits the short form of e-Devlet', (tester) async {
    final app = await _start(tester);
    final portal = app.controller.portalRegistry.byId('edevlet_ebelediye')!;
    for (final template in app.controller.templates) {
      for (final option in template.subOptions) {
        final draft = QuickDraftBuilder.build(
          controller: app.controller,
          template: template,
          subOptionId: option.id,
          photoPaths: const [],
          observedAt: DateTime(2026, 12, 28, 15, 30),
          address: const QuickAddress(
            city: 'KAHRAMANMARAŞ',
            district: 'DULKADİROĞLU',
            neighborhood: 'ONİKİ ŞUBAT',
            street: 'PROF. DR. ÖRNEK KİŞİ CADDESİ',
            doorNo: '112/B',
            latitude: 37.5847,
            longitude: 36.9264,
          ),
          portalIds: [portal.id, 'cimer'],
        );
        final reason = '${template.id}/${option.id}';
        final short = draft.descriptionForPortal(portal.id);
        expect(
          PortalSecurityGuard.validateDescriptions(draft, [portal]),
          isEmpty,
          reason: '$reason ${short.length}',
        );
        expect(short, contains('OLAY:'), reason: reason);
        expect(short, contains('TALEP:'), reason: reason);
        expect(short, contains(option.text), reason: reason);
        expect(short, contains('PROF. DR. ÖRNEK KİŞİ CADDESİ'), reason: reason);
        expect(short, isNot(contains('3071')), reason: reason);
        // Everyone with room still gets the legal basis.
        expect(short, isNot(contains('HUKUKİ DAYANAK')), reason: reason);
        expect(
          draft.descriptionForPortal('cimer'),
          contains('HUKUKİ DAYANAK'),
          reason: reason,
        );
      }
    }
  });

  testWidgets('long choices of a topic wrap instead of being cut',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'Sabit pano veya direk engeli');
    const long = 'Yanlış yerleştirilmiş bank / saksı / çöp kutusu';
    await _reveal(tester, find.text(long));
    final label = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(long), matching: find.byType(RichText)),
    );
    expect(label.didExceedMaxLines, isFalse);
    expect(
      label.size.height,
      greaterThan(label.getMaxIntrinsicHeight(double.infinity) * 1.5),
    );
    await _tapPlace(tester, long);
    expect(find.text('Hangisi? Birini seçin'), findsNothing);
  });

  testWidgets('a danger that cannot wait says whom to call first',
      (tester) async {
    final app = await _start(tester, takenAt: _justNow);
    await app.sharePhoto(tester);
    await _chooseTopicByName(tester, 'Sokak aydınlatması');
    expect(find.textContaining('Alo 186'), findsNothing);
    await _tapPlace(tester, 'Hasarlı direk / açıkta kablo');
    expect(find.textContaining('Önce Alo 186'), findsOneWidget);
    // It is advice to the user, not part of the complaint.
    final draft = (await _prepared(tester, app)).draft;
    expect(draft.renderedDescription, isNot(contains('186')));

    await _edit(tester, 'Kurumu değiştir');
    expect(find.textContaining('elektrik dağıtım şirketi'), findsOneWidget);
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
    await _chooseTopic(tester, 'Kaldırıma park');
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

    // The detail was chosen with the place, so its answers are closed.
    expect(find.byType(ChoiceChip), findsNothing);
    await _unfold(tester, 'Kaldırım üzerinde');
    await _reveal(tester, find.byType(ChoiceChip).at(1));
    await tester.tap(find.byType(ChoiceChip).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Benim metnim kalsın'));
    await tester.pumpAndSettle();

    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Kapı No'), '42');
    await _save(tester, 'Adresi onayla');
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
    await tester.tap(find.text('Su birikintisi, bozuk kaldırım'));
    await tester.pumpAndSettle();

    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    expect(
      find.text('Yaya Altyapısı & Güvenlik'),
      findsOneWidget,
    );
    // The institution follows the topic, and a car's plate is not about water.
    expect(find.text(_submitLabel), findsNothing);
    var draft = (await _prepared(tester, app)).draft;
    expect(draft.selectedPortals, ['besiktas_bel']);
    expect(draft.detectedPlates, isEmpty);
    expect(draft.renderedDescription, isNot(contains('34 ABC 123')));
    expect(draft.neighborhood, 'BEBEK');

    // Changing back brings the plate back.
    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Kaldırıma park').first);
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
    await _save(tester, 'Adresi onayla');

    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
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
    expect(find.text('Adres doğru'), findsOneWidget);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await _save(tester, 'Adresi onayla');

    final draft = (await _prepared(tester, app)).draft;
    expect(draft.street, 'BAŞKA SOKAK');
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
    // The user has just written the address, so it is not asked again.
    expect(find.text('Adres doğru'), findsNothing);
  });

  // Leaving used to drop the change silently; now the user decides about it.
  testWidgets('leaving with an unconfirmed address asks what to do with it',
      (tester) async {
    await _startAtCheck(tester, takenAt: _justNow);
    final question = find.text('Adresi değiştirdiniz ama onaylamadınız');
    Future<void> goBack() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    // Nothing was changed: no question.
    await _edit(tester, 'Adresi değiştir');
    await goBack();
    expect(question, findsNothing);
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);

    // Stay: what was typed is still there. The arrow at the top asks as well.
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    expect(find.textContaining('Yeni adres: BAŞKA SOKAK'), findsOneWidget);
    await _save(tester, 'Düzenlemeye devam et');
    expect(find.widgetWithText(TextField, 'BAŞKA SOKAK'), findsOneWidget);

    // Leave: the earlier address stays.
    await goBack();
    await _save(tester, 'Onaylamadan çık');
    expect(find.text('ÖRNEK SOKAK'), findsOneWidget);
    expect(find.text('BAŞKA SOKAK'), findsNothing);

    // Go on with the new address.
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await goBack();
    await _save(tester, 'Yeni adresle devam et');
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    expect(find.text('BAŞKA SOKAK'), findsOneWidget);
  });

  testWidgets('an approved address leads to the text and then to the button',
      (tester) async {
    await _startAtCheck(tester);
    final read = find.text('Metni okuyun, isterseniz değiştirebilirsiniz.');
    final next = find.text('Metin tamam, sıradaki adım');
    expect(read, findsNothing);

    await _save(tester, 'Adres doğru');
    // On screen without any scrolling by the user, and open to its end.
    expect(tester.getRect(read).top, greaterThan(56));
    expect(
      tester.getRect(read).bottom,
      lessThan(tester.getRect(find.text(_submitLabel)).top),
    );
    expect(find.textContaining('34 ABC 123 plakalı'), findsOneWidget);
    expect(next, findsNothing);
    expect(_markedAnswer(tester), isNull);
    // Only a guide: the main button works all the time.
    expect(_button(tester, _submitLabel).onPressed, isNotNull);

    await tester.ensureVisible(find.text('Metin uygun'));
    await _save(tester, 'Metin uygun');
    expect(read, findsNothing);
    expect(find.text('Metni oku'), findsOneWidget);
    // The button is marked; what is written above it is no button.
    expect(_markedAnswer(tester), isA<FilledButton>());
    expect(
      find.ancestor(of: next, matching: find.byType(NoticeBar)),
      findsNothing,
    );
    expect(
      tester.getRect(next).bottom,
      lessThan(tester.getRect(find.text(_submitLabel)).top),
    );

    // Another address writes another text, so that one is to be read again.
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'BAŞKA SOKAK');
    await _save(tester, 'Adresi onayla');
    expect(next, findsNothing);
    expect(tester.getRect(read).top, greaterThan(56));

    // Saving the text oneself is an approval, too.
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField).first, 'Kendi metnim. ' * 8);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    expect(read, findsNothing);
    expect(next, findsOneWidget);
  });

  testWidgets('institutions are added and removed on their own', (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Kurumu değiştir');
    // Said on the card itself now, before it is chosen.
    expect(find.textContaining('hatalı park cezası kesmez'), findsWidgets);
    expect(find.text('Önerilen'), findsOneWidget);
    expect(find.text('1 kurum seçildi'), findsOneWidget);
    await tester.tap(find.textContaining('Beşiktaş Belediyesi').first);
    await tester.pumpAndSettle();
    expect(
      find.text('2 kurum seçildi, 2 ayrı başvuru hazırlanır'),
      findsOneWidget,
    );
    await _save(tester, 'Seçimi kaydet');
    expect(
      find.text('1. 112 İhbar Web (Emniyet)\n2. Beşiktaş Belediyesi'),
      findsOneWidget,
    );
    expect(find.text('2 ayrı başvuru, sırayla açılır.'), findsOneWidget);
    expect(find.text('İlk başvuruyu aç: 112 İhbar'), findsOneWidget);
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
    await _save(tester, 'Seçimi kaydet');
    expect(find.text('En az bir kurum seçin'), findsOneWidget);
  });

  testWidgets('a rewritten text is kept until the user agrees to renew it',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    const mine =
        'Kendi yazdığım metin: 34 ABC 123 plakalı araç kaldırımı tamamen kapatıyor.';
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField), 'kısa');
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    expect(find.textContaining('metnin uzunluğunu düzeltin'), findsOneWidget);
    expect(find.textContaining('karakter arasında olmalı'), findsOneWidget);
    await tester.enterText(find.byType(TextField), mine);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    var saved = await _prepared(tester, app);
    expect(saved.draft.descriptionForPortal('ihbar_112'), mine);
    expect(saved.manual112Edited, isTrue);

    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Engelli rampasına park'));
    await tester.pumpAndSettle();
    expect(find.text('Metin de yenilensin mi?'), findsOneWidget);
    await tester.tap(find.text('Benim metnim kalsın'));
    await tester.pumpAndSettle();
    saved = await _prepared(tester, app);
    expect(saved.draft.descriptionForPortal('ihbar_112'), mine);

    await _edit(tester, 'Konuyu değiştir');
    await tester.tap(find.text('Kaldırıma park').first);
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
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');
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
    expect(find.text('Plaka eklenmedi'), findsOneWidget);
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
      expect(find.text('Başvuruyu kontrol edin'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
  });

  testWidgets('prepared complaint survives if Android closes the app',
      (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900)],
      takenAt: _justNow,
    );
    await app.sharePhoto(tester);
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');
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
    expect(find.byTooltip('Galeriden seç'), findsOneWidget);
  });

  testWidgets('light or dark look is chosen in the settings and remembered',
      (tester) async {
    final app = await _start(tester);
    ThemeMode? shown() =>
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode;
    expect(shown(), ThemeMode.system);
    await _openSettings(tester, 'Görünüm');
    await tester.tap(find.text('Koyu'));
    await tester.pumpAndSettle();
    expect(shown(), ThemeMode.dark);
    // Applied at once, so nothing is asked on the way back.
    for (var i = 0; i < 2; i++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(find.text('Fotoğrafsız bildir'), findsOneWidget);

    final nextStart = ThemeSettings();
    await nextStart.load();
    expect(nextStart.value, ThemeMode.dark);
    await app.controller.theme.clear();
    expect(shown(), ThemeMode.dark, reason: 'not rebuilt yet');
    await tester.pumpAndSettle();
    expect(shown(), ThemeMode.system);
  });

  testWidgets('the home screen icon is chosen in the settings', (tester) async {
    var phoneHas = 'walk';
    var fails = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      AppIconSettings.channel,
      (call) async {
        if (call.method == 'current') return phoneHas;
        if (fails) throw PlatformException(code: 'no');
        phoneHas = call.arguments as String;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(AppIconSettings.channel, null),
    );
    final app = await _start(tester);
    await _openSettings(tester, 'Görünüm');
    bool isChosen(String label) => tester
        .widget<ListTile>(find.widgetWithText(ListTile, label))
        .selected;
    expect(isChosen('Yürüyen'), isTrue);

    await tester.tap(find.text('Tekerlekli sandalye'));
    await tester.pumpAndSettle();
    expect(phoneHas, 'wheelchair');
    expect(isChosen('Tekerlekli sandalye'), isTrue);
    expect(isChosen('Yürüyen'), isFalse);

    fails = true;
    await tester.tap(find.text('Yürüyen'));
    await tester.pumpAndSettle();
    expect(find.text('Simge değiştirilemedi.'), findsOneWidget);
    expect(isChosen('Tekerlekli sandalye'), isTrue);

    // Deleting everything also brings the first icon back.
    fails = false;
    await app.controller.appIcon.clear();
    expect(phoneHas, 'walk');
  });

  testWidgets('no icon choice where the phone offers none', (tester) async {
    await _start(tester);
    await _openSettings(tester, 'Görünüm');
    expect(find.text('Uygulama simgesi'), findsNothing);
  });

  testWidgets('saving the profile also checks fields that are out of view',
      (tester) async {
    final app = await _start(tester);
    await _openSettings(tester, 'Kişisel bilgiler');
    await tester.ensureVisible(
      find.byKey(const ValueKey('profile_id_serial_field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('Zorunlu', skipOffstage: false), findsWidgets);
    expect(find.textContaining('bu cihaza kaydedildi'), findsNothing);
    expect(find.text('Kırmızı işaretli bilgileri düzeltin.'), findsOneWidget);
    // The page went back up to the first missing field.
    expect(tester.getRect(find.text('Ad *')).top, greaterThan(56));
    expect(app.controller.profile.hasValidTc, isFalse);
  });

  testWidgets('start screen offers the camera first', (tester) async {
    await _start(tester);
    expect(find.text('Fotoğraf çek'), findsOneWidget);
    expect(find.byTooltip('Fotoğraf çekerek bildir'), findsOneWidget);
    expect(find.text('Galeriden seç'), findsOneWidget);
    expect(find.text('Fotoğrafsız bildir'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    // The large card itself opens the camera screen.
    await tester.tap(find.text('Fotoğraf çek'));
    await _settleRealWork(tester);
    expect(find.byTooltip('Galeriden seç'), findsOneWidget);
  });

  testWidgets('a complaint kept on leaving comes back exactly as it was',
      (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await _edit(tester, 'Adresi değiştir');
    await tester.enterText(_field('Cadde / Sokak'), 'YENİ SOKAK');
    await _save(tester, 'Adresi onayla');
    await _unfold(tester, 'Ek bilgi ekle');
    await _unfold(tester, 'Not ekle');
    await tester.enterText(find.byType(TextField), 'Her sabah aynı yerde');
    await _save(tester, 'Kaydet');
    const mine =
        'Kendi yazdığım metin: 34 ABC 123 plakalı araç kaldırımı tamamen kapatıyor.';
    await _edit(tester, 'Metni değiştir');
    await tester.enterText(find.byType(TextField), mine);
    await tester.pumpAndSettle();
    await _save(tester, 'Metni kaydet');
    final before = await _prepared(tester, app);

    await tester.binding.handlePopRoute(); // back to the car
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // back to the topics
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sakla'));
    await tester.pumpAndSettle();
    expect(find.text('Fotoğraf çek'), findsOneWidget);

    await tester.ensureVisible(find.text('Devam et'));
    await tester.tap(find.text('Devam et'));
    await _settleRealWork(tester);
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    final after = await _prepared(tester, app);
    expect(after.draft.toJson(), before.draft.toJson());
    expect(after.manual112Edited, isTrue);
    expect(after.draft.descriptionForPortal('ihbar_112'), mine);
  });

  testWidgets('a complaint deleted on leaving is gone', (tester) async {
    final app = await _startAtCheck(tester, takenAt: _justNow);
    await tester.binding.handlePopRoute(); // check -> parking
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute(); // parking -> topics
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(find.text('Devam et'), findsNothing);
    final saved = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      return app.controller.draftRepo.loadIfFresh();
    });
    expect(saved, isNull);
  });

  testWidgets('settings opened from history go back to history',
      (tester) async {
    await _start(tester);
    await tester.tap(find.text('Geçmiş'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ayarlar'));
    await tester.pumpAndSettle();
    // A photo can be taken from here as well.
    expect(find.byTooltip('Fotoğraf çekerek bildir'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Başvurularım'), findsOneWidget);
  });

  testWidgets('a complaint saved before closing continues from the start screen',
      (tester) async {
    await _start(tester, savedNote: 'Kapanmadan önceki not');
    await tester.ensureVisible(find.text('Devam et'));
    await tester.tap(find.text('Devam et'));
    await _settleRealWork(tester);
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    expect(find.text('Kapanmadan önceki not'), findsOneWidget);
    expect(find.text('ESKİ SOKAK'), findsOneWidget);
  });

  testWidgets('a saved complaint can be cleared from the start screen',
      (tester) async {
    final app = await _start(tester, savedNote: 'Silinecek not');
    await tester.ensureVisible(find.text('Sil'));
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    await _save(tester, 'Vazgeç');
    expect(find.text('Devam et'), findsOneWidget);

    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil').last);
    await _settleRealWork(tester);
    expect(find.text('Devam et'), findsNothing);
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
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
  });

  testWidgets('quick screens fit a small phone with large text', (tester) async {
    final app = await _start(
      tester,
      boxes: [_box('34 ABC 123', 900), _box('34 XYZ 45', 500)],
    );
    await app.controller.theme.select(ThemeMode.dark);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    // A layout overflow fails the test on its own.
    await app.sharePhoto(tester);
    await _confirmParking(tester);
    await _tapPlace(tester, 'Kaldırıma');
    expect(find.text('Başvuruyu kontrol edin'), findsOneWidget);
    expect(find.text(_missingLabel), findsOneWidget);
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
