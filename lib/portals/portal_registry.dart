import '../domain/models/complaint_template.dart';
import 'ihbar112_adapter.dart';
import 'istanbul_portals.dart';
import 'portal_adapter.dart';

/// Central registry of all official portals.
/// Adding new municipalities or channels only requires registering an adapter
/// here (or in `istanbul_portals.dart`).
class PortalRegistry {
  final List<PortalAdapter> _adapters;

  PortalRegistry({List<PortalAdapter>? adapters})
      : _adapters = adapters ??
            const [
              ...kIstanbulBridge360Adapters,
              ...kIstanbulUlakbelAdapters,
              ...kIstanbulUniversalAdapters,
              ...kIstanbulCustomWebAdapters,
              ...kIstanbulWhatsAppAdapters,
              Ihbar112PortalAdapter(),
              ...kNationalPortalAdapters,
            ];

  List<PortalAdapter> get all => List.unmodifiable(_adapters);

  PortalAdapter? byId(String id) {
    for (final a in _adapters) {
      if (a.id == id) return a;
    }
    return null;
  }

  String displayNameFor(String portalId) {
    return byId(portalId)?.displayName ?? portalId;
  }

  List<PortalAdapter> forLocation({String? city, String? district}) {
    return _adapters
        .where((a) => a.coverage.matchesLocation(city: city, district: district))
        .toList(growable: false);
  }

  /// Portals of one level for a place. A district's own web form comes before
  /// its WhatsApp line.
  List<PortalAdapter> _portalsOf(
    PortalRole role, {
    required String city,
    required String district,
  }) {
    final portals = _adapters
        .where(
          (a) =>
              a.role == role &&
              a.coverage.matchesLocation(city: city, district: district),
        )
        .toList();
    if (role != PortalRole.districtMunicipality) return portals;
    bool isForm(PortalAdapter a) =>
        a.fillCapability == PortalFillCapability.webViewAutofill;
    return [...portals.where(isForm), ...portals.where((a) => !isForm(a))];
  }

  /// Returns relevant target portals for a template and location in priority order:
  /// 1. `ihbar_112` (when supported by template)
  /// 2. Matching `districtMunicipality` portals (WebView autofill before WhatsApp)
  /// 3. Matching `metropolitanMunicipality` portals (e.g. İBB WhatsApp 153)
  List<PortalAdapter> availablePortalsFor({
    required ComplaintTemplate template,
    required String city,
    required String district,
  }) {
    final result = <PortalAdapter>[];

    if (template.supports112) {
      final p112 = byId('ihbar_112');
      if (p112 != null) result.add(p112);
    }

    final districtMatches = _portalsOf(
      PortalRole.districtMunicipality,
      city: city,
      district: district,
    );
    result.addAll(districtMatches);

    final metroMatches = _adapters.where(
      (a) =>
          a.role == PortalRole.metropolitanMunicipality &&
          a.coverage.matchesLocation(city: city, district: district),
    );
    result.addAll(metroMatches);

    final hasDirectWebDistrict = districtMatches.any(
      (a) => a.fillCapability == PortalFillCapability.webViewAutofill,
    );
    final nationalMatches = _adapters.where(
      (a) =>
          a.role == PortalRole.nationalPortal &&
          a.coverage.matchesLocation(city: city, district: district) &&
          (a.id != 'edevlet_ebelediye' || !hasDirectWebDistrict),
    );
    result.addAll(nationalMatches);

    return result;
  }

  /// Resolves default selected portal IDs for a template at a given city/district.
  /// [onMainRoad]: the street is an ana arter, so the metropolitan municipality
  /// comes before the district; where the detail [subOptionId] is a district
  /// matter it comes second, as it may act against the blocked pavement.
  List<String> resolveDefaultPortalIds({
    required ComplaintTemplate template,
    required String city,
    required String district,
    bool onMainRoad = false,
    String subOptionId = '',
  }) {
    final defaults = <String>[];

    if (template.defaultPortals.contains('ihbar_112')) {
      final p112 = byId('ihbar_112');
      if (p112 != null) defaults.add(p112.id);
    }

    if (template.targetsMunicipalityByDefault) {
      // The first level that has a portal here; the others stay selectable.
      final needsBoth = onMainRoad && template.isDistrictMatter(subOptionId);
      final metropolitanFirst =
          template.prefersMetropolitan || onMainRoad && !needsBoth;
      final levels = [
        if (metropolitanFirst) PortalRole.metropolitanMunicipality,
        PortalRole.districtMunicipality,
        if (!metropolitanFirst) PortalRole.metropolitanMunicipality,
        PortalRole.nationalPortal,
      ];
      for (final level in levels) {
        final portals = _portalsOf(level, city: city, district: district);
        if (portals.isEmpty) continue;
        defaults.add(portals.first.id);
        break;
      }
      if (needsBoth) {
        final metropolitan = _portalsOf(
          PortalRole.metropolitanMunicipality,
          city: city,
          district: district,
        ).firstOrNull?.id;
        if (metropolitan != null && !defaults.contains(metropolitan)) {
          defaults.add(metropolitan);
        }
      }
    }

    return defaults;
  }
}
