import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';

/// Every icon is the pedestrian on the green of `ic_launcher_background`,
/// none is Flutter's own.
void main() {
  Future<(ui.Image, Color)> read(File file) async {
    final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    // Halfway down, near the left edge: background in every shape.
    final at = ((image.height ~/ 2) * image.width + image.width ~/ 8) * 4;
    return (
      image,
      Color.fromARGB(data.getUint8(at + 3), data.getUint8(at),
          data.getUint8(at + 1), data.getUint8(at + 2)),
    );
  }

  test('all platform icons show the app, at the right size', () async {
    final green = RegExp(r'ic_launcher_background">#(\w{6})<').firstMatch(
      File('android/app/src/main/res/values/colors.xml').readAsStringSync(),
    )![1]!;
    const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final icons = {
      for (final (name, size) in [
        ('mdpi', 48),
        ('hdpi', 72),
        ('xhdpi', 96),
        ('xxhdpi', 144),
        ('xxxhdpi', 192),
      ])
        'android/app/src/main/res/mipmap-$name/ic_launcher.png': size,
      for (final entry in (jsonDecode(
        File('$ios/Contents.json').readAsStringSync(),
      ) as Map)['images'] as List)
        '$ios/${entry['filename']}':
            (double.parse('${entry['size']}'.split('x').first) *
                    int.parse('${entry['scale']}'.replaceAll('x', '')))
                .round(),
      for (final size in [192, 512]) ...{
        'web/icons/Icon-$size.png': size,
        'web/icons/Icon-maskable-$size.png': size,
      },
      for (final locale in ['en-US', 'tr-TR'])
        'fastlane/metadata/android/$locale/images/icon.png': 512,
    };
    for (final MapEntry(key: path, value: size) in icons.entries) {
      final (image, color) = await read(File(path));
      expect((image.width, image.height), (size, size), reason: path);
      final wanted = Color(int.parse('FF$green', radix: 16));
      expect(color, wanted, reason: path);
    }
  });

  test('the web app carries its own name', () {
    final manifest =
        jsonDecode(File('web/manifest.json').readAsStringSync()) as Map;
    expect(manifest['name'], 'Yaya Şikayet Asistanı');
    expect(manifest['description'], isNot(contains('Flutter')));
  });
}
