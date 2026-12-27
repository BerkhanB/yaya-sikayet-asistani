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

  factory QuickAddress.found(ResolvedAddress found) {
    final district = found.district.trim();
    return QuickAddress(
      city: found.city.trim(),
      district: resolveIstanbulDistrict(district) ?? district,
      neighborhood: found.neighborhood.trim(),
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
        latitude: draft.latitude,
        longitude: draft.longitude,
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
        latitude: record.latitude,
        longitude: record.longitude,
        source: record.latitude != null
            ? LocationSource.gps
            : LocationSource.manual,
        origin: AddressOrigin.previousRecord,
      );

  bool get isComplete =>
      city.isNotEmpty && district.isNotEmpty && neighborhood.isNotEmpty;
}
