/// Parts of an address as an address service names them.
class AddressFields {
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String displayAddress;

  const AddressFields({
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.displayAddress = '',
  });
}

/// Asks the phone's own address service; null when it has no answer.
typedef PhoneAddressLookup = Future<AddressFields?> Function(
  double latitude,
  double longitude,
);
