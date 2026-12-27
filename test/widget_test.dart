import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/main.dart';

void main() {
  testWidgets('App initializes with encrypted store and opens on the start screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(secureStore: InMemorySecureKvStore());
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Ana Sayfa'), findsOneWidget);
    expect(find.text('Geçmiş'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('Back button on Profil returns to the start screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(secureStore: InMemorySecureKvStore());
    await tester.runAsync(() => controller.initialize());

    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    // Switch to Profil tab
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Kişisel Profil'), findsOneWidget);

    // Tap app bar back button -> returns to the start screen instead of closing
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Yaya Şikayet Asistanı'), findsOneWidget);
  });
}
