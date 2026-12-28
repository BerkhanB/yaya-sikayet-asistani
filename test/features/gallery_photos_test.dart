import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/gallery_photos_mobile.dart';
import 'package:sikayet_uygulamasi/data/storage/local_draft_repository.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_capture_mobile.dart';
import 'package:sikayet_uygulamasi/main.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

const _link = 'content://media/picker/0/com.example.photopicker/media/42';

/// The phone's gallery and folders, as the Android side would answer.
class _Phone {
  final Directory root;
  final Set<String> readable = {_link};
  String? nextPick;
  int cameraOpened = 0;
  List<String>? kept;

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
      switch (call.method) {
        case 'pick':
          return nextPick;
        case 'isReadable':
          return readable.contains(link);
        case 'load':
          return readable.contains(link)
              ? _png
              : throw PlatformException(code: 'gallery_photo');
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
  final controller = AppController(secureStore: InMemorySecureKvStore());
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

  test('only real gallery copies have a link', () {
    final name = base64Url.encode(utf8.encode(_link)).replaceAll('=', '');
    expect(GalleryPhotos.linkOf('/cache/gallery/$name/foto.jpg'), _link);
    expect(GalleryPhotos.linkOf('/cache/gallery/unlinked/foto_1.jpg'), isNull);
    expect(GalleryPhotos.linkOf('/cache/$name/foto.jpg'), isNull);
    expect(GalleryPhotos.linkOf('CAP1.jpg'), isNull);
    final other = base64Url.encode(utf8.encode('file:///etc/passwd'));
    expect(GalleryPhotos.linkOf('/cache/gallery/$other/foto.jpg'), isNull);
  });
}
