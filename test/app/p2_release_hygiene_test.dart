import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_address_editor.dart';
import 'package:sikayet_uygulamasi/features/settings/privacy_page.dart';
import 'package:sikayet_uygulamasi/main.dart';

class _MemProfileRepo implements ProfileRepository {
  UserProfile value;
  _MemProfileRepo(this.value);

  @override
  Future<void> clear() async => value = const UserProfile();

  @override
  Future<UserProfile> load() async => value;

  @override
  Future<void> save(UserProfile profile) async => value = profile;
}

class _MemHistoryRepo implements HistoryRepository {
  @override
  Future<void> add(ComplaintRecord record) async {}

  @override
  Future<void> clearAll() async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<String> exportJson() async => '[]';

  @override
  Future<int> importJson(String rawJson) async => 0;

  @override
  Future<List<ComplaintRecord>> loadAll() async => const [];

  @override
  Future<void> update(ComplaintRecord record) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('S-25: pubspec description, Android signing config, and adaptive icon exist',
      () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('A new Flutter project.')));
    expect(pubspec, contains('flutter_localizations'));

    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('key.properties'));
    expect(gradle, isNot(contains('signingConfigs.getByName("debug")')));

    expect(
      File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml')
          .existsSync(),
      isTrue,
    );
    expect(
      File('android/app/src/main/res/drawable/ic_launcher_foreground.xml')
          .existsSync(),
      isTrue,
    );
    // The background is a drawing (paving stones), no longer one colour.
    expect(
      File('android/app/src/main/res/drawable/ic_launcher_background.xml')
          .existsSync(),
      isTrue,
    );
  });

  testWidgets('S-30: SikayetUygulamasiApp configures tr_TR localization delegates',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      profileRepo: _MemProfileRepo(const UserProfile()),
      historyRepo: _MemHistoryRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.locale, const Locale('tr', 'TR'));
    expect(app.supportedLocales, contains(const Locale('tr', 'TR')));
    expect(
      app.localizationsDelegates,
      contains(GlobalMaterialLocalizations.delegate),
    );
    expect(app.localizationsDelegates!.length, greaterThanOrEqualTo(3));
  });

  testWidgets('S-25 & S-30: PrivacyPage opens privacy dialog and shows OSM attribution',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      profileRepo: _MemProfileRepo(const UserProfile()),
      historyRepo: _MemHistoryRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(
      MaterialApp(home: PrivacyPage(controller: controller)),
    );
    await tester.pumpAndSettle();

    final osmText = find.textContaining('© OpenStreetMap katkıda bulunanlar');
    await tester.scrollUntilVisible(
      osmText,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(osmText, findsOneWidget);

    final privacyBtn = find.byKey(const ValueKey('privacy_policy_btn'));
    await tester.scrollUntilVisible(
      privacyBtn,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(privacyBtn);
    await tester.pumpAndSettle();

    expect(find.text('Gizlilik ve veri politikası'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('AES-256-GCM'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Kapat'));
    await tester.pumpAndSettle();
  });

  testWidgets('S-30: address editor shows OSM attribution when external geocoding is enabled',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      secureStore: InMemorySecureKvStore(),
      profileRepo: _MemProfileRepo(
        const UserProfile(allowExternalGeocoding: true),
      ),
      historyRepo: _MemHistoryRepo(),
    );
    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(
      MaterialApp(
        home: QuickAddressEditor(
          controller: controller,
          initial: null,
          coordinatesAreUncertain: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final attr = find.textContaining('© OpenStreetMap katkıda bulunanlar');
    await tester.scrollUntilVisible(
      attr,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(attr, findsOneWidget);
  });
}
