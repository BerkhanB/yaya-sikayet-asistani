import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/data/alpr/plate_recognition_mobile.dart';

List<String> _plates(List<PlateReading> readings) => [
      for (final box in PlatformPlateRecognitionService.turkishPlates(
        readings,
        const Size(1000, 1000),
      ))
        box.plate,
    ];

void main() {
  const small = Rect.fromLTWH(10, 10, 50, 10);
  const large = Rect.fromLTWH(500, 500, 200, 40);

  test('text without spaces gives one plate, not a second reading of it', () {
    expect(_plates(const [PlateReading('34H8074', small)]), ['34 H 8074']);
    expect(_plates(const [PlateReading('34KP4000', small)]), ['34 KP 4000']);
  });

  test('the largest plate comes first and foreign ones are left out', () {
    expect(
      _plates(const [
        PlateReading('34ABC123', small),
        PlateReading('CDBE2239', large),
        PlateReading('06DEF45', large),
      ]),
      ['06 DEF 45', '34 ABC 123'],
    );
  });

  test('the same plate seen twice is one plate at its larger place', () {
    final boxes = PlatformPlateRecognitionService.turkishPlates(
      const [PlateReading('34ABC123', small), PlateReading('34ABC123', large)],
      const Size(1000, 1000),
    );
    expect(boxes.single.width, large.width);
  });
}
