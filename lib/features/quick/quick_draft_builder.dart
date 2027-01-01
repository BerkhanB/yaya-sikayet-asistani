import '../../app/app_controller.dart';
import '../../data/history/history_matcher.dart';
import '../../data/templates/template_engine.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import 'quick_address.dart';

/// Builds the complaint of the photo-first flow. Never falls back to the
/// profile's home address: an unknown incident location stays empty (S-02).
class QuickDraftBuilder {
  /// Keys of the texts the user can edit: 112 has its own text, forms with
  /// little room get one without the legal basis, all others share one.
  static const text112 = 'ihbar_112';
  static const textShort = TemplateEngine.shortText;
  static const textOthers = 'belediye';

  /// The full text needs about this much; see the template tests.
  static const _roomForFullText = 1000;

  static String textKeyOf(
    AppController controller,
    ComplaintTemplate template,
    String portalId,
  ) {
    if (portalId == text112 && template.portalBodyTemplates.containsKey(text112)) {
      return text112;
    }
    final room = controller.portalRegistry.byId(portalId)?.maxDescriptionLength;
    return room != null && room < _roomForFullText ? textShort : textOthers;
  }

  static bool _isSameProblem(PriorComplaintMatch match) => match.isSameProblem;

  static ComplaintDraft build({
    required AppController controller,
    required ComplaintTemplate template,
    required String subOptionId,
    required List<String> photoPaths,
    required DateTime observedAt,
    List<PlateCandidate> plates = const [],
    String vehicleDescription = '',
    String userNote = '',
    QuickAddress? address,
    bool Function(PriorComplaintMatch match) cites = _isSameProblem,
    List<String>? portalIds,
    Map<String, String> editedTexts = const {},
  }) {
    final place = address ?? const QuickAddress();
    final city = place.city;
    final district = place.district;

    var draft = ComplaintDraft(
      templateId: template.id,
      selectedSubOptionId: subOptionId,
      selectedPortals: portalIds ??
          (city.isEmpty || district.isEmpty
              ? const []
              : controller.portalRegistry.resolveDefaultPortalIds(
                  template: template,
                  city: city,
                  district: district,
                  onMainRoad: place.isOnMainRoad(controller.addressDirectory),
                  subOptionId: subOptionId,
                )),
      photoPaths: photoPaths,
      latitude: place.latitude,
      longitude: place.longitude,
      includeCoordinatesInText: place.includeCoordinates,
      locationSource: place.source,
      city: city,
      district: district,
      neighborhood: place.neighborhood,
      street: place.street,
      doorNo: place.doorNo,
      extraAddress: place.extraAddress,
      // A plate stays out of topics that are not about a car.
      plateCandidates: template.requiresPlate ? plates : const [],
      vehicleDescription: template.requiresPlate ? vehicleDescription : '',
      userNote: userNote,
      observedAt: observedAt,
    );
    draft = draft.copyWith(
      referencedRecordIds: controller
          .findRelatedHistory(draft, template)
          .where(cites)
          .map((m) => m.record.id)
          .toList(),
    );
    return _withOfficialText(controller, draft, template, editedTexts);
  }

  static ComplaintDraft _withOfficialText(
    AppController controller,
    ComplaintDraft draft,
    ComplaintTemplate template,
    Map<String, String> editedTexts,
  ) {
    final rendered = controller.renderPortalDescriptions(draft, template);
    final municipal = editedTexts[textOthers] ??
        rendered['besiktas_bel'] ??
        controller.renderDescription(draft, template);
    return draft.copyWith(
      renderedDescription: municipal,
      portalDescriptions: {
        for (final id in draft.selectedPortals)
          id: switch (textKeyOf(controller, template, id)) {
            textOthers => municipal,
            final key => editedTexts[key] ?? rendered[key] ?? municipal,
          },
      },
    );
  }
}
