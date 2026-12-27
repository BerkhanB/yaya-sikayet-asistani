import '../../app/app_controller.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import 'quick_address.dart';

/// Builds the complaint of the photo-first flow. Never falls back to the
/// profile's home address: an unknown incident location stays empty (S-02).
class QuickDraftBuilder {
  /// Keys of the two texts the user can edit: 112 has its own short text, all
  /// other institutions share one.
  static const text112 = 'ihbar_112';
  static const textOthers = 'belediye';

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
    bool citeRelatedRecords = true,
    Set<String> uncitedRecordIds = const {},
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
    if (citeRelatedRecords) {
      draft = draft.copyWith(
        referencedRecordIds: controller
            .findRelatedHistory(draft, template)
            .map((m) => m.record.id)
            .where((id) => !uncitedRecordIds.contains(id))
            .toList(),
      );
    }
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
          id: id == text112 && has112Text(template)
              ? (editedTexts[text112] ?? rendered[id] ?? municipal)
              : municipal,
      },
    );
  }

  static bool has112Text(ComplaintTemplate template) =>
      template.portalBodyTemplates.containsKey(text112);
}
