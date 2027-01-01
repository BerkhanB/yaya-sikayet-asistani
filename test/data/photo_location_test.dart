import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/data/geo/geocoding_service_impl.dart';

/// A photo's metadata with only a position, as (numerator, denominator) for
/// degrees, minutes and seconds.
Uint8List _photoAt(List<(int, int)> latitude, List<(int, int)> longitude) {
  const gps = 26;
  const latitudeAt = gps + 2 + 4 * 12 + 4;
  const longitudeAt = latitudeAt + 24;
  final data = ByteData(longitudeAt + 24);
  void entry(int at, int tag, int type, int count, int value) => data
    ..setUint16(at, tag, Endian.little)
    ..setUint16(at + 2, type, Endian.little)
    ..setUint32(at + 4, count, Endian.little)
    ..setUint32(at + 8, value, Endian.little);
  data
    ..setUint16(0, 0x4949) // II: little endian
    ..setUint16(2, 42, Endian.little)
    ..setUint32(4, 8, Endian.little)
    ..setUint16(8, 1, Endian.little);
  entry(10, 0x8825, 4, 1, gps);
  data.setUint16(gps, 4, Endian.little);
  entry(gps + 2, 1, 2, 2, 'N'.codeUnitAt(0));
  entry(gps + 14, 2, 5, 3, latitudeAt);
  entry(gps + 26, 3, 2, 2, 'E'.codeUnitAt(0));
  entry(gps + 38, 4, 5, 3, longitudeAt);
  for (final (at, values) in [
    (latitudeAt, latitude),
    (longitudeAt, longitude),
  ]) {
    for (final (i, (top, bottom)) in values.indexed) {
      data
        ..setUint32(at + i * 8, top, Endian.little)
        ..setUint32(at + i * 8 + 4, bottom, Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late final service = FreeGeocodingService();

  test('the position in a photo is read', () async {
    final found = await service.readPhotoExif(
      _photoAt([(41, 1), (30, 1), (36, 1)], [(29, 1), (15, 1), (0, 1)]),
    );
    expect(found.hasCoordinates, isTrue);
    expect(found.latitude, closeTo(41.51, 1e-9));
    expect(found.longitude, closeTo(29.25, 1e-9));
  });

  test('a position that Android blanked out is no position', () async {
    for (final blank in const [(0, 0), (0, 1)]) {
      final found = await service.readPhotoExif(
        _photoAt([blank, blank, blank], [blank, blank, blank]),
      );
      expect(found.hasCoordinates, isFalse, reason: '$blank');
    }
  });

  test('asks for permission even while the phone\'s location is off', () async {
    final calls = <String>[];
    const channel = MethodChannel('flutter.baseflow.com/geolocator');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'isLocationServiceEnabled' => false,
        'checkPermission' => 0, // denied
        'requestPermission' => 2, // while in use
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await service.resolveCurrentLocation(const []), isNull);
    expect(calls, contains('requestPermission'));
    expect(calls, isNot(contains('getCurrentPosition')));
  });
}
