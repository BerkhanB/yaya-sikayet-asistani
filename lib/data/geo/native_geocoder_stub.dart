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
) async =>
    null;
