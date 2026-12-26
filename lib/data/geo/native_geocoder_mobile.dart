import 'package:flutter/widgets.dart';
import 'package:geocoding/geocoding.dart';

class RawGeocodeFields {
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String displayAddress;

  const RawGeocodeFields({
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.displayAddress = '',
  });
}

Future<RawGeocodeFields?> reverseGeocodeNative(
  double latitude,
  double longitude,
) async {
  try {
    final geocoder = Geocoding(locale: const Locale('tr', 'TR'));
    final placemarks = await geocoder.placemarkFromCoordinates(
      latitude,
      longitude,
    );
    if (placemarks.isEmpty) return null;
    final p = placemarks.first;
    final city = p.administrativeArea ?? '';
    final district = p.subAdministrativeArea ?? p.locality ?? '';
    final neighborhood = p.subLocality ?? '';
    final street = p.thoroughfare ?? p.street ?? '';
    final doorNo = p.subThoroughfare ?? '';
    final display = <String>[neighborhood, street, doorNo, district, city]
        .where((s) => s.trim().isNotEmpty)
        .join(', ');
    return RawGeocodeFields(
      city: city,
      district: district,
      neighborhood: neighborhood,
      street: street,
      doorNo: doorNo,
      displayAddress: display,
    );
  } catch (_) {
    return null;
  }
}
