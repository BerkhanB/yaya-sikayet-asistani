import 'package:flutter/widgets.dart';
import 'package:geocoding/geocoding.dart';

import 'address_fields.dart';

/// The address service of the phone: on most Android phones Google's, on
/// iPhones Apple's. Knows far more door numbers than OpenStreetMap.
Future<AddressFields?> lookUpOnPhone(double latitude, double longitude) async {
  try {
    final places = await Geocoding(locale: const Locale('tr', 'TR'))
        .placemarkFromCoordinates(latitude, longitude)
        .timeout(const Duration(seconds: 6));
    return addressOfPlacemarks(places);
  } catch (_) {
    // No such service on this phone, or no connection.
    return null;
  }
}

/// The nearest place with a street decides; a farther one may only add the door
/// number, and only in the same street.
AddressFields? addressOfPlacemarks(List<Placemark> places) {
  if (places.isEmpty) return null;
  String street(Placemark p) => (p.thoroughfare ?? '').trim();
  String door(Placemark p) => (p.subThoroughfare ?? '')
      .replaceFirst(RegExp(r'^\s*no\s*[:.]?\s*', caseSensitive: false), '')
      .trim();
  final place = places.firstWhere(
    (p) => street(p).isNotEmpty,
    orElse: () => places.first,
  );
  final city = (place.administrativeArea ?? '').trim();
  final district = [place.subAdministrativeArea, place.locality]
      .map((name) => (name ?? '').trim())
      .firstWhere((name) => name.isNotEmpty && name != city, orElse: () => '');
  final neighborhood = (place.subLocality ?? '').trim();
  final doorNo = street(place).isEmpty
      ? ''
      : places
          .where((p) => street(p) == street(place))
          .map(door)
          .firstWhere((number) => number.isNotEmpty, orElse: () => '');
  return AddressFields(
    city: city,
    district: district,
    neighborhood: neighborhood,
    street: street(place),
    doorNo: doorNo,
    displayAddress: [neighborhood, street(place), doorNo, district, city]
        .where((part) => part.isNotEmpty)
        .join(', '),
  );
}
