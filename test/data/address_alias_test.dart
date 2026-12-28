import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/address_alias.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/features/settings/privacy_page.dart';

ComplaintDraft _draft({String neighborhood = 'NİSBETİYE'}) => ComplaintDraft(
      templateId: 'x',
      observedAt: DateTime(2026, 12, 28),
      city: 'İSTANBUL',
      district: 'BEŞİKTAŞ',
      neighborhood: neighborhood,
      street: 'Örnek Yeri Sk',
    );

AddressAlias? _approved({
  String level = 'street',
  String name = 'ÖRNEK YERİ SOKAK',
  String official = 'ÖRNEKLER SOKAK',
}) =>
    AddressAlias.approvedFor(
      _draft(),
      level: level,
      name: name,
      official: official,
      at: DateTime(2026, 12, 28),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppController> start(InMemorySecureKvStore store) async {
    final controller = AppController(secureStore: store);
    await controller.initialize();
    return controller;
  }

  List<Object?> names(AppController controller, ComplaintDraft draft) =>
      controller.addressNamesFor(draft)['same'] as List<Object?>;

  const approved = {'name': 'ÖRNEK YERİ SOKAK', 'official': 'ÖRNEKLER SOKAK'};
  const builtIn = {
    'name': 'NİSPETİYE CADDESİ',
    'official': 'NİSBETİYE CADDESİ',
  };

  test('an approved name is kept for its own neighbourhood until it is wiped',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemorySecureKvStore();
    final controller = await start(store);
    expect(names(controller, _draft()), [builtIn]);

    await controller.rememberAddressAlias(_approved()!);
    // After a restart, too.
    final later = await start(store);
    expect(names(later, _draft()), [approved, builtIn]);
    expect(names(later, _draft(neighborhood: 'BEBEK')), isEmpty);
    expect(later.addressNamesFor(_draft())['abbreviations'],
        containsPair('DR', 'DOKTOR'));

    await later.wipeAllLocalData();
    expect((await start(store)).addressAliases, isEmpty);
    expect(later.addressAliases, isEmpty);
  });

  test('a page can only name the address of this complaint', () {
    expect(_approved(), isNotNull);
    expect(_approved(name: 'BAŞKA SOKAK'), isNull);
    expect(_approved(level: 'phone'), isNull);
    expect(_approved(official: ' '), isNull);
    expect(_approved(official: 'A' * 121), isNull);
  });

  testWidgets('a remembered name can be forgotten in the settings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    late AppController controller;
    await tester.runAsync(() async {
      controller = await start(InMemorySecureKvStore());
      await controller.rememberAddressAlias(_approved()!);
    });
    await tester.pumpWidget(
      MaterialApp(home: PrivacyPage(controller: controller)),
    );
    await tester.pumpAndSettle();
    final forget = find.byTooltip('Adres adını unut');
    await tester.scrollUntilVisible(
      forget,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(forget);
    await tester.pumpAndSettle();
    expect(find.text('ÖRNEKLER SOKAK'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(forget);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(find.text('ÖRNEKLER SOKAK'), findsNothing);
    expect(controller.addressAliases, isEmpty);
  });
}
