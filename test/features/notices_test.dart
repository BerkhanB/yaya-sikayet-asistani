import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/features/home/how_it_works.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_part_editors.dart';
import 'package:sikayet_uygulamasi/features/settings/privacy_page.dart';
import 'package:sikayet_uygulamasi/portals/portal_description.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';

void main() {
  final registry = PortalRegistry();

  testWidgets('the introduction says the app is not an official one',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HowItWorks())),
    );
    expect(find.textContaining('resmi bir devlet uygulaması değildir'),
        findsOneWidget);
  });

  test('only 112 tells to call in an emergency', () {
    for (final portal in registry.all) {
      expect(
        portal.warning,
        portal.id == 'ihbar_112' ? contains('112\'yi arayın') : isNull,
        reason: portal.id,
      );
    }
  });

  testWidgets('choosing an institution shows the 112 warning', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: QuickPortalPicker(
          available: [
            registry.byId('ihbar_112')!,
            registry.byId('besiktas_bel')!,
          ],
          selectedIds: const ['ihbar_112'],
          recommendedIds: const ['ihbar_112'],
          isParking: true,
          onMainRoad: false,
        ),
      ),
    );
    expect(find.textContaining('112\'yi arayın'), findsOneWidget);
  });

  testWidgets('the privacy text says the plate is read on the phone',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(secureStore: InMemorySecureKvStore());
    await tester.runAsync(controller.initialize);
    await tester.pumpWidget(
      MaterialApp(home: PrivacyPage(controller: controller)),
    );
    final button = find.byKey(const ValueKey('privacy_policy_btn'));
    await tester.scrollUntilVisible(
      button,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();

    Finder inDialog(String text) => find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining(text),
        );
    expect(inDialog('Plaka telefonda okunur'), findsOneWidget);
    expect(inDialog('bunun için hiçbir yere veri gönderilmez'), findsOneWidget);
    // Changed by the user's decision: the phone's address service is used after
    // permission, so the text must name Google and say how to switch it off.
    expect(
      inDialog('telefonunuzun adres servisine (çoğu telefonda Google)'),
      findsOneWidget,
    );
    expect(
      inDialog('Google adres servisini bu sayfadan kapatabilirsiniz'),
      findsOneWidget,
    );
    expect(inDialog('hiçbir kurumla bağlantısı yoktur'), findsOneWidget);
  });
}
