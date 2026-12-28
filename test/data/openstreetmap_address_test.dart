import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';

Future<ResolvedAddress?> _resolve(
  Map<String, String> address, {
  int status = 200,
}) =>
    FreeGeocodingService(
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({'display_name': 'x', 'address': address}),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    ).reverseGeocode(41, 29, const [], allowExternalService: true);

/// Answers of nominatim.openstreetmap.org, 2026-12-28.
void main() {
  test('a district that is a "city" of the province (Altıyol, Kadıköy)',
      () async {
    final address = await _resolve(const {
      'road': 'Altıyol Meydanı',
      'suburb': 'Osmanağa Mahallesi',
      'city': 'Kadıköy',
      'province': 'İstanbul',
    });
    expect(address!.city, 'İSTANBUL');
    expect(address.district, 'KADIKÖY');
    expect(address.neighborhood, 'OSMANAĞA MAHALLESİ');
  });

  test('a neighbourhood that stands in the district field (Taksim)', () async {
    final address = await _resolve(const {
      'road': 'Taksim Meydanı',
      'quarter': 'Taksim',
      'suburb': 'Gümüşsuyu',
      'city_district': 'Gümüşsuyu Mahallesi',
      'town': 'Beyoğlu',
      'province': 'İstanbul',
    });
    expect(address!.district, 'BEYOĞLU');
    expect(address.neighborhood, 'GÜMÜŞSUYU MAHALLESİ');
  });

  test('never calls a neighbourhood or the province a district', () async {
    final address = await _resolve(const {
      'city_district': 'Gümüşsuyu Mahallesi',
      'city': 'İstanbul',
    });
    expect(address!.city, 'İSTANBUL');
    expect(address.district, '');
  });

  test('without an answer only the coordinates remain', () async {
    final address = await _resolve(const {'town': 'Beyoğlu'}, status: 503);
    expect(address!.latitude, 41);
    expect(address.district, '');
  });
}
