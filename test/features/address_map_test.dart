import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address_editor.dart';

class _FakeGeo implements GeocodingService {
  final List<(double, double)> lookups = [];
  final List<String> searches = [];
  bool findsPlaces = true;

  /// Holds the answer of a lookup back until it is completed.
  Completer<void>? hold;

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List bytes) async =>
      const ExifPhotoInfo();

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async =>
      null;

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
    lookups.add((latitude, longitude));
    await hold?.future;
    return ResolvedAddress(
      latitude: latitude,
      longitude: longitude,
      city: 'İSTANBUL',
      district: 'KADIKÖY',
      neighborhood: 'CAFERAĞA MAHALLESİ',
      street: 'MODA CADDESİ',
      source: source,
    );
  }

  @override
  Future<List<ResolvedAddress>> searchPlaces(String query) async {
    searches.add(query);
    if (!findsPlaces) return const [];
    return const [
      ResolvedAddress(
        latitude: 40.98,
        longitude: 29.03,
        displayAddress: 'Moda Caddesi, Kadıköy',
      ),
    ];
  }
}

const _start = QuickAddress(
  city: 'İSTANBUL',
  district: 'BEŞİKTAŞ',
  neighborhood: 'BEBEK',
  street: 'ÖRNEK SOKAK',
  latitude: 41.0766,
  longitude: 29.0434,
  source: LocationSource.gps,
);

class _Editor {
  final _FakeGeo geo;
  final AppController controller;
  QuickAddress? saved;

  _Editor(this.geo, this.controller);
}

Future<_Editor> _open(WidgetTester tester, {bool allowed = true}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final geo = _FakeGeo();
  final controller = AppController(
    secureStore: InMemorySecureKvStore(),
    geocodingService: geo,
  );
  await tester.runAsync(() async {
    await controller.initialize();
    await controller
        .saveProfile(UserProfile(allowExternalGeocoding: allowed));
  });
  final editor = _Editor(geo, controller);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            editor.saved = await Navigator.of(context).push<QuickAddress>(
              MaterialPageRoute(
                builder: (_) => QuickAddressEditor(
                  controller: controller,
                  initial: _start,
                  coordinatesAreUncertain: false,
                ),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return editor;
}

Future<void> _moveMap(WidgetTester tester) async {
  await tester.drag(find.byType(FlutterMap), const Offset(-120, 0));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

String _written(WidgetTester tester, String label) => tester
    .widget<TextField>(find.widgetWithText(TextField, label))
    .controller!
    .text;

void main() {
  testWidgets('a fast swipe moves the map no further than the finger',
      (tester) async {
    await _open(tester);
    MapCamera camera() =>
        tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;
    final before = camera();
    await tester.fling(find.byType(FlutterMap), const Offset(-120, 0), 3000);
    await tester.pumpAndSettle();
    final moved = before.projectAtZoom(camera().center) -
        before.projectAtZoom(before.center);
    expect(moved.dx, greaterThan(60));
    expect(moved.dx, lessThanOrEqualTo(121));
    expect(moved.dy.abs(), lessThan(1));
  });

  testWidgets('no map before the user allows it', (tester) async {
    final editor = await _open(tester, allowed: false);
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Haritada bul'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('Haritayı aç'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(editor.controller.profile.allowExternalGeocoding, isTrue);
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('moving the map writes the address of the pin', (tester) async {
    final editor = await _open(tester);
    await _moveMap(tester);

    // One lookup when the map rests, not one for every step of the way.
    expect(editor.geo.lookups, hasLength(1));
    final (latitude, longitude) = editor.geo.lookups.single;
    // The map went left, so the pin is now further east at the same height.
    expect(longitude, greaterThan(_start.longitude!));
    expect(latitude, closeTo(_start.latitude!, 0.0005));
    // The official name from the district's list, without "Mahallesi".
    expect(_written(tester, 'Mahalle *'), 'CAFERAĞA');
    expect(_written(tester, 'Cadde / Sokak'), 'MODA CADDESİ');

    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();
    expect(editor.saved!.district, 'KADIKÖY');
    expect(editor.saved!.latitude, latitude);
    expect(editor.saved!.longitude, longitude);
  });

  testWidgets('a map that has just moved cannot confirm the old address',
      (tester) async {
    final editor = await _open(tester);
    await tester.drag(find.byType(FlutterMap), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Adresi onayla'));
    await tester.pump();
    expect(editor.saved, isNull);
    expect(find.textContaining('Adres hâlâ bulunuyor'), findsOneWidget);

    // Leaving at that moment asks as well.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Adresi değiştirdiniz ama onaylamadınız'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yeni adresle devam et'));
    await tester.pumpAndSettle();
    expect(editor.saved!.district, 'KADIKÖY');
  });

  testWidgets('typing while the address is looked up keeps the typed text',
      (tester) async {
    final editor = await _open(tester);
    editor.geo.hold = Completer<void>();
    await tester.drag(find.byType(FlutterMap), const Offset(-120, 0));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(
      find.widgetWithText(TextField, 'Cadde / Sokak'),
      'BENİM SOKAĞIM',
    );
    editor.geo.hold!.complete();
    await tester.pumpAndSettle();
    expect(_written(tester, 'Cadde / Sokak'), 'BENİM SOKAĞIM');
    expect(_written(tester, 'Mahalle *'), 'BEBEK');
  });

  testWidgets('a typed address replaced by the map can be brought back',
      (tester) async {
    await _open(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Cadde / Sokak'),
      'BENİM SOKAĞIM',
    );
    await tester.pumpAndSettle();
    await _moveMap(tester);
    expect(_written(tester, 'Cadde / Sokak'), 'MODA CADDESİ');
    await tester.tap(find.text('Geri al'));
    await tester.pumpAndSettle();
    expect(_written(tester, 'Cadde / Sokak'), 'BENİM SOKAĞIM');
    expect(_written(tester, 'Mahalle *'), 'BEBEK');
  });

  testWidgets('"Haritada bul" moves the pin and leaves the text alone',
      (tester) async {
    final editor = await _open(tester);
    await tester.ensureVisible(find.text('Haritada bul'));
    await tester.tap(find.text('Haritada bul'));
    await tester.pumpAndSettle();
    expect(editor.geo.searches, ['ÖRNEK SOKAK, BEBEK, BEŞİKTAŞ, İSTANBUL']);
    expect(_written(tester, 'Cadde / Sokak'), 'ÖRNEK SOKAK');
    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();
    expect(editor.saved!.latitude, 40.98);
    expect(editor.saved!.neighborhood, 'BEBEK');
  });

  Future<void> showOnMap(
    WidgetTester tester, {
    required String street,
  }) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Cadde / Sokak'),
      street,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Haritada bul'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Haritada bul'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
  }

  testWidgets('"Haritada bul" knows streets the map spells differently',
      (tester) async {
    final editor = await _open(tester);
    // The official list says NİSBETİYE, the map Nispetiye.
    await showOnMap(tester, street: 'nisbetiye cd');
    expect(editor.geo.searches, isEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();
    expect(editor.saved!.latitude, closeTo(41.08, 0.02));
    expect(editor.saved!.longitude, closeTo(29.04, 0.02));
    expect(editor.saved!.street, 'nisbetiye cd');
  });

  testWidgets('a street the map lacks shows its neighbourhood, no coordinate',
      (tester) async {
    final editor = await _open(tester);
    editor.geo.findsPlaces = false;
    await showOnMap(tester, street: 'OLMAYAN SOKAK');
    expect(find.textContaining('Bu sokak haritada yok'), findsOneWidget);
    final camera = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    expect(camera.center.latitude, closeTo(41.08, 0.02));
    // The message goes away by itself and frees the button.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adresi onayla'));
    await tester.pumpAndSettle();
    expect(editor.saved!.latitude, isNull);
    expect(editor.saved!.street, 'OLMAYAN SOKAK');
  });

  testWidgets('the search box finds a street however its spaces are written',
      (tester) async {
    final editor = await _open(tester);
    editor.geo.findsPlaces = false;
    await tester.enterText(
      find.widgetWithText(TextField, 'Cadde, mahalle veya yer ara'),
      'ethemefendi',
    );
    await tester.runAsync(() async {
      await tester.testTextInput.receiveAction(TextInputAction.search);
      // Another district than the written one: all lists are read.
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(
      // OpenStreetMap, the source of the list, writes two words.
      find.text('ETHEM EFENDİ CADDESİ, ERENKÖY, KADIKÖY'),
      findsOneWidget,
    );
  });

  testWidgets('a place is searched only when the user submits the search',
      (tester) async {
    final editor = await _open(tester);
    final search =
        find.widgetWithText(TextField, 'Cadde, mahalle veya yer ara');
    await tester.enterText(search, 'moda caddesi');
    await tester.pumpAndSettle();
    expect(editor.geo.searches, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(editor.geo.searches, ['moda caddesi']);
    await tester.tap(find.text('Moda Caddesi, Kadıköy'));
    await tester.pumpAndSettle();
    expect(editor.geo.lookups, [(40.98, 29.03)]);
    expect(_written(tester, 'Mahalle *'), 'CAFERAĞA');
  });

  testWidgets('the map screen fits a small phone with large text',
      (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    // With the keyboard open the form gets the room of the map.
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsNothing);
    // A layout overflow fails the test on its own.
  });

  test('OpenStreetMap is asked once a second and never twice the same',
      () async {
    final times = <DateTime>[];
    final service = FreeGeocodingService(
      httpClient: MockClient((request) async {
        times.add(DateTime.now());
        expect(request.url.host, 'nominatim.openstreetmap.org');
        return http.Response(
          jsonEncode([
            {'lat': '41.0', 'lon': '29.0', 'display_name': 'Yer'},
          ]),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final places = await service.searchPlaces('moda');
    expect(places.single.latitude, 41.0);
    await service.searchPlaces('moda');
    expect(times, hasLength(1));
    await service.searchPlaces('bebek');
    expect(times, hasLength(2));
    expect(
      times[1].difference(times[0]),
      greaterThanOrEqualTo(const Duration(milliseconds: 950)),
    );
  });
}
