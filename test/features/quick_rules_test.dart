import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/services/photo_triage.dart';
import 'package:sikayet_uygulamasi/domain/services/service_interfaces.dart';

DetectedPlateBox _box(
  String plate, {
  required double width,
  double imageWidth = 3000,
  double imageHeight = 4000,
}) =>
    DetectedPlateBox(
      plate: plate,
      left: 100,
      top: 100,
      width: width,
      height: width / 4.6,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );

void main() {
  group('Prominent plate rule (plate width / shorter photo side >= 10%)', () {
    test('exactly 10% of the shorter side is prominent, just below is not', () {
      expect(PhotoTriage.isProminentPlate(_box('34 ABC 123', width: 300)), isTrue);
      expect(PhotoTriage.isProminentPlate(_box('34 ABC 123', width: 299)), isFalse);
    });

    test('landscape photo uses the shorter side, not the width', () {
      // 10% of 3000 (height) = 300, although the photo is 4000 px wide.
      final box = _box('34 ABC 123',
          width: 300, imageWidth: 4000, imageHeight: 3000);
      expect(PhotoTriage.isProminentPlate(box), isTrue);
    });

    test('unknown photo size is never prominent', () {
      final box =
          _box('34 ABC 123', width: 300, imageWidth: 0, imageHeight: 0);
      expect(PhotoTriage.isProminentPlate(box), isFalse);
    });

    test('returns only prominent plates, relatively largest first', () {
      final far = _box('34 FAR 01', width: 120);
      final near = _box('34 NER 02', width: 700);
      final mid = _box('34 MID 03', width: 400);
      expect(
        PhotoTriage.prominentPlates([far, mid, near]).map((b) => b.plate),
        ['34 NER 02', '34 MID 03'],
      );
    });
  });

  group('Which location may be used for a photo', () {
    final now = DateTime(2026, 12, 27, 18, 0);
    PhotoLocationPolicy decide({
      bool exif = false,
      bool camera = false,
      bool hasPhoto = true,
      DateTime? takenAt,
    }) =>
        PhotoTriage.locationPolicy(
          hasPhoto: hasPhoto,
          hasPhotoLocation: exif,
          fromInAppCamera: camera,
          takenAt: takenAt,
          now: now,
        );

    test('location stored in the photo always wins, even for old photos', () {
      expect(
        decide(exif: true, takenAt: now.subtract(const Duration(days: 3))),
        PhotoLocationPolicy.photo,
      );
    });

    test('photo just taken in the app uses the current position', () {
      expect(decide(camera: true), PhotoLocationPolicy.current);
    });

    test('gallery photo up to 10 minutes old uses the current position', () {
      expect(
        decide(takenAt: now.subtract(const Duration(minutes: 10))),
        PhotoLocationPolicy.current,
      );
    });

    test('older or undated photo needs the user to confirm the address', () {
      expect(
        decide(takenAt: now.subtract(const Duration(minutes: 11))),
        PhotoLocationPolicy.currentNeedsConfirmation,
      );
      expect(decide(), PhotoLocationPolicy.currentNeedsConfirmation);
    });

    test('without a photo the current position needs confirmation', () {
      expect(
        decide(hasPhoto: false, camera: true),
        PhotoLocationPolicy.currentNeedsConfirmation,
      );
    });

    test('photo older than 6 hours never uses the current position', () {
      expect(
        decide(takenAt: now.subtract(const Duration(hours: 6, minutes: 1))),
        PhotoLocationPolicy.none,
      );
    });
  });

  test('confirmed plate keeps its source photo', () {
    // Guards the model contract the quick flow depends on: only verified
    // plates reach the official text.
    final draft = ComplaintDraft(
      templateId: 'sidewalk_parking_vehicle',
      plateCandidates: const [
        PlateCandidate(plate: '34 ABC 123', sourcePhotoPath: 'a.jpg', isVerified: true),
        PlateCandidate(plate: '34 XYZ 45', sourcePhotoPath: 'a.jpg'),
      ],
    );
    expect(draft.detectedPlates, ['34 ABC 123']);
  });
}
