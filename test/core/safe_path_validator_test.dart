import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/core/validators/safe_path_validator.dart';

void main() {
  group('SafePathValidator.isSafeIncidentId', () {
    test('accepts standard incident IDs', () {
      expect(SafePathValidator.isSafeIncidentId('inc_1735241122334'), isTrue);
      expect(SafePathValidator.isSafeIncidentId('rec-abc_01'), isTrue);
    });

    test('rejects traversal, separators, empty, and oversized IDs', () {
      expect(SafePathValidator.isSafeIncidentId(''), isFalse);
      expect(SafePathValidator.isSafeIncidentId('../evil'), isFalse);
      expect(SafePathValidator.isSafeIncidentId('a/b'), isFalse);
      expect(SafePathValidator.isSafeIncidentId(r'a\b'), isFalse);
      expect(SafePathValidator.isSafeIncidentId('inc 123'), isFalse);
      expect(SafePathValidator.isSafeIncidentId('a' * 65), isFalse);
    });
  });

  group('SafePathValidator.isSafeImageFilePath', () {
    test('accepts legitimate local image paths', () {
      expect(
        SafePathValidator.isSafeImageFilePath(
          '/data/user/0/com.example.app/cache/IMG_001.jpg',
        ),
        isTrue,
      );
      expect(
        SafePathValidator.isSafeImageFilePath(
          r'C:\Users\test\Pictures\photo.PNG',
        ),
        isTrue,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('/tmp/evidence.webp'),
        isTrue,
      );
    });

    test('rejects path traversal, URI schemes, system dirs, and non-images', () {
      expect(SafePathValidator.isSafeImageFilePath(''), isFalse);
      expect(
        SafePathValidator.isSafeImageFilePath('../../shared_prefs/a.jpg'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath(r'..\secret\a.jpg'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('file:///tmp/photo.jpg'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('content://media/1.jpg'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath(
          '/data/data/com.app/shared_prefs/prefs.xml',
        ),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath(
          '/data/data/com.app/shared_prefs/fake.jpg',
        ),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('/etc/passwd'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('/tmp/note.txt'),
        isFalse,
      );
      expect(
        SafePathValidator.isSafeImageFilePath('/tmp/evil\u0000.jpg'),
        isFalse,
      );
    });
  });
}
