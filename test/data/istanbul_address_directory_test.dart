import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/core/geo/geo_utils.dart';
import 'package:sikayet_uygulamasi/data/geo/istanbul_address_directory.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address_editor.dart';
import 'package:sikayet_uygulamasi/features/settings/home_address_page.dart';
import 'package:sikayet_uygulamasi/portals/istanbul_portals.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('IstanbulAddressDirectory unit tests', () {
    test('loads all 39 Istanbul districts and Beşiktaş 23 neighborhoods',
        () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();

      for (final district in kIstanbulDistricts) {
        final list = dir.neighborhoodsForDistrict(district);
        expect(
          list,
          isNotEmpty,
          reason: 'Expected neighborhoods for district $district',
        );
      }
      expect(dir.neighborhoodsForDistrict('BEŞİKTAŞ'), hasLength(23));
      expect(dir.neighborhoodsForDistrict('ÇANKAYA'), isEmpty);
    });

    test('knows which streets are ana arter, per neighbourhood', () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();
      await dir.loadMainRoads();
      bool isMain(String district, String neighborhood, String street) =>
          dir.isMainRoad(
            city: 'İSTANBUL',
            district: district,
            neighborhood: neighborhood,
            street: street,
          );
      // Well-known ana arter roads, in several spellings.
      expect(isMain('KADIKÖY', 'SUADİYE', 'BAĞDAT CADDESİ'), isTrue);
      expect(isMain('Kadıköy', 'Suadiye Mahallesi', 'bağdat cd'), isTrue);
      expect(isMain('BEŞİKTAŞ', 'LEVENT', 'BÜYÜKDERE CADDESİ'), isTrue);
      expect(isMain('BEŞİKTAŞ', 'BALMUMCU', 'Barbaros Blv.'), isTrue);
      // The same name elsewhere, or as a side street, is another road.
      expect(isMain('BEŞİKTAŞ', 'BEBEK', 'BAĞDAT CADDESİ'), isFalse);
      expect(isMain('BEŞİKTAŞ', 'LEVENT', 'BÜYÜKDERE SOKAK'), isFalse);
      expect(isMain('KADIKÖY', 'SUADİYE', ''), isFalse);
      expect(isMain('KADIKÖY', '', 'BAĞDAT CADDESİ'), isFalse);
      expect(
        dir.isMainRoad(
          city: 'ANKARA',
          district: 'KADIKÖY',
          neighborhood: 'SUADİYE',
          street: 'BAĞDAT CADDESİ',
        ),
        isFalse,
      );
    });

    test('knows where streets lie, however the map spells them', () async {
      final dir = IstanbulAddressDirectory();
      Future<(double, double)?> place(String street) async {
        final found = await dir.placeOfStreet(
          district: 'KADIKÖY',
          neighborhood: 'ERENKÖY',
          street: street,
        );
        return found == null ? null : (found.latitude, found.longitude);
      }

      // The map writes "Ethem Efendi Caddesi".
      final (latitude, longitude) = (await place('ETHEMEFENDİ CADDESİ'))!;
      expect(latitude, closeTo(40.972, 0.01));
      expect(longitude, closeTo(29.076, 0.01));
      expect(await place('Ethem Efendi Cd.'), (latitude, longitude));
      expect(await place('Ethem Efendi'), (latitude, longitude));
      expect(await place('Ethem Efendi Sokak'), isNull);
      expect(await place(''), isNull);
      expect(await dir.searchStreets('çi'), isEmpty);
    });

    test('street places belong to the listed neighbourhoods and lie in İstanbul',
        () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();
      for (final district in kIstanbulDistricts) {
        final slug = IstanbulAddressDirectory.districtSlug(district);
        final areas = jsonDecode(
          await rootBundle.loadString(
            '${IstanbulAddressDirectory.streetPointsAssetDir}/$slug.json',
          ),
        ) as Map<String, dynamic>;
        final streets = await dir.loadDistrictStreets(district);
        expect(
          areas.keys,
          unorderedEquals(dir.neighborhoodsForDistrict(district)),
          reason: district,
        );
        for (final MapEntry(key: neighborhood, :value) in areas.entries) {
          final reason = '$district/$neighborhood';
          final [lat, lon] = List<int>.from((value as Map)['at'] as List);
          expect(lat / 1e5, inInclusiveRange(40.7, 41.65), reason: reason);
          expect(lon / 1e5, inInclusiveRange(27.9, 29.95), reason: reason);
          // The names come from another source than the places, so both only
          // have to be there; how they meet: "however the map spells them".
          expect(streets[neighborhood], isNotEmpty, reason: reason);
        }
      }
    });

    test('the ana arter list uses the official neighbourhood names', () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();
      final districts = (jsonDecode(
        await rootBundle.loadString(IstanbulAddressDirectory.mainRoadsAssetPath),
      ) as Map)['districts'] as Map;
      expect(districts.keys.toSet(), kIstanbulDistricts.toSet());
      for (final MapEntry(key: district, :value) in districts.entries) {
        expect(
          dir.neighborhoodsForDistrict(district as String),
          containsAll((value as Map).keys),
          reason: district,
        );
      }
    });

    test('every bundled list states its source and licence', () async {
      Future<String> read(String path) => rootBundle.loadString(path);
      final manifest =
          await AssetManifest.loadFromAssetBundle(rootBundle);
      final geo = manifest
          .listAssets()
          .where((path) => path.startsWith('assets/geo/'))
          .toList();
      expect(
        await read(IstanbulAddressDirectory.neighborhoodsAssetPath),
        contains('OpenStreetMap'),
      );
      expect(
        geo.where((path) => path
            .startsWith(IstanbulAddressDirectory.municipalStreetsAssetDir)),
        hasLength(IstanbulAddressDirectory.municipalDistricts.length),
      );
      for (final path in geo) {
        final text = await read(path);
        expect(text, isNot(matches(RegExp('UAVT|GormYa'))), reason: path);
        if (path.endsWith('street_names/LICENSE.txt')) {
          expect(text, contains('MIT License'));
          expect(text, contains('Onur Usluca'));
        }
        if (path.contains('municipal_streets')) {
          expect(text, contains('CC BY 4.0'), reason: path);
        }
      }
    });

    test('the full street list covers every listed neighbourhood', () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();
      for (final district in kIstanbulDistricts) {
        final slug = IstanbulAddressDirectory.districtSlug(district);
        final names = jsonDecode(
          await rootBundle.loadString(
            '${IstanbulAddressDirectory.streetNamesAssetDir}/$slug.json',
          ),
        ) as Map<String, dynamic>;
        expect(
          names.keys,
          unorderedEquals(dir.neighborhoodsForDistrict(district)),
          reason: district,
        );
        for (final streets in names.values) {
          expect(streets as List, isNotEmpty, reason: district);
        }
      }
      // A district where OpenStreetMap alone has only a few names.
      final silivri = await dir.streetsFor(district: 'SİLİVRİ', neighborhood: '');
      expect(silivri.length, greaterThan(3000));
    });

    test('a municipality adds its streets; each street is listed once',
        () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();
      for (final district in IstanbulAddressDirectory.municipalDistricts) {
        final slug = IstanbulAddressDirectory.districtSlug(district);
        final own = (jsonDecode(
          await rootBundle.loadString(
            '${IstanbulAddressDirectory.municipalStreetsAssetDir}/$slug.json',
          ),
        ) as Map)['neighborhoods'] as Map;
        expect(
          dir.neighborhoodsForDistrict(district),
          containsAll(own.keys),
        );
        for (final MapEntry(key: neighborhood, value: streets)
            in own.entries) {
          final listed = await dir.streetsFor(
            district: district,
            neighborhood: neighborhood as String,
          );
          String keyOf(Object? s) =>
              '${GeoUtils.joinedStreetName('$s')} ${GeoUtils.parseStreetCanonical('$s').type}';
          final keys = listed.map(keyOf).toList();
          expect(keys.toSet(), hasLength(keys.length), reason: neighborhood);
          expect(keys, containsAll((streets as List).map(keyOf)));
        }
      }
    });

    test('lazy-loads streets for Beşiktaş and Kadıköy accurately', () async {
      final dir = IstanbulAddressDirectory();
      await dir.loadNeighborhoods();

      final nisbetiye = await dir.streetsFor(
        district: 'BEŞİKTAŞ',
        neighborhood: 'NİSBETİYE',
      );
      expect(nisbetiye, contains('BÜYÜKDERE CADDESİ'));
      expect(nisbetiye, contains('BARBAROS BULVARI'));

      final caferaga = await dir.streetsFor(
        district: 'KADIKÖY',
        neighborhood: 'CAFERAĞA',
      );
      expect(caferaga, isNotEmpty);

      final unknown = await dir.streetsFor(
        district: 'ÇANKAYA',
        neighborhood: 'KIZILAY',
      );
      expect(unknown, isEmpty);
    });

    test('filterOptions handles Turkish folding, abbreviations, and priority',
        () {
      const options = [
        'ABBASAĞA',
        'BARBAROS BULVARI',
        'CAFERAĞA',
        'BÜYÜKDERE CADDESİ',
        'MODA CADDESİ',
      ];
      expect(
        IstanbulAddressDirectory.filterOptions(options, 'caferaga'),
        ['CAFERAĞA'],
      );
      expect(
        IstanbulAddressDirectory.filterOptions(options, 'büyükdere cd'),
        ['BÜYÜKDERE CADDESİ'],
      );
      expect(
        IstanbulAddressDirectory.filterOptions(
          options,
          '',
          prioritize: const ['MODA CADDESİ'],
        ).first,
        'MODA CADDESİ',
      );
      expect(
        IstanbulAddressDirectory.filterOptions(options, 'zzzznonexistent'),
        isEmpty,
      );
    });
  });

  group('SearchableOptionField integration in QuickAddressEditor & HomeAddressPage',
      () {
    void setPhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets(
        'QuickAddressEditor supports Kadıköy neighborhood & street searchable dropdowns and custom fallback',
        (tester) async {
      setPhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final controller = AppController(secureStore: InMemorySecureKvStore());
      await tester.runAsync(() async {
        await controller.initialize();
        await controller.saveProfile(
          const UserProfile(
            defaultCity: 'İSTANBUL',
            defaultDistrict: 'KADIKÖY',
          ),
        );
        await controller.addressDirectory.loadDistrictStreets('KADIKÖY');
      });

      await tester.pumpWidget(
        MaterialApp(
          home: QuickAddressEditor(
            controller: controller,
            initial: const QuickAddress(city: 'İSTANBUL', district: 'KADIKÖY'),
            coordinatesAreUncertain: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Kadıköy neighborhood searchable dropdown and select CAFERAĞA via ASCII query.
      final mahBtn =
          find.byKey(const ValueKey('address_neighborhood_dropdown_btn'));
      await tester.ensureVisible(mahBtn);
      await tester.tap(mahBtn);
      await tester.pumpAndSettle();

      final sheetSearch = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(sheetSearch, 'caferaga');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('CAFERAĞA'),
        ),
      );
      await tester.pumpAndSettle();

      final mahField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Mahalle *'),
      );
      expect(mahField.controller?.text, 'CAFERAĞA');

      // Open street searchable dropdown for CAFERAĞA and verify streets load offline.
      final streetBtn =
          find.byKey(const ValueKey('address_street_dropdown_btn'));
      await tester.ensureVisible(streetBtn);
      await tester.tap(streetBtn);
      await tester.pumpAndSettle();

      final streetSearch = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(streetSearch, 'MODA');
      await tester.pumpAndSettle();
      final modaTile = find.descendant(
        of: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListTile),
        ),
        matching: find.textContaining('MODA'),
      );
      expect(modaTile, findsWidgets);
      await tester.tap(modaTile.first);
      await tester.pumpAndSettle();

      final streetField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Cadde / Sokak'),
      );
      expect(streetField.controller?.text, contains('MODA'));

      // Verify custom unlisted street fallback ("Listede yoksa yazdığımı kullan").
      await tester.tap(streetBtn);
      await tester.pumpAndSettle();
      final customSearch = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(customSearch, 'Yeni Açılan Örnek Sokak');
      await tester.pumpAndSettle();
      final customTile = find.textContaining('Listede yoksa yazdığımı kullan');
      expect(customTile, findsOneWidget);
      await tester.tap(customTile);
      await tester.pumpAndSettle();

      expect(streetField.controller?.text, 'Yeni Açılan Örnek Sokak');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets(
        'HomeAddressPage shows searchable neighborhood & street dropdowns for Şişli',
        (tester) async {
      setPhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final controller = AppController(secureStore: InMemorySecureKvStore());
      await tester.runAsync(() async {
        await controller.initialize();
        await controller.saveProfile(
          const UserProfile(
            defaultCity: 'İSTANBUL',
            defaultDistrict: 'ŞİŞLİ',
          ),
        );
        await controller.addressDirectory.loadDistrictStreets('ŞİŞLİ');
      });

      await tester.pumpWidget(
        MaterialApp(
          home: HomeAddressPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final mahBtn =
          find.byKey(const ValueKey('profile_neighborhood_dropdown_btn'));
      await tester.scrollUntilVisible(
        mahBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(mahBtn);
      await tester.pumpAndSettle();

      final search = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, 'mecidiye');
      await tester.pumpAndSettle();
      final hit = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('MECİDİYEKÖY'),
      );
      expect(hit, findsOneWidget);
      await tester.tap(hit);
      await tester.pumpAndSettle();

      final mahField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Mahalle'),
      );
      expect(mahField.controller?.text, 'MECİDİYEKÖY');
    });
  });
}
