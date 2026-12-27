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

    final districtMatches = _adapters
        .where(
          (a) =>
              a.role == PortalRole.districtMunicipality &&
              a.coverage.matchesLocation(city: city, district: district),
        )
        .toList()
      ..sort((a, b) {
        final aRank = a.fillCapability == PortalFillCapability.webViewAutofill ? 0 : 1;
        final bRank = b.fillCapability == PortalFillCapability.webViewAutofill ? 0 : 1;
        return aRank.compareTo(bRank);
      });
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
  List<String> resolveDefaultPortalIds({
    required ComplaintTemplate template,
    required String city,
    required String district,
  }) {
    final defaults = <String>[];

    if (template.defaultPortals.contains('ihbar_112')) {
      final p112 = byId('ihbar_112');
      if (p112 != null) defaults.add(p112.id);
    }

    if (template.targetsMunicipalityByDefault) {
      final districtMatches = _adapters
          .where(
            (a) =>
                a.role == PortalRole.districtMunicipality &&
                a.coverage.matchesLocation(city: city, district: district),
          )
          .toList()
        ..sort((a, b) {
          final aRank = a.fillCapability == PortalFillCapability.webViewAutofill ? 0 : 1;
          final bRank = b.fillCapability == PortalFillCapability.webViewAutofill ? 0 : 1;
          return aRank.compareTo(bRank);
        });

      if (districtMatches.isNotEmpty) {
        defaults.add(districtMatches.first.id);
      } else {
        final metroMatches = _adapters.where(
          (a) =>
              a.role == PortalRole.metropolitanMunicipality &&
              a.coverage.matchesLocation(city: city, district: district),
        );
        if (metroMatches.isNotEmpty) {
          defaults.add(metroMatches.first.id);
        } else {
          final nationalMatches = _adapters.where(
            (a) =>
                a.role == PortalRole.nationalPortal &&
                a.coverage.matchesLocation(city: city, district: district),
          );
          if (nationalMatches.isNotEmpty) {
            defaults.add(nationalMatches.first.id);
          }
        }
      }
    }

    return defaults;
  }
}
