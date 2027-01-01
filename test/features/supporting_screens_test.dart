import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sikayet_uygulamasi/app/app_controller.dart';
import 'package:sikayet_uygulamasi/app/app_theme.dart';
import 'package:sikayet_uygulamasi/data/history/history_search.dart';
import 'package:sikayet_uygulamasi/data/storage/secure_kv_store.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/main.dart';
import 'package:sikayet_uygulamasi/portals/portal_adapter.dart';
import 'package:sikayet_uygulamasi/portals/portal_description.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';
import 'package:sikayet_uygulamasi/features/shared/app_widgets.dart';
import 'package:sikayet_uygulamasi/features/shared/dialogs.dart';
import 'package:sikayet_uygulamasi/features/submission/portal_submission_parts.dart';

ComplaintRecord _record(
  String id, {
  required String templateId,
  required int day,
  String district = 'BEŞİKTAŞ',
  String street = '',
  List<String> plates = const [],
  String tracking = '',
  ComplaintStatus status = ComplaintStatus.submitted,
}) =>
    ComplaintRecord(
      id: id,
      createdAt: DateTime(2026, 12, day),
      templateId: templateId,
      templateTitle: 'Resmi başlık $id',
      category: 'x',
      district: district,
      street: street,
      plates: plates,
      description: 'Örnek başvuru metni $id',
      submissions: [
        PortalSubmission(
          portalId: 'ihbar_112',
          submittedAt: DateTime(2026, 12, day),
          trackingNumber: tracking,
          status: status,
        ),
      ],
    );

final _parking = _record(
  'park',
  templateId: 'sidewalk_parking_vehicle',
  day: 20,
  street: 'BÜYÜKDERE CADDESİ',
  plates: const ['34 ABC 123'],
  tracking: 'TK-77',
);
final _water = _record(
  'su',
  templateId: 'water_pooling_road_repair',
  day: 22,
  district: 'ŞİŞLİ',
  status: ComplaintStatus.resolved,
);

Future<AppController> _start(
  WidgetTester tester, {
  UserProfile profile = const UserProfile(),
  bool withDraft = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = AppController(secureStore: InMemorySecureKvStore());
  await tester.runAsync(() async {
    await controller.profileRepo.save(profile);
    for (final record in [_parking, _water]) {
      await controller.historyRepo.add(record);
    }
    if (withDraft) {
      await controller.draftRepo.save(
        ComplaintDraft(
          templateId: 'sidewalk_cleaning',
          neighborhood: 'BEBEK',
          userNote: 'Not',
        ),
      );
    }
    await controller.initialize();
  });
  await tester.pumpWidget(SikayetUygulamasiApp(controller: controller));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  test('history is found by topic, address, plate and tracking number', () {
    bool finds(String query) =>
        HistorySearch.matches(_parking, query, topicLabel: 'Kaldırıma park');
    for (final query in [
      '',
      'kaldirima',
      'büyükdere beşiktaş',
      '34 abc 123',
      '34abc123',
      'tk-77',
    ]) {
      expect(finds(query), isTrue, reason: query);
    }
    expect(finds('büyükdere kadıköy'), isFalse);
    expect(finds('34 ABC 124'), isFalse);
  });

  testWidgets('history is searched and filtered by state', (tester) async {
    await _start(tester, withDraft: true);
    await _tap(tester, find.text('Geçmiş'));
    final parking = find.text('Kaldırıma park');
    final water = find.text('Su birikintisi, bozuk kaldırım');
    final draft = find.text('Kaldırım temizliği');
    expect(parking, findsOneWidget);
    expect(water, findsOneWidget);
    expect(draft, findsOneWidget);
    expect(find.text('Taslak'), findsNWidgets(2)); // filter and card
    // Long texts are only in the detail.
    expect(find.textContaining('Örnek başvuru metni'), findsNothing);

    await _tap(tester, find.widgetWithText(ChoiceChip, 'Çözüldü'));
    expect(parking, findsNothing);
    expect(water, findsOneWidget);
    expect(draft, findsNothing);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Taslak'));
    expect(water, findsNothing);
    expect(draft, findsOneWidget);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Tümü'));
    await tester.enterText(find.byType(TextField), '34abc123');
    await tester.pumpAndSettle();
    expect(parking, findsOneWidget);
    expect(water, findsNothing);
    await tester.enterText(find.byType(TextField), 'yok böyle bir şey');
    await tester.pumpAndSettle();
    expect(find.text('Uygun kayıt yok'), findsOneWidget);
  });

  testWidgets('a message is low on the page, but never over the main button',
      (tester) async {
    Future<Rect> message(Widget Function(Widget show) page) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.light,
          home: page(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showMessage(context, 'Kaydedildi.'),
                child: const Text('Göster'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Göster'));
      await tester.pumpAndSettle();
      return tester.getRect(
        find.ancestor(
          of: find.text('Kaydedildi.'),
          matching: find.byType(Material),
        ).first,
      );
    }

    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final plain = await message(
      (show) => AppPage(title: 'Sayfa', children: [show]),
    );
    expect(screen.height - plain.bottom, inInclusiveRange(0, 24));

    final withButton = await message(
      (show) => AppPage(
        title: 'Sayfa',
        bottom: FilledButton(onPressed: () {}, child: const Text('Kaydet')),
        children: [show],
      ),
    );
    final button = tester.getRect(find.widgetWithText(FilledButton, 'Kaydet'));
    expect(button.top - withButton.bottom, inInclusiveRange(0, 36));

    // The start page: just above the round camera button.
    final home = await message(
      (show) => Scaffold(
        body: show,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: const SizedBox.square(
          dimension: 76,
          child: FloatingActionButton(onPressed: null),
        ),
        bottomNavigationBar: const SizedBox(height: 80),
      ),
    );
    final camera = tester.getRect(find.byType(FloatingActionButton));
    expect(camera.top - home.bottom, inInclusiveRange(0, 24));
  });

  testWidgets('a message with a button goes away by itself', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMessage(
                context,
                'Adres yazıldı.',
                action: SnackBarAction(label: 'Geri al', onPressed: () {}),
              ),
              child: const Text('Göster'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Göster'));
    await tester.pumpAndSettle();
    expect(find.text('Geri al'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Geri al'), findsNothing);
  });

  testWidgets('several applications show which one is saved and which is open',
      (tester) async {
    final registry = PortalRegistry();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PortalProgress(
            portals: [
              for (final id in ['ihbar_112', 'besiktas_bel', 'cimer'])
                registry.byId(id)!,
            ],
            current: 1,
          ),
        ),
      ),
    );
    final states = [
      for (final icon in tester.widgetList<Icon>(find.byType(Icon)))
        icon.semanticLabel,
    ];
    expect(states, ['Kaydedildi', 'Şu an açık', 'Sırada']);
  });

  testWidgets('a record changes in its detail and is deleted only after a yes',
      (tester) async {
    final controller = await _start(tester);
    await _tap(tester, find.text('Geçmiş'));
    await _tap(tester, find.text('Kaldırıma park'));
    expect(find.text('Takip no: TK-77'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Çözüldü işaretle'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(find.text('Açık yap'), findsOneWidget);

    await _tap(tester, find.text('Sil'));
    await _tap(tester, find.text('Vazgeç'));
    expect(controller.history, hasLength(2));
    await _tap(tester, find.text('Sil'));
    await tester.tap(find.text('Sil').last);
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(controller.history.map((r) => r.id), ['su']);
    expect(find.text('Başvurularım'), findsOneWidget);
  });

  testWidgets('a settings page asks before changes are lost', (tester) async {
    final controller = await _start(
      tester,
      profile: const UserProfile(
        firstName: 'Deniz',
        lastName: 'Yılmaz',
        identityNumber: '10000000146',
        phoneNumber: '5321234567',
      ),
    );
    await _tap(tester, find.byTooltip('Ayarlar'));
    Future<void> rename(String name) async {
      await _tap(tester, find.text('Kişisel bilgiler'));
      await tester.enterText(find.widgetWithText(TextFormField, 'Ad *'), name);
      await _back(tester);
    }

    const question = 'Değişiklikler kaydedilsin mi?';
    await rename('Deniz');
    expect(find.text(question), findsNothing);

    await rename('Yeni');
    expect(find.text(question), findsOneWidget);
    await _tap(tester, find.text('Kaydetme'));
    expect(controller.profile.firstName, 'Deniz');
    expect(find.text('Veri yönetimi'), findsOneWidget);

    // What cannot be saved keeps the page open and says why.
    await rename('');
    await tester.tap(find.text('Kaydet').last);
    await tester.pumpAndSettle();
    expect(find.text('Zorunlu'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Ad *'), 'Yeni');
    await _back(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Kaydet').last);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(controller.profile.firstName, 'Yeni');
    // Only this page's part of the profile changed.
    expect(controller.profile.identityNumber, '10000000146');
  });

  testWidgets('a privacy switch counts at once', (tester) async {
    final controller = await _start(tester);
    await _tap(tester, find.byTooltip('Ayarlar'));
    await _tap(tester, find.text('Gizlilik ve izinler'));
    expect(controller.profile.allowExternalGeocoding, isFalse);
    expect(find.text('Google adres servisini kapat'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('Harita ve adres bulma'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(controller.profile.allowExternalGeocoding, isTrue);

    // Allowed lookup uses the phone's service until it is switched off.
    expect(controller.profile.usePhoneAddressService, isTrue);
    await tester.runAsync(() async {
      await tester.tap(find.text('Google adres servisini kapat'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
    expect(controller.profile.usePhoneAddressService, isFalse);
    expect(controller.profile.allowExternalGeocoding, isTrue);
    await _back(tester);
    expect(find.text('Veri yönetimi'), findsOneWidget);
  });

  testWidgets('how it works is shown once and stays in the help',
      (tester) async {
    final controller = await _start(tester);
    await _tap(tester, find.text('Anladım'));
    expect(find.text('Nasıl çalışır?'), findsNothing);
    await _tap(tester, find.byTooltip('Ayarlar'));
    await _tap(tester, find.text('Yardım'));
    expect(find.text('Nasıl çalışır?'), findsOneWidget);
    expect(find.text('Anladım'), findsNothing);
    final licences = find.text('Açık kaynak lisansları');
    await tester.ensureVisible(licences);
    await _tap(tester, licences);
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.textContaining('GPL-3.0. Kaynak kodu:'), findsOneWidget);
    await tester.runAsync(controller.initialize);
    expect(controller.showsIntro, isFalse);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('every page fits a small phone with large text, ${mode.name}',
        (tester) async {
      final controller = await _start(tester, withDraft: true);
      await controller.theme.select(mode);
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      // A layout overflow fails the test on its own.
      await _tap(tester, find.text('Geçmiş'));
      await tester.scrollUntilVisible(
        find.text('Kaldırıma park'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(tester, find.text('Kaldırıma park'));
      expect(find.text('Başvuru detayı'), findsOneWidget);
      await _back(tester);
      await _tap(tester, find.byTooltip('Ayarlar'));
      for (final page in [
        'Kişisel bilgiler',
        'Varsayılan adres',
        'Gizlilik ve izinler',
        'Görünüm',
        'Veri yönetimi',
        'Yardım',
      ]) {
        await _tap(tester, find.text(page));
        expect(find.byType(NavigationBar), findsNothing, reason: page);
        await _back(tester);
      }
    });
  }

  testWidgets('equally frequent topics: the last used one comes first',
      (tester) async {
    final controller = await _start(tester);
    expect(
      controller
          .mostUsedTemplates(limit: 2)
          .map((t) => t.id),
      ['water_pooling_road_repair', 'sidewalk_parking_vehicle'],
    );
  });

  test('every institution says why, how and with which sign-in', () {
    final registry = PortalRegistry();
    for (final portal in registry.all) {
      for (final isParking in [true, false]) {
        expect(portal.reasonFor(isParking: isParking), isNotEmpty);
      }
      final method = portal.submissionMethod(opensAutofill: true);
      expect(
        method.contains('WhatsApp'),
        portal.isWhatsAppChannel,
        reason: portal.id,
      );
      if (portal.authMode == PortalAuthMode.edevletManual) {
        expect(portal.signIn, contains('e-Devlet'));
      }
      // The web version opens the site only.
      expect(
        portal.submissionMethod(opensAutofill: false),
        isNot(contains('otomatik')),
      );
    }
    expect(registry.byId('cimer')!.signIn, contains('e-Devlet'));
  });

  testWidgets('names on screen leave the official titles as they were',
      (tester) async {
    final controller = await _start(tester);
    for (final topic in controller.templates) {
      expect(topic.label, isNotEmpty);
      expect(topic.label, isNot(topic.title));
    }
    final parking = controller.templateById('sidewalk_parking_vehicle')!;
    // Sent to e-Devlet as the subject.
    expect(parking.shortTitle, 'Kaldırıma Park');
  });
}
