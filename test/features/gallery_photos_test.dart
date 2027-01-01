import 'dart:convert';
import 'dart:io';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/core/validators/safe_path_validator.dart';
import 'package:sikayet_uygulamasi/data/storage/gallery_photos_mobile.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/services/photo_triage.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/photo_crop_page.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_capture_mobile.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_check_view.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_complaint_screen.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_photo.dart';
import 'package:sikayet_uygulamasi/main.dart';

import 'camera_screen_test.dart' show FakeCamera;

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

const _link = 'content://media/picker/0/com.example.photopicker/media/42';
const _lost = 'content://media/picker/0/com.example.photopicker/media/7';

/// A row the app itself added to the gallery.
String _ownLink(int id) => 'content://media/external_primary/images/media/$id';

/// Reads no plate; remembers which photos were read.
class _NoPlates implements PlateRecognitionService {
  final read = <String>[];

  @override
  bool get isSupported => true;

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(String p) async {
    read.add(p);
    return const [];
  }

  @override
  Future<List<String>> recognizePlatesFromPath(String p) async => const [];
}

/// Every photo was taken long ago and the phone does not know where it is.
class _OldPhotos implements GeocodingService {
  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List bytes) async =>
      ExifPhotoInfo(takenAt: DateTime(2026, 12, 1));

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async =>
      null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The phone's gallery and folders, as the Android side would answer.
class _Phone {
  final Directory root;
  final Set<String> readable = {_link};
  String? nextPick;
  int cameraOpened = 0;
  List<String>? kept;

  /// Android 10 and newer can add to the gallery without a permission.
  bool savesToGallery = false;
  bool saveFails = false;
  int _added = 0;
  Map<Object?, Object?>? cropped;

  _Phone(this.root);

  Directory get temp => Directory('${root.path}${Platform.pathSeparator}cache');
  Directory get documents =>
      Directory('${root.path}${Platform.pathSeparator}files');

  /// Temporary copy as GalleryPhotos.kt names it.
  File copyOf(String link) {
    final name = base64Url.encode(utf8.encode(link)).replaceAll('=', '');
    return File(
      [temp.path, 'gallery', name, 'foto.jpg'].join(Platform.pathSeparator),
    )
      ..createSync(recursive: true)
      ..writeAsBytesSync(_png);
  }

  /// A file in the cache folder, as the camera or another app leaves it.
  File file(List<String> parts) =>
      File([temp.path, ...parts].join(Platform.pathSeparator))
        ..createSync(recursive: true)
        ..writeAsBytesSync(_png);

  void answer(WidgetTester tester) {
    void on(String channel, Object? Function(MethodCall call) reply) =>
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (call) async => reply(call),
        );
    on('plugins.flutter.io/path_provider', (call) {
      return call.method == 'getTemporaryDirectory'
          ? temp.path
          : documents.path;
    });
    on('plugins.flutter.io/camera', (call) {
      if (call.method == 'availableCameras') cameraOpened++;
      return const <Object>[];
    });
    on(GalleryPhotos.channel.name, (call) {
      final link = (call.arguments as Map?)?['link'];
      final path = (call.arguments as Map?)?['path'];
      switch (call.method) {
        case 'pick':
          return nextPick;
        case 'isReadable':
          return readable.contains(link);
        case 'load':
          return readable.contains(link)
              ? _png
              : throw PlatformException(code: 'gallery_photo');
        case 'save':
          if (saveFails) throw PlatformException(code: 'gallery_photo');
          if (!savesToGallery) return null;
          final added = _ownLink(++_added);
          readable.add(added);
          return (copyOf(added)
                ..writeAsBytesSync(File(path as String).readAsBytesSync()))
              .path;
        case 'open':
          return readable.contains(link) ? copyOf(link as String).path : null;
        case 'crop':
          cropped = call.arguments as Map;
          return file(['gallery', 'unlinked', 'foto_1.jpg']).path;
        case 'releaseExcept':
          kept = List<String>.from((call.arguments as Map)['links'] as List);
      }
      return null;
    });
  }
}

Future<(_Phone, AppController)> _start(
  WidgetTester tester, {
  List<ComplaintRecord> history = const [],
  PlateRecognitionService? plates,
  GeocodingService? geo,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final root = Directory.systemTemp.createTempSync('gallery_photos');
  addTearDown(() => root.deleteSync(recursive: true));
  final phone = _Phone(root)
    ..temp.createSync()
    ..documents.createSync()
    ..answer(tester);
  final controller = AppController(
    secureStore: InMemorySecureKvStore(),
    plateService: plates,
    geocodingService: geo,
  );
  await tester.runAsync(() async {
    for (final record in history) {
      await controller.historyRepo.add(record);
    }
    await controller.initialize();
  });
  return (phone, controller);
}

Future<ComplaintRecord> _send(
  WidgetTester tester,
  AppController controller,
  String id,
  List<String> photos,
) async {
  final template = controller.templateById('sidewalk_parking_vehicle')!;
  final record = await tester.runAsync(
    () => controller.recordIncidentSubmission(
      incidentId: id,
      draft: ComplaintDraft(templateId: template.id, photoPaths: photos),
      template: template,
      portalId: 'ihbar_112',
      trackingNumber: '',
    ),
  );
  return record!;
}

ComplaintRecord _record(String id, List<String> photos) => ComplaintRecord(
      id: id,
      createdAt: DateTime(2026, 12, 20),
      templateId: 'sidewalk_parking_vehicle',
      templateTitle: 'Örnek kayıt',
      category: 'hatali_park',
      description: 'Örnek',
      photoPaths: photos,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
}

List<FileSystemEntity> _files(Directory dir) =>
    dir.listSync(recursive: true).whereType<File>().toList();

Future<SavedDraftEntry> _saved(
  WidgetTester tester,
  AppController controller,
) async =>
    (await tester.runAsync(controller.draftRepo.loadIfFresh))!;

/// Takes a photo with the app's own camera and returns its path in the draft.
Future<(String shot, String used)> _shoot(
  WidgetTester tester,
  _Phone phone,
  AppController controller,
) async {
  final camera = FakeCamera()..permission.complete();
  CameraPlatform.instance = camera;
  camera.shot = phone.file(['CAP1.jpg']).path;
  await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Fotoğraf çek'));
  await _settle(tester);
  await tester.tap(find.bySemanticsLabel('Fotoğraf çek'));
  await _settle(tester);
  expect(find.byType(QuickCameraScreen), findsNothing);
  final draft = (await _saved(tester, controller)).draft;
  return (camera.shot!, draft.photoPaths.single);
}

ComplaintRecord _placed(String id, List<String> photos) => ComplaintRecord(
      id: id,
      createdAt: DateTime(2026, 12, 20),
      templateId: 'sidewalk_parking_vehicle',
      templateTitle: 'Örnek kayıt',
      category: 'hatali_park',
      description: 'Örnek',
      city: 'İSTANBUL',
      district: 'BEŞİKTAŞ',
      neighborhood: 'BEBEK',
      street: 'ÖRNEK SOKAK',
      photoPaths: photos,
    );

Future<void> _reuse(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Geçmiş'));
  await _settle(tester);
  await tester.tap(find.byIcon(Icons.chevron_right));
  await _settle(tester);
  await tester.ensureVisible(find.text('Yeniden kullan'));
  await tester.tap(find.text('Yeniden kullan'));
  await _settle(tester);
}

/// A private copy as older versions made them.
File _privateCopy(_Phone phone, String id) => File(
      [phone.documents.path, 'incident_photos', id, 'photo_1.jpg']
          .join(Platform.pathSeparator),
    )
      ..createSync(recursive: true)
      ..writeAsBytesSync(_png);

/// Cuts a quarter off the left and half off the top of the first photo.
Future<void> _cropFirst(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Eklenen fotoğraf').first);
  await _settle(tester);
  await tester.tap(find.text('Kırp'));
  await _settle(tester);
  final shown = tester.getSize(find.byKey(const ValueKey('crop-photo')));
  await tester.drag(
    find.byKey(const ValueKey(CropHandle.topLeft)),
    Offset(shown.width / 4, shown.height / 2),
  );
  await tester.pump();
  await tester.tap(find.text('Kırp'));
  await _settle(tester);
}

void main() {
  testWidgets('a gallery photo is linked, not copied into the app',
      (tester) async {
    final (phone, controller) = await _start(tester);
    final copy = phone.copyOf(_link);
    final record = await _send(tester, controller, 'inc_1', [copy.path]);
    expect(record.photoPaths, [_link]);
    expect(controller.lastPhotoPersistWarning, isNull);
    expect(_files(phone.documents), isEmpty);

    // The link is still there after a restart, and the working copy is gone.
    await tester.runAsync(() => controller.discardWorkingPhotos([copy.path]));
    expect(_files(phone.temp), isEmpty);
    expect(copy.parent.existsSync(), isFalse);
    expect(phone.kept, [_link]);
    final stored = await tester.runAsync(controller.historyRepo.loadAll);
    expect(stored!.single.photoPaths, [_link]);
  });

  testWidgets('a photo that is not in the gallery is copied once',
      (tester) async {
    final (phone, controller) = await _start(tester);
    final shot = File('${phone.temp.path}${Platform.pathSeparator}CAP1.jpg')
      ..writeAsBytesSync(_png);
    // Its original was deleted while the complaint was open.
    const lost = 'content://media/picker/0/com.example.photopicker/media/7';
    final record = await _send(
      tester,
      controller,
      'inc_2',
      [shot.path, phone.copyOf(lost).path],
    );
    expect(record.photoPaths, [
      'incident_photos/inc_2/photo_1.jpg',
      'incident_photos/inc_2/photo_2.jpg',
    ]);
    expect(_files(phone.documents), hasLength(2));
    final bytes = await tester.runAsync(
      () => controller.photoStore
          .loadPhoto(record.photoPaths.first, maxSide: 360),
    );
    expect(bytes, _png);
  });

  testWidgets('access ends with the last complaint that shows the photo',
      (tester) async {
    final (phone, controller) = await _start(
      tester,
      history: [
        _record('inc_a', const [_link]),
        _record('inc_b', const [_link]),
      ],
    );
    expect(phone.kept!.toSet(), {_link});
    await tester.runAsync(() => controller.deleteHistoryRecord('inc_a'));
    expect(phone.kept, [_link]);
    await tester.runAsync(() => controller.deleteHistoryRecord('inc_b'));
    expect(phone.kept, isEmpty);
  });

  testWidgets('deleting all data also gives up the gallery links',
      (tester) async {
    final (phone, controller) = await _start(
      tester,
      history: [_record('inc_a', const [_link])],
    );
    final copy = phone.copyOf(_link);
    await tester.runAsync(controller.photoStore.clearAll);
    expect(phone.kept, isEmpty);
    expect(copy.existsSync(), isTrue, reason: 'cache is a step of its own');
  });

  testWidgets('an unfinished complaint keeps the photo another one also used',
      (tester) async {
    final (phone, controller) = await _start(tester);
    final copy = phone.copyOf(_link);
    controller.pendingRecoveredDraft = SavedDraftEntry(
      draft: ComplaintDraft(templateId: 'x', photoPaths: [copy.path]),
      savedAt: DateTime.now(),
      manualDescriptionEdited: false,
    );
    await tester.runAsync(() => controller.discardWorkingPhotos([copy.path]));
    expect(copy.existsSync(), isTrue);
    expect(phone.kept, [_link]);
  });

  testWidgets('history shows the pictures, enlarges one and marks a lost one',
      (tester) async {
    const lost = 'content://media/picker/0/com.example.photopicker/media/7';
    final (_, controller) = await _start(
      tester,
      history: [_record('inc_a', const [_link, lost])],
    );
    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Geçmiş'));
    await _settle(tester);
    // The list has a small picture; all of them are in the detail.
    expect(find.bySemanticsLabel(RegExp('Şikayet fotoğrafı')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await _settle(tester);
    expect(find.bySemanticsLabel('Fotoğraf artık galeride yok'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Şikayet fotoğrafını büyüt'));
    await _settle(tester);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('Başvuru detayı'), findsOneWidget);
  });

  testWidgets('the camera comes back when the gallery is left without a photo',
      (tester) async {
    final (phone, _) = await _start(tester);
    await tester.pumpWidget(const MaterialApp(home: QuickCameraScreen()));
    await _settle(tester);
    expect(phone.cameraOpened, 1);
    await tester.tap(find.byTooltip('Galeriden seç'));
    await _settle(tester);
    expect(phone.cameraOpened, 2);
    expect(find.byType(QuickCameraScreen), findsOneWidget);
  });

  testWidgets('a photo from the camera page\'s gallery button starts a complaint',
      (tester) async {
    final (phone, controller) = await _start(tester);
    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fotoğraf çek'));
    await _settle(tester);
    phone.nextPick = phone.copyOf(_link).path;
    await tester.tap(find.byTooltip('Galeriden seç'));
    await _settle(tester);
    expect(find.byType(QuickCameraScreen), findsNothing);
    expect(find.text('Neyi bildirmek istiyorsunuz?'), findsOneWidget);
  });

  testWidgets('a photo from the app camera goes to the gallery',
      (tester) async {
    final (phone, controller) = await _start(tester);
    phone.savesToGallery = true;
    final (shot, used) = await _shoot(tester, phone, controller);
    expect(GalleryPhotos.linkOf(used), _ownLink(1));
    expect(File(shot).existsSync(), isFalse, reason: 'no second cache copy');
    final record = await _send(tester, controller, 'inc_1', [used]);
    expect(record.photoPaths, [_ownLink(1)]);
    expect(_files(phone.documents), isEmpty);
  });

  testWidgets('below Android 10 the shot is kept and copied when sent',
      (tester) async {
    final (phone, controller) = await _start(tester);
    final (shot, used) = await _shoot(tester, phone, controller);
    expect(used, shot);
    expect(find.textContaining('galeriye kaydedilemedi'), findsNothing);
    final record = await _send(tester, controller, 'inc_1', [used]);
    expect(record.photoPaths, ['incident_photos/inc_1/photo_1.jpg']);
  });

  testWidgets('a shot the gallery refuses is not lost and the user is told',
      (tester) async {
    final (phone, controller) = await _start(tester);
    phone.saveFails = true;
    final (shot, used) = await _shoot(tester, phone, controller);
    expect(used, shot);
    expect(File(shot).existsSync(), isTrue);
    expect(find.textContaining('galeriye kaydedilemedi'), findsOneWidget);
  });

  testWidgets('a shared photo goes to the gallery when sent, and stays usable',
      (tester) async {
    final (phone, controller) = await _start(tester);
    phone.savesToGallery = true;
    final shared = phone.file(['shared.jpg']);
    final record = await _send(tester, controller, 'inc_1', [shared.path]);
    expect(record.photoPaths, [_ownLink(1)]);
    expect(controller.lastPhotoPersistWarning, isNull);
    expect(_files(phone.documents), isEmpty);
    // A second institution still needs the file; nothing else is left over.
    expect(_files(phone.temp).map((f) => f.path), [shared.path]);
    await tester.runAsync(() => controller.discardWorkingPhotos([shared.path]));
    expect(_files(phone.temp), isEmpty);
  });

  testWidgets('a reused complaint brings its photos and says which are gone',
      (tester) async {
    const stored = 'incident_photos/inc_a/photo_1.jpg';
    final (phone, controller) = await _start(
      tester,
      history: [_placed('inc_a', const [_link, stored, _lost])],
      plates: _NoPlates(),
    );
    final private = _privateCopy(phone, 'inc_a');
    await _reuse(tester, controller);
    expect(find.text('2 fotoğraf'), findsOneWidget);
    expect(
      find.text(
        'Önceki kaydın konusu, adresi, tarihi ve fotoğrafları alındı. Yeni '
        'bir olaysa tarihi ve fotoğrafları değiştirin. 1 eski fotoğraf eklenemedi.',
      ),
      findsOneWidget,
    );
    final paths = (await _saved(tester, controller)).draft.photoPaths;
    expect(GalleryPhotos.linkOf(paths.first), _link);
    expect(paths.last, startsWith(phone.temp.path));

    await tester.binding.handlePopRoute();
    await _settle(tester);
    await tester.tap(find.text('Sil'));
    await _settle(tester);
    expect(private.existsSync(), isTrue);
    expect(_files(phone.temp), isEmpty);
    final history = await tester.runAsync(controller.historyRepo.loadAll);
    expect(history!.single.photoPaths, [_link, stored, _lost]);
  });

  testWidgets('one reused photo is spoken of in the singular', (tester) async {
    final (_, controller) = await _start(
      tester,
      history: [_placed('inc_a', const [_link])],
      plates: _NoPlates(),
    );
    await _reuse(tester, controller);
    expect(
      find.text(
        'Önceki kaydın konusu, adresi, tarihi ve fotoğrafı alındı. Yeni bir '
        'olaysa tarihi ve fotoğrafı değiştirin.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a reused complaint keeps its own date', (tester) async {
    final (phone, controller) = await _start(
      tester,
      history: [
        _record('inc_a', [_link, _ownLink(5)]),
      ],
      plates: _NoPlates(),
      // Says 1 December; the record says 20 December.
      geo: _OldPhotos(),
    );
    phone.readable.add(_ownLink(5));
    await _reuse(tester, controller);
    Future<DateTime> date() async =>
        (await _saved(tester, controller)).draft.observedAt;
    expect(await date(), DateTime(2026, 12, 20));
    // Neither a crop nor a removed photo changes it.
    await _cropFirst(tester);
    await tester.tap(find.byTooltip('Fotoğrafı çıkar').last);
    await _settle(tester);
    expect(await date(), DateTime(2026, 12, 20));
  });

  testWidgets('a reused complaint is only called a repeat with a new date',
      (tester) async {
    final (_, controller) = await _start(
      tester,
      history: [
        ComplaintRecord(
          id: 'inc_a',
          createdAt: DateTime(2026, 12, 20, 9),
          templateId: 'water_pooling_road_repair',
          templateTitle: 'Örnek kayıt',
          category: 'yaya_altyapi',
          description: 'Örnek',
          city: 'İSTANBUL',
          district: 'BEŞİKTAŞ',
          neighborhood: 'BEBEK',
          street: 'ÖRNEK SOKAK',
          submissions: [
            PortalSubmission(
              portalId: 'besiktas_bel',
              submittedAt: DateTime(2026, 12, 20, 9, 5),
            ),
          ],
        ),
      ],
      plates: _NoPlates(),
    );
    await _reuse(tester, controller);
    Future<ComplaintDraft> draft() async =>
        (await _saved(tester, controller)).draft;
    expect((await draft()).referencedRecordIds, isEmpty);
    expect((await draft()).renderedDescription, contains('20.12.2026'));
    expect(
      (await draft()).renderedDescription,
      isNot(contains('devam etmektedir')),
    );

    final change = find.byWidgetPredicate(
      (w) => w is Text && w.semanticsLabel == 'Zamanı değiştir',
    );
    await tester.ensureVisible(change);
    await tester.tap(change);
    await _settle(tester);
    await tester.tap(find.text('21'));
    await _settle(tester);
    await tester.tap(find.text('Tamam'));
    await _settle(tester);
    await tester.tap(find.text('Tamam'));
    await _settle(tester);
    expect((await draft()).observedAt, DateTime(2026, 12, 21, 9));
    expect((await draft()).referencedRecordIds, ['inc_a']);
    expect(
      (await draft()).renderedDescription,
      contains('21.12.2026 09:00'),
    );
    expect(
      (await draft()).renderedDescription,
      contains('sorun devam etmektedir'),
    );
  });

  testWidgets('a cropped photo takes the place of the old one with its plate',
      (tester) async {
    final plates = _NoPlates();
    final (phone, controller) = await _start(tester, plates: plates);
    final first = phone.file(['CAP1.jpg']).path;
    final second = phone.copyOf(_link).path;
    final entry = SavedDraftEntry(
      draft: ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        photoPaths: [first, second],
        plateCandidates: [
          PlateCandidate(
            plate: '34 ABC 123',
            sourcePhotoPath: first,
            isVerified: true,
          ),
        ],
        city: 'İSTANBUL',
        district: 'BEŞİKTAŞ',
        neighborhood: 'BEBEK',
        street: 'ÖRNEK SOKAK',
      ),
      savedAt: DateTime.now(),
      manualDescriptionEdited: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: QuickComplaintScreen(
          controller: controller,
          resume: entry,
          photos: [
            QuickPhoto(path: first, bytes: _png),
            QuickPhoto(path: second, bytes: _png),
          ],
        ),
      ),
    );
    await _settle(tester);
    phone.kept = null;
    await _cropFirst(tester);

    expect(phone.cropped!['path'], first);
    expect(phone.cropped!['left'], closeTo(0.25, 0.01));
    expect(phone.cropped!['top'], closeTo(0.5, 0.01));
    expect(phone.cropped!['width'], closeTo(0.75, 0.01));
    expect(phone.cropped!['height'], closeTo(0.5, 0.01));
    final draft = (await _saved(tester, controller)).draft;
    final cropped = draft.photoPaths.first;
    expect(cropped, endsWith('foto_1.jpg'));
    expect(draft.photoPaths.last, second);
    expect(draft.plateCandidates.single.sourcePhotoPath, cropped);
    expect(draft.plateCandidates.single.isVerified, isTrue);
    expect(draft.observedAt, entry.draft.observedAt);
    expect(plates.read, contains(cropped));
    // Cleaning up now would end the access to the other photo.
    expect(phone.kept, isNull);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    await tester.tap(find.text('Sakla'));
    await _settle(tester);
    expect(phone.kept, [_link]);
    expect(File(first).existsSync(), isFalse);
    expect(File(cropped).existsSync(), isTrue);
    expect(File(second).existsSync(), isTrue);
  });

  test('only real gallery copies have a link', () {
    final name = base64Url.encode(utf8.encode(_link)).replaceAll('=', '');
    expect(GalleryPhotos.linkOf('/cache/gallery/$name/foto.jpg'), _link);
    expect(GalleryPhotos.linkOf('/cache/gallery/unlinked/foto_1.jpg'), isNull);
    expect(GalleryPhotos.linkOf('/cache/$name/foto.jpg'), isNull);
    expect(GalleryPhotos.linkOf('CAP1.jpg'), isNull);
    final other = base64Url.encode(utf8.encode('file:///etc/passwd'));
    expect(GalleryPhotos.linkOf('/cache/gallery/$other/foto.jpg'), isNull);
  });

  testWidgets('a photo cannot be cropped once one institution has it',
      (tester) async {
    final (_, controller) = await _start(tester);
    final template = controller.templateById('sidewalk_parking_vehicle')!;
    Widget view({required bool canEdit}) => MaterialApp(
          home: Scaffold(
            body: QuickCheckView(
              draft: ComplaintDraft(templateId: template.id),
              template: template,
              portals: const [],
              photos: [QuickPhoto(path: 'CAP1.jpg', bytes: _png)],
              isReadingPlates: false,
              subOptionChosen: false,
              isOwnText: false,
              isLocating: false,
              addressLookupAllowed: false,
              locationPolicy: PhotoLocationPolicy.none,
              address: null,
              addressConfirmed: false,
              related: const [],
              onMainRoad: false,
              opensAutofill: false,
              canEditIncident: canEdit,
              sentPortals: const [],
              missingProfile: const [],
              onEditProfile: () {},
              onEditPlate: (_) {},
              onAddPlate: () {},
              onConfirmPlate: (_) {},
              onRemovePlate: (_) {},
              onEditVehicle: () {},
              onEditNote: () {},
              onEditTime: () {},
              onAddPhoto: () {},
              onRemovePhoto: (_) {},
              onCropPhoto: (_, _) async {},
              onEditTopic: () {},
              onEditAddress: () {},
              onEditPortals: null,
              onEditTexts: () async => false,
              onSelectSubOption: (_) {},
              onAllowAddressLookup: () {},
              onRetryLocation: () {},
              onConfirmAddress: () {},
              onCite: (_, _) {},
              onSubmit: () {},
            ),
          ),
        );
    for (final canEdit in [true, false]) {
      await tester.pumpWidget(view(canEdit: canEdit));
      await _settle(tester);
      await tester.tap(find.bySemanticsLabel('Eklenen fotoğraf'));
      await _settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Kırp'), canEdit ? findsOneWidget : findsNothing);
      await tester.binding.handlePopRoute();
      await _settle(tester);
    }
  });

  test('the app can open its own gallery rows again', () {
    expect(SafePathValidator.isGalleryLink(_ownLink(123)), isTrue);
  });

  group('crop frame', () {
    const whole = CropFrame.whole;

    test('a corner moves its two sides and stays inside the photo', () {
      final frame = whole.drag(CropHandle.bottomRight, -0.25, -0.5);
      expect(frame, const CropFrame(0, 0, 0.75, 0.5));
      expect(frame.drag(CropHandle.bottomRight, 2, 2), whole);
      expect(frame.isWhole, isFalse);
      expect(whole.drag(CropHandle.topLeft, -1, -1), whole);
    });

    test('an edge moves only its own side', () {
      expect(
        whole.drag(CropHandle.left, 0.25, 0.4),
        const CropFrame(0.25, 0, 0.75, 1),
      );
      expect(
        whole.drag(CropHandle.top, 0.4, 0.25),
        const CropFrame(0, 0.25, 1, 0.75),
      );
    });

    test('the inside moves the frame without leaving the photo', () {
      const small = CropFrame(0.25, 0.25, 0.5, 0.5);
      expect(
        small.drag(CropHandle.inside, 0.125, -0.125),
        const CropFrame(0.375, 0.125, 0.5, 0.5),
      );
      expect(
        small.drag(CropHandle.inside, 3, -3),
        const CropFrame(0.5, 0, 0.5, 0.5),
      );
    });

    test('the frame never gets smaller than its minimum', () {
      expect(
        whole.drag(CropHandle.topLeft, 2, 2, minWidth: 0.25, minHeight: 0.5),
        const CropFrame(0.75, 0.5, 0.25, 0.5),
      );
      expect(
        whole.drag(CropHandle.right, -2, 0, minWidth: 0.25),
        const CropFrame(0, 0, 0.25, 1),
      );
    });
  });
}
