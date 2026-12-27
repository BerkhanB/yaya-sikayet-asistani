import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/geo/istanbul_address_directory.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address_editor.dart';
import 'package:sikayet_uygulamasi/features/profile/profile_screen.dart';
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

  group('SearchableOptionField integration in QuickAddressEditor & ProfileScreen',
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
          find.byKey(const ValueKey('composer_neighborhood_dropdown_btn'));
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
          find.byKey(const ValueKey('composer_street_dropdown_btn'));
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
        'ProfileScreen shows searchable neighborhood & street dropdowns for Şişli',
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
          home: Scaffold(body: ProfileScreen(controller: controller)),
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
        find.widgetWithText(TextField, 'Varsayılan Mahalle'),
      );
      expect(mahField.controller?.text, 'MECİDİYEKÖY');
    });
  });
}
