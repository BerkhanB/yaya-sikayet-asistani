import '../../core/geo/geo_utils.dart';
import '../../data/geo/istanbul_address_directory.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/services/service_interfaces.dart';
import '../../portals/istanbul_portals.dart';

enum AddressOrigin { found, user, previousRecord }

/// Incident address of a photo-first complaint, found or typed by the user.
class QuickAddress {
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String extraAddress;
  final double? latitude;
  final double? longitude;
  final LocationSource source;
  final bool includeCoordinates;
  final AddressOrigin origin;

  const QuickAddress({
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.extraAddress = '',
    this.latitude,
    this.longitude,
    this.source = LocationSource.manual,
    this.includeCoordinates = true,
    this.origin = AddressOrigin.found,
  });

  /// [neighborhoodsOf] gives a district's official names, so that "Caferağa
  /// Mahallesi" and "CAFERAĞA" end up as the same neighbourhood.
  factory QuickAddress.found(
    ResolvedAddress found, {
    required List<String> Function(String district) neighborhoodsOf,
  }) {
    final foundDistrict = found.district.trim();
    final district = resolveIstanbulDistrict(foundDistrict) ?? foundDistrict;
    final neighborhood = found.neighborhood.trim();
    return QuickAddress(
      city: found.city.trim(),
      district: district,
      neighborhood: GeoUtils.matchOfficialNeighborhood(
            neighborhood,
            neighborhoodsOf(district),
          ) ??
          neighborhood,
      street: found.street.trim(),
      doorNo: found.doorNo.trim(),
      latitude: found.latitude,
      longitude: found.longitude,
      source: found.source,
    );
  }

  /// Address of a complaint saved earlier in the draft slot.
  factory QuickAddress.ofDraft(ComplaintDraft draft) => QuickAddress(
        city: draft.city.trim(),
        district: draft.district.trim(),
        neighborhood: draft.neighborhood.trim(),
        street: draft.street.trim(),
        doorNo: draft.doorNo.trim(),
        extraAddress: draft.extraAddress.trim(),
        // Saved by 0.1.1, a position may be 0, 0.
        latitude: GeoUtils.isRealPosition(draft.latitude, draft.longitude) ? draft.latitude : null,
        longitude: GeoUtils.isRealPosition(draft.latitude, draft.longitude) ? draft.longitude : null,
        source: draft.locationSource,
        includeCoordinates: draft.includeCoordinatesInText,
        origin: draft.locationSource == LocationSource.manual
            ? AddressOrigin.user
            : AddressOrigin.found,
      );

  factory QuickAddress.ofRecord(ComplaintRecord record) => QuickAddress(
        city: record.city.trim(),
        district: record.district.trim(),
        neighborhood: record.neighborhood.trim(),
        street: record.street.trim(),
        doorNo: record.doorNo.trim(),
        extraAddress: record.extraAddress.trim(),
        latitude: GeoUtils.isRealPosition(record.latitude, record.longitude) ? record.latitude : null,
        longitude: GeoUtils.isRealPosition(record.latitude, record.longitude) ? record.longitude : null,
        source: GeoUtils.isRealPosition(record.latitude, record.longitude)
            ? LocationSource.gps
            : LocationSource.manual,
        origin: AddressOrigin.previousRecord,
      );

  bool get isEmpty =>
      district.isEmpty && neighborhood.isEmpty && street.isEmpty;

  /// Street and door number, empty when no street is known.
  String get place => [
        if (street.isNotEmpty) street,
        if (doorNo.isNotEmpty) 'No: $doorNo',
      ].join(' ');

  String get oneLine => [place, neighborhood, district, city]
      .where((part) => part.isNotEmpty)
      .join(', ');

  bool isOnMainRoad(IstanbulAddressDirectory directory) => directory.isMainRoad(
        city: city,
        district: district,
        neighborhood: neighborhood,
        street: street,
      );

  bool get isComplete =>
      city.isNotEmpty && district.isNotEmpty && neighborhood.isNotEmpty;
}
