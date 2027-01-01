import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/core/geo/turkish_cities.dart';
import 'package:sikayet_uygulamasi/data/templates/keyword_template_matcher.dart';
import 'package:sikayet_uygulamasi/data/templates/template_engine.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_template.dart';
import 'package:sikayet_uygulamasi/portals/portal_registry.dart';

void main() {
  late List<ComplaintTemplate> templates;
  late TemplateEngine engine;
  late KeywordTemplateMatcher matcher;

  setUpAll(() {
    final raw =
        File('assets/templates/pedestrian_templates.json').readAsStringSync();
    final decoded = jsonDecode(raw) as List<dynamic>;
    templates = decoded
        .map((e) => ComplaintTemplate.fromJson(e as Map<String, dynamic>))
        .toList();
    engine = TemplateEngine();
    matcher = KeywordTemplateMatcher();
  });

  group('pedestrian_templates.json integrity', () {
    test(
        'preserves all 9 legacy ids, has 17 unique templates, valid portals & groups, and < 750 char municipal bodies',
        () {
      expect(templates.length, 17);
      const legacyIds = {
        'sidewalk_parking_vehicle',
        'sidewalk_occupation_business',
        'construction_missing_pedestrian_path',
        'sidewalk_bollard_request',
        'crosswalk_request',
        'water_pooling_road_repair',
        'sidewalk_cleaning',
        'accessibility_ramp_issue',
        'street_lighting_safety',
      };
      final ids = <String>{};
      const validPortals = {
        'besiktas_bel',
        'ihbar_112',
        kMetropolitanPortal,
      };
      final validGroupIds = kTemplateGroups.map((g) => g.id).toSet();

      for (final t in templates) {
        expect(ids.add(t.id), isTrue, reason: 'Duplicate id ${t.id}');
        expect(t.keywords.length, greaterThanOrEqualTo(4));
        expect(t.defaultPortals, isNotEmpty);
        expect(t.groupIds, isNotEmpty, reason: 'Missing groupIds in ${t.id}');
        for (final g in t.groupIds) {
          expect(validGroupIds.contains(g), isTrue, reason: 'Invalid group $g');
        }
        for (final p in t.defaultPortals) {
          expect(validPortals.contains(p), isTrue);
        }
        // Municipal raw bodyTemplate must stay strictly under 750 characters.
        expect(
          t.bodyTemplate.length,
          lessThan(750),
          reason: '${t.id} bodyTemplate is ${t.bodyTemplate.length} chars (>= 750)',
        );
        // Flat-HTML safe structured markers + 3071 petition right citation.
        expect(t.bodyTemplate, contains('OLAY:'));
        expect(t.bodyTemplate, contains('HUKUKİ DAYANAK:'));
        expect(t.bodyTemplate, contains('TALEP:'));
        expect(t.bodyTemplate, contains('3071'));

        if (t.defaultPortals.contains('ihbar_112')) {
          final short112 = t.portalBodyTemplates['ihbar_112'];
          expect(short112, isNotNull, reason: 'Missing ihbar_112 short body in ${t.id}');
          expect(short112!.length, lessThan(320));
          expect(short112.contains('3071'), isFalse);
        }
      }

      for (final legacy in legacyIds) {
        expect(ids.contains(legacy), isTrue, reason: 'Missing legacy id $legacy');
      }

      // Cross-group check: vehicle parking must appear under BOTH hatali_park and kaldirim_isgali.
      final parkTpl =
          templates.firstWhere((t) => t.id == 'sidewalk_parking_vehicle');
      expect(parkTpl.groupIds, containsAll(['hatali_park', 'kaldirim_isgali']));
      expect(parkTpl.defaultPortals, ['ihbar_112']);
      // S-31: replaced legacy Beşiktaş-only allowedPortalIds with PortalRegistry
      final registry = PortalRegistry();
      final parkPortalIds = registry
          .availablePortalsFor(
            template: parkTpl,
            city: 'İSTANBUL',
            district: 'BEŞİKTAŞ',
          )
          .map((p) => p.id)
          .toList();
      expect(parkPortalIds, containsAll(['ihbar_112', 'besiktas_bel']));

      // Non-112 templates (e.g. crosswalk request) must NOT offer ihbar_112.
      final crosswalkTpl =
          templates.firstWhere((t) => t.id == 'crosswalk_request');
      expect(crosswalkTpl.supports112, isFalse);
      final crosswalkPortalIds = registry
          .availablePortalsFor(
            template: crosswalkTpl,
            city: 'İSTANBUL',
            district: 'BEŞİKTAŞ',
          )
          .map((p) => p.id)
          .toList();
      expect(crosswalkPortalIds, isNot(contains('ihbar_112')));
      expect(crosswalkPortalIds, contains('besiktas_bel'));
    });

    test('every detail has its own request where the text asks for one', () {
      for (final t in templates) {
        final asks = t.bodyTemplate.contains('{talep_aksiyonu}');
        for (final option in t.subOptions) {
          expect(
            option.actionText.isNotEmpty,
            asks,
            reason: '${t.id} / ${option.id}',
          );
          final text = engine.render(
            template: t,
            draft: ComplaintDraft(
              templateId: t.id,
              selectedSubOptionId: option.id,
              observedAt: DateTime(2026, 12, 26, 15, 30),
            ),
          );
          expect(text, contains(option.text));
          // Without a plate the text is about one car.
          final request = option.actionText
              .replaceAll('{arac:aracın|araçların}', 'aracın');
          expect(text, contains(request));
          expect(text, isNot(contains('{')));
        }
      }
    });

    test('the three pavement and signal topics never ask for a plate or 112',
        () {
      for (final id in const [
        'sidewalk_fixed_obstacle',
        'sidewalk_overhead_hazard',
        'pedestrian_signal_fault',
      ]) {
        final t = templates.firstWhere((t) => t.id == id);
        expect(t.requiresPlate, isFalse, reason: id);
        expect(t.supports112, isFalse, reason: id);
        expect(t.isParkingTemplate, isFalse, reason: id);
        expect(t.bodyTemplate, isNot(contains('plaka')), reason: id);
        expect(t.bodyTemplate, isNot(contains('{arac')), reason: id);
        // The user measured nothing, so no size is told as what happened.
        final incident = t.bodyTemplate.split('HUKUKİ DAYANAK').first;
        for (final text in [incident, ...t.subOptions.map((o) => o.text)]) {
          expect(text, isNot(matches(RegExp(r'\d+ ?cm'))), reason: id);
        }
      }
    });

    test('only a place with constant parking asks for bollards', () {
      final t = templates.firstWhere((t) => t.id == 'sidewalk_parking_vehicle');
      String render(String option) => engine.render(
            template: t,
            draft: ComplaintDraft(
              templateId: t.id,
              selectedSubOptionId: option,
              observedAt: DateTime(2026, 12, 26, 15, 30),
            ),
          );
      expect(render('on_sidewalk'), isNot(contains('duba')));
      expect(render('chronic_needs_bollard'), contains('koruyucu duba'));
      // Was printed into the official text as a note to oneself.
      expect(render('chronic_needs_bollard'), isNot(contains('kronik')));
    });

    test('each overhead hazard asks for what solves it', () {
      final t = templates.firstWhere((t) => t.id == 'sidewalk_overhead_hazard');
      String request(String option) => engine
          .render(
            template: t,
            draft: ComplaintDraft(
              templateId: t.id,
              selectedSubOptionId: option,
              observedAt: DateTime(2026, 12, 26, 15, 30),
            ),
          )
          .split('TALEP:')
          .last;
      expect(request('low_awning_sign'), contains('220 cm'));
      expect(request('ac_unit_obstacle'), contains('su damlatmasının önlenmesini'));
      expect(request('protruding_fixture'), contains('geri çekilmesini'));
      for (final option in ['ac_unit_obstacle', 'protruding_fixture']) {
        expect(request(option), isNot(contains('220')));
      }
    });

    test('a province without a büyükşehir is not told about its laws', () {
      final metropolitan = RegExp('5216|UKOME|AYKOME|Koord\\.|[Bb]üyükşehir');
      for (final t in templates) {
        for (final phrase in t.elsewhere.keys) {
          expect(t.bodyTemplate, contains(phrase), reason: t.id);
        }
        String render(String city) => engine.render(
              template: t,
              draft: ComplaintDraft(
                templateId: t.id,
                city: city,
                district: 'MERKEZ',
                observedAt: DateTime(2026, 12, 26, 15, 30),
              ),
            );
        expect(render('BOLU'), isNot(contains(metropolitan)), reason: t.id);
        expect(
          render('İSTANBUL').contains(metropolitan),
          t.elsewhere.isNotEmpty,
          reason: t.id,
        );
      }
    });

    test('30 provinces have a büyükşehir belediyesi', () {
      expect(kTurkishCities.where(hasMetropolitanMunicipality), hasLength(30));
      expect(hasMetropolitanMunicipality('İzmir'), isTrue);
      expect(hasMetropolitanMunicipality('ÇANAKKALE'), isFalse);
    });

    test('another problem at the same place is never called the same one', () {
      final t = templates.firstWhere((t) => t.id == 'sidewalk_fixed_obstacle');
      ComplaintRecord earlier(String templateId) => ComplaintRecord(
            id: templateId,
            createdAt: DateTime(2026, 11, 3),
            portalId: 'ihbar_112',
            trackingNumber: 'T-1',
            templateId: templateId,
            templateTitle: 'Örnek',
            category: t.category,
            description: 'Örnek',
          );
      String render(String earlierTopic) => engine.render(
            template: t,
            draft: ComplaintDraft(templateId: t.id),
            referencedRecords: [earlier(earlierTopic)],
          );
      final other = render('sidewalk_parking_vehicle');
      expect(other, contains('başka konuda başvuru yapılmıştır: 03.11.2026'));
      expect(other, isNot(contains('sorun devam etmektedir')));
      expect(render(t.id), contains('sorun devam etmektedir'));
    });

    test('tree roots ask for a repair, not for pruning', () {
      final t =
          templates.firstWhere((t) => t.id == 'sidewalk_overgrown_vegetation');
      final request = engine
          .render(
            template: t,
            draft: ComplaintDraft(
              templateId: t.id,
              selectedSubOptionId: 'roots_slippery_leaves',
              observedAt: DateTime(2026, 12, 26, 15, 30),
            ),
          )
          .split('TALEP:')
          .last;
      expect(request, contains('onarım'));
      expect(request, isNot(contains('budama')));
    });

    test('renders cleanly with empty optional fields (no leftover braces)', () {
      for (final t in templates) {
        final draft = ComplaintDraft(
          templateId: t.id,
          neighborhood: 'ABBASAĞA',
          observedAt: DateTime(2026, 12, 26, 15, 30),
        );
        final rendered = engine.render(template: t, draft: draft);
        expect(rendered.contains('{'), isFalse, reason: 'Leftover { in ${t.id}');
        expect(rendered.contains('}'), isFalse, reason: 'Leftover } in ${t.id}');
        expect(rendered.contains('\n\n\n'), isFalse);
        expect(rendered, contains('ABBASAĞA Mahallesi'));
        expect(rendered, contains('26.12.2026 15:30'));

        // The citizen says what they saw themselves, whatever the detail; only
        // an authority "tespit eder".
        for (final option in t.subOptions) {
          final incident = engine
              .render(
                template: t,
                draft: draft.copyWith(selectedSubOptionId: option.id),
              )
              .split('\n\n')
              .first;
          final reason = '${t.id}/${option.id}: $incident';
          expect('gördüm'.allMatches(incident), hasLength(1), reason: reason);
          expect(incident, isNot(contains('tespit')), reason: reason);
          expect(incident, isNot(matches(r'(dır|dir|dur|dür|tadır|tedir) gördüm')),
              reason: reason);
        }

        if (t.portalBodyTemplates.containsKey('ihbar_112')) {
          final short112 = engine.render(
            template: t,
            draft: draft,
            portalId: 'ihbar_112',
          );
          expect(short112.contains('{'), isFalse);
          expect(short112.contains('}'), isFalse);
          expect(short112, contains('ABBASAĞA Mahallesi'));
          // Citizen's own words since 2026-12-28: "… aracın … gördüm".
          expect(short112, contains('bir aracın'));
          expect(short112, contains('gördüm'));
        }
      }
    });

    test('renders 112 short text with plate + optional brand/color cleanly', () {
      final parkRamp =
          templates.firstWhere((t) => t.id == 'sidewalk_parking_ramp');
      final draft = ComplaintDraft(
        templateId: parkRamp.id,
        selectedSubOptionId: 'in_front_of_ramp',
        neighborhood: 'SİNANPAŞA',
        street: 'Barbaros Bulvarı',
        detectedPlates: const ['34 ABC 123'],
        vehicleDescription: 'beyaz Fiat Egea',
        userNote: 'Geçiş tamamen kapalı',
        observedAt: DateTime(2026, 12, 26, 10, 15),
      );
      final map = engine.renderAllPortals(template: parkRamp, draft: draft);
      final text112 = map['ihbar_112']!;
      final textBel = map['besiktas_bel']!;

      expect(text112, contains('34 ABC 123 plakalı beyaz Fiat Egea aracın'));
      expect(text112, contains('engelli rampasının önüne'));
      expect(text112, contains('Geçiş tamamen kapalı.'));
      expect(text112.contains('HUKUKİ DAYANAK'), isFalse);

      expect(textBel, contains('HUKUKİ DAYANAK:'));
      expect(textBel, contains('34 ABC 123 plakalı beyaz Fiat Egea aracın'));
      expect('34 ABC 123'.allMatches(textBel), hasLength(1));
      expect(textBel, isNot(contains('Tespit Edilen')));
      expect(textBel, contains('3071'));
    });

    test('one car or several: every word about them follows the count', () {
      String text(String id, List<String> plates, {String? portal}) {
        final template = templates.firstWhere((t) => t.id == id);
        return engine.render(
          template: template,
          draft: ComplaintDraft(templateId: id, detectedPlates: plates),
          portalId: portal,
        );
      }

      const two = ['34 ABC 123', '06 XY 456'];
      final parking = templates.where((t) => t.isParkingTemplate);
      expect(parking, hasLength(3));
      for (final t in parking) {
        for (final portal in [null, 'ihbar_112']) {
          for (final plates in [
            const <String>[],
            ['34 ABC 123'],
          ]) {
            expect(text(t.id, plates, portal: portal), isNot(contains('araçlar')));
          }
          final several = text(t.id, two, portal: portal);
          expect(several, contains('34 ABC 123, 06 XY 456 plakalı araçların'));
          expect(several, isNot(matches(RegExp(r'\b[Aa]rac(ın|a)\b'))));
        }
      }
      expect(
        text('sidewalk_parking_vehicle', two),
        contains('araçların kaldırılmasını'),
      );
      expect(
        text('sidewalk_parking_vehicle', ['34 ABC 123']),
        contains('aracın kaldırılmasını'),
      );
      expect(text('sidewalk_parking_ramp', two), contains('TALEP: Araçlara idari'));
      expect(
        text('sidewalk_parking_ramp', ['34 ABC 123']),
        contains('TALEP: Araca idari'),
      );
    });

    test('no text leaves singular or plural open, as in "plaka(lar)"', () {
      final ending = RegExp(r'[a-zçğıöşü]\(l[ae]r[ıi]?[a-zçğıöşü]*\)');
      expect('plaka(lar), kurum(ları), skuter(ler)', contains(ending));
      final files = [
        ...Directory('lib').listSync(recursive: true),
        ...Directory('assets/adapters').listSync(),
        ...Directory('assets/templates').listSync(),
      ].whereType<File>();
      expect(files, isNotEmpty);
      for (final file in files) {
        expect(file.readAsStringSync(), isNot(contains(ending)), reason: file.path);
      }
    });

    test('building sites are first the district\'s job, also on an ana arter', () {
      final site = templates
          .firstWhere((t) => t.id == 'construction_missing_pedestrian_path');
      // Before a detail is chosen the text is about a building site.
      expect(site.isDistrictMatter(''), isTrue);
      expect(site.isDistrictMatter('active_construction'), isTrue);
      expect(site.isDistrictMatter('demolition_site'), isTrue);
      // The metropolitan municipality permits digging on its own roads.
      expect(site.isDistrictMatter('utility_excavation'), isFalse);
      for (final t in templates.where((t) => t != site)) {
        for (final id in ['', ...t.subOptions.map((o) => o.id)]) {
          expect(t.isDistrictMatter(id), isFalse, reason: '${t.id} $id');
        }
      }
    });

    test('substitutes subOptions for sidewalk vs roadside water pooling', () {
      final water =
          templates.firstWhere((t) => t.id == 'water_pooling_road_repair');
      final sidewalkDraft = ComplaintDraft(
        templateId: water.id,
        selectedSubOptionId: 'sidewalk_puddle',
        neighborhood: 'ABBASAĞA',
        observedAt: DateTime(2026, 12, 26, 9, 0),
      );
      final roadsideDraft = sidewalkDraft.copyWith(
        selectedSubOptionId: 'roadside_puddle',
      );

      final sidewalkText = engine.render(template: water, draft: sidewalkDraft);
      final roadsideText = engine.render(template: water, draft: roadsideDraft);

      expect(sidewalkText, contains('yaya kaldırımı üzerinde yoğun su birikintisi'));
      expect(roadsideText, contains('kaldırım yanındaki taşıt yolunda yoğun su biriktiğini'));
    });

    test('includes GPS coordinates in konum_satiri when available and enabled',
        () {
      final park =
          templates.firstWhere((t) => t.id == 'sidewalk_parking_vehicle');
      final withGps = ComplaintDraft(
        templateId: park.id,
        neighborhood: 'ABBASAĞA',
        street: 'Bağdat Caddesi',
        latitude: 41.078951,
        longitude: 29.011942,
        locationSource: LocationSource.exif,
        observedAt: DateTime(2026, 12, 26, 11, 20),
      );

      final belWithGps = engine.render(template: park, draft: withGps);
      final s112WithGps = engine.render(
        template: park,
        draft: withGps,
        portalId: 'ihbar_112',
      );
      expect(belWithGps, contains('(GPS: 41.07895, 29.01194)'));
      expect(s112WithGps, contains('(GPS: 41.07895, 29.01194)'));

      final optOut = withGps.copyWith(includeCoordinatesInText: false);
      expect(
        engine.render(template: park, draft: optOut).contains('GPS:'),
        isFalse,
      );
      expect(
        engine
            .render(template: park, draft: optOut, portalId: 'ihbar_112')
            .contains('GPS:'),
        isFalse,
      );
    });
  });

  group('KeywordTemplateMatcher', () {
    test('ranks sidewalk vehicle parking first for parked car note', () async {
      final ranked = await matcher.rankTemplates(
        'Kaldırıma araba park etmiş geçilmiyor',
        templates,
        hasPlate: true,
      );
      expect(ranked.first.template.id, 'sidewalk_parking_vehicle');
    });

    test('ranks ramp parking first for engelli rampası önüne park note',
        () async {
      final ranked = await matcher.rankTemplates(
        'Engelli rampası önüne araç park etmiş sarı çizgi kapalı',
        templates,
        hasPlate: true,
      );
      expect(ranked.first.template.id, 'sidewalk_parking_ramp');
    });

    test('ranks water pooling first for rain puddle note', () async {
      final ranked = await matcher.rankTemplates(
        'Yağmur yağınca yolda su birikiyor mazgal tıkalı araçlar su sıçratıyor',
        templates,
      );
      expect(ranked.first.template.id, 'water_pooling_road_repair');
    });

    test('ranks metal bollard first for duba request', () async {
      final ranked = await matcher.rankTemplates(
        'Araçlar sürekli kaldırıma çıkıyor metal duba takılmasını istiyoruz',
        templates,
      );
      expect(ranked.first.template.id, 'sidewalk_bollard_request');
    });

    test('ranks construction missing pedestrian path first for şantiye note',
        () async {
      final ranked = await matcher.rankTemplates(
        'İnşaat şantiye önünde kaldırım kapalı yaya yolu yok taşıt yolundan yürüyoruz',
        templates,
      );
      expect(ranked.first.template.id, 'construction_missing_pedestrian_path');
    });

    test('ranks scooter occupation first for e-skuter note', () async {
      final ranked = await matcher.rankTemplates(
        'Kaldırıma elektrikli skuter martı bırakmışlar engel oluyor',
        templates,
      );
      expect(ranked.first.template.id, 'sidewalk_occupation_scooter');
    });

    test('ranks fall hazard first for open manhole / guardrail note', () async {
      final ranked = await matcher.rankTemplates(
        'Açık rögar kırık kapak düşme tehlikesi var korkuluk yok',
        templates,
      );
      expect(ranked.first.template.id, 'pedestrian_fall_hazard');
    });

    test('ranks overgrown vegetation first for overhanging branch note',
        () async {
      final ranked = await matcher.rankTemplates(
        'Ağaç dalları budama yapılmamış lambayı kapatıyor baş çarpıyor',
        templates,
      );
      expect(ranked.first.template.id, 'sidewalk_overgrown_vegetation');
    });

    for (final (note, id) in const [
      (
        'Kaldırımın ortasında reklam panosu ve elektrik kutusu var',
        'sidewalk_fixed_obstacle',
      ),
      (
        'Dükkanın tentesi çok alçak, klima motoru da kafa hizasında',
        'sidewalk_overhead_hazard',
      ),
      (
        'Yaya butonu basınca trafik ışığı yanmıyor',
        'pedestrian_signal_fault',
      ),
      ('Trafik lambası bozuk', 'pedestrian_signal_fault'),
      ('Yaya lambası yanmıyor', 'pedestrian_signal_fault'),
      ('Sokak ışığı yanmıyor', 'street_lighting_safety'),
      ('Vale kaldırımı kapatıyor', 'sidewalk_occupation_business'),
      // The new topics must not take these away from the older ones.
      ('Sokak lambası yanmıyor, cadde karanlık', 'street_lighting_safety'),
      ('Yaya geçidi çizgileri silinmiş', 'crosswalk_request'),
      (
        'Dükkan önüne koni ve zincir koymuşlar',
        'sidewalk_occupation_business',
      ),
      ('Restoran kaldırıma masa ve tabela koymuş', 'sidewalk_occupation_business'),
    ]) {
      test('ranks $id first for "$note"', () async {
        final ranked = await matcher.rankTemplates(note, templates);
        expect(ranked.first.template.id, id);
      });
    }
  });
}
