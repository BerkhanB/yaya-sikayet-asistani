import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/data/storage/street_list_repository.dart';
import 'package:sikayet_uygulamasi/domain/models/address_alias.dart';
import 'package:sikayet_uygulamasi/domain/models/street_list.dart';
import 'package:sikayet_uygulamasi/features/settings/privacy_page.dart';

StreetList? _seen(
  List<Object?> streets, {
  String? district = 'SARIYER',
  String neighborhood = 'TARABYA',
  bool isWhole = true,
  int minute = 0,
}) =>
    StreetList.fromPage(
      {'neighborhood': neighborhood, 'streets': streets, 'isWhole': isWhole},
      district: district,
      at: DateTime(2026, 12, 29, 12, minute),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppController> start(InMemorySecureKvStore store) async {
    final controller = AppController(secureStore: store);
    await controller.initialize();
    return controller;
  }

  Future<List<String>> streets(
    AppController controller, {
    String neighborhood = 'Tarabya Mahallesi',
  }) =>
      controller.loadStreetsFor(district: 'Sarıyer', neighborhood: neighborhood);

  test('streets seen on a form are suggested later, until all is wiped',
      () async {
    final store = InMemorySecureKvStore();
    final controller = await start(store);
    expect(await streets(controller), isNot(contains('ÖRNEK A SOKAK')));

    await controller.learnStreets(_seen(['ÖRNEK A SOKAK', 'ÖRNEK B SOKAK'])!);
    // After a restart, too; only in their own neighbourhood.
    final later = await start(store);
    expect(await streets(later), containsAll(['ÖRNEK A SOKAK', 'ÖRNEK B SOKAK']));
    expect(
      await streets(later, neighborhood: 'YENİKÖY'),
      isNot(contains('ÖRNEK A SOKAK')),
    );

    expect((await later.wipeAllLocalData()).failedSteps,
        isNot(contains('Formlardan öğrenilen sokaklar')));
    expect(await streets(later), isNot(contains('ÖRNEK A SOKAK')));
    expect((await start(store)).learnedStreets, isEmpty);
  });

  test('what is stored does not show the neighbourhood in clear text',
      () async {
    final controller = await start(InMemorySecureKvStore());
    await controller.learnStreets(_seen(['ÖRNEK A SOKAK'])!);
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(StreetListRepository().storageKey)!;
    expect(stored, isNot(contains('TARABYA')));
    expect(stored, isNot(contains('ÖRNEK')));
  });

  test('a whole list replaces the old one, a part is added to it', () async {
    final controller = await start(InMemorySecureKvStore());
    List<String> known() => controller.learnedStreets.single.streets;
    await controller.learnStreets(_seen(['ÖRNEK A SOKAK', 'ÖRNEK B SOKAK'])!);
    await controller.learnStreets(_seen(['ÖRNEK C SOKAK'], isWhole: false)!);
    expect(known(), ['ÖRNEK A SOKAK', 'ÖRNEK B SOKAK', 'ÖRNEK C SOKAK']);
    await controller.learnStreets(_seen(['ÖRNEK A SOKAK', 'ÖRNEK D SOKAK'])!);
    expect(known(), ['ÖRNEK A SOKAK', 'ÖRNEK D SOKAK']);
  });

  test("the form's spelling wins over the app's own for the same street",
      () async {
    final controller = await start(InMemorySecureKvStore());
    final own = (await streets(controller)).firstWhere(
      (s) => s.endsWith(' SOKAK') && s.split(' ').length == 3,
    );
    final joined = own.replaceFirst(' ', '');
    await controller.learnStreets(_seen([joined])!);
    final listed = await streets(controller);
    expect(listed, contains(joined));
    expect(listed, isNot(contains(own)));
  });

  test('a neighbourhood the user has approved by another name keeps one list',
      () async {
    final controller = await start(InMemorySecureKvStore());
    await controller.rememberAddressAlias(
      AddressAlias(
        level: AddressLevel.neighborhood,
        city: 'İSTANBUL',
        district: 'SARIYER',
        name: 'TARABYA',
        official: 'ÖRNEK MERKEZ',
        approvedAt: DateTime(2026, 12, 29),
      ),
    );
    await controller.learnStreets(
      _seen(['ÖRNEK A SOKAK'], neighborhood: 'ÖRNEK MERKEZ')!,
    );
    expect(await streets(controller), contains('ÖRNEK A SOKAK'));
  });

  test('a neighbourhood the app does not know is offered afterwards',
      () async {
    final controller = await start(InMemorySecureKvStore());
    expect(controller.neighborhoodsForDistrict('SARIYER'),
        isNot(contains('ÖRNEKTEPE')));
    await controller.learnStreets(
      _seen(['ÖRNEK A SOKAK'], neighborhood: 'ÖRNEKTEPE')!,
    );
    expect(controller.neighborhoodsForDistrict('SARIYER'),
        contains('ÖRNEKTEPE'));
    expect(controller.neighborhoodsForDistrict('ŞİLE'),
        isNot(contains('ÖRNEKTEPE')));
  });

  test('only a list of an İstanbul neighbourhood is taken from a page', () {
    expect(_seen(['A SOKAK'], district: null), isNull);
    expect(_seen(['A SOKAK'], neighborhood: ' '), isNull);
    expect(_seen(const []), isNull);
    expect(_seen([1, null, ' ', '---', 'A' * 121]), isNull);
    expect(_seen(['A SOKAK', 7, ' A SOKAK ', 'B SOKAK'])!.streets,
        ['A SOKAK', 'B SOKAK']);
    expect(
      _seen([for (var i = 0; i < 5000; i++) '$i. SOKAK'])!.streets,
      hasLength(StreetList.maxStreets),
    );
  });

  test('the oldest neighbourhoods make room for new ones', () async {
    final repo = StreetListRepository(secureStore: InMemorySecureKvStore());
    for (var i = 0; i <= repo.maxRecords; i++) {
      await repo.record(_seen(['A SOKAK'], neighborhood: 'YER $i', minute: i)!);
    }
    final kept = (await repo.loadAll()).map((l) => l.neighborhood);
    expect(kept, hasLength(repo.maxRecords));
    expect(kept, isNot(contains('YER 0')));
    expect(kept, contains('YER ${repo.maxRecords}'));
  });

  testWidgets('learned streets can be forgotten in the settings',
      (tester) async {
    late AppController controller;
    await tester.runAsync(() async {
      controller = await start(InMemorySecureKvStore());
      await controller.learnStreets(_seen(['ÖRNEK A SOKAK'])!);
    });
    await tester.pumpWidget(
      MaterialApp(home: PrivacyPage(controller: controller)),
    );
    await tester.pumpAndSettle();
    final forget = find.byTooltip('Sokakları unut');
    await tester.scrollUntilVisible(
      forget,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(forget);
    await tester.pumpAndSettle();
    expect(find.text('TARABYA, SARIYER'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(forget);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(find.text('TARABYA, SARIYER'), findsNothing);
    expect(controller.learnedStreets, isEmpty);
  });
}
