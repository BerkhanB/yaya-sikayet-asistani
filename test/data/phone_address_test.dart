import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikayet_uygulamasi/data/geo/address_fields.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';
import 'package:sikayet_uygulamasi/data/geo/phone_address_mobile.dart';
import 'package:sikayet_uygulamasi/domain/models/user_profile.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';

/// Counts who is asked and answers with what the test gives.
class _Services {
  final AddressFields? phone;
  final Map<String, String> map;
  int phoneCalls = 0;
  int mapCalls = 0;

  _Services({this.phone, this.map = const {}});

  Future<ResolvedAddress?> resolve({
    bool allowed = true,
    bool usePhone = true,
  }) =>
      FreeGeocodingService(
        askPhone: (_, _) async {
          phoneCalls++;
          return phone;
        },
        httpClient: MockClient((_) async {
          mapCalls++;
          return http.Response(
            jsonEncode({'display_name': 'x', 'address': map}),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ).reverseGeocode(
        41,
        29,
        const [],
        allowExternalService: allowed,
        usePhoneService: usePhone,
      );
}

const _full = AddressFields(
  city: 'İstanbul',
  district: 'Kadıköy',
  neighborhood: 'Suadiye',
  street: 'Bağdat Caddesi',
  doorNo: '12',
);

const _onMap = {
  'province': 'İstanbul',
  'city': 'Kadıköy',
  'suburb': 'Suadiye Mahallesi',
  'road': 'Bağdat Caddesi',
  'house_number': '14',
};

void main() {
  test('a full answer of the phone is enough', () async {
    final services = _Services(phone: _full, map: _onMap);
    final address = await services.resolve();
    expect(address!.doorNo, '12');
    expect(address.street, 'BAĞDAT CADDESİ');
    expect(services.mapCalls, 0);
  });

  test('switched off or without permission the phone is never asked', () async {
    final off = _Services(phone: _full, map: _onMap);
    expect((await off.resolve(usePhone: false))!.doorNo, '14');
    expect(off.phoneCalls, 0);

    final notAllowed = _Services(phone: _full, map: _onMap);
    expect((await notAllowed.resolve(allowed: false))!.street, '');
    expect(notAllowed.phoneCalls + notAllowed.mapCalls, 0);
  });

  test('OpenStreetMap fills what the phone does not know', () async {
    final none = await _Services(map: _onMap).resolve();
    expect(none!.doorNo, '14');

    final noArea = await _Services(
      phone: const AddressFields(
        city: 'İstanbul',
        district: 'Kadıköy',
        street: 'Bağdat Cd.',
        doorNo: '12',
      ),
      map: _onMap,
    ).resolve();
    expect(noArea!.neighborhood, 'SUADİYE MAHALLESİ');
    expect(noArea.doorNo, '12');
  });

  test('a number of another street is not taken over', () async {
    final address = await _Services(
      phone: const AddressFields(
        city: 'İstanbul',
        district: 'Kadıköy',
        street: 'Örnek Sokak',
      ),
      map: _onMap,
    ).resolve();
    expect(address!.street, 'ÖRNEK SOKAK');
    expect(address.doorNo, '');
  });

  test('reads the places the phone returns', () {
    final address = addressOfPlacemarks(const [
      // A plus code has no street.
      Placemark(administrativeArea: 'İstanbul', street: 'X2C9+4F Kadıköy'),
      Placemark(
        administrativeArea: 'İstanbul',
        subAdministrativeArea: 'Kadıköy',
        subLocality: 'Suadiye',
        thoroughfare: 'Bağdat Caddesi',
      ),
      Placemark(thoroughfare: 'Örnek Sokak', subThoroughfare: '3'),
      Placemark(thoroughfare: 'Bağdat Caddesi', subThoroughfare: 'No:12/A'),
    ])!;
    expect(address.district, 'Kadıköy');
    expect(address.neighborhood, 'Suadiye');
    expect(address.street, 'Bağdat Caddesi');
    expect(address.doorNo, '12/A');
    expect(addressOfPlacemarks(const []), isNull);
  });

  test('the phone service is the default and the choice is kept', () {
    expect(UserProfile.fromJson(const {}).usePhoneAddressService, isTrue);
    final off = const UserProfile().copyWith(usePhoneAddressService: false);
    expect(
      UserProfile.fromJson(off.toJson()).usePhoneAddressService,
      isFalse,
    );
  });
}
