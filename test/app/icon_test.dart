import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/app/app_icon_settings.dart';

/// Every icon is drawn on the yellow paving stones of
/// `scripts/build_app_icons.py`, none is Flutter's own.
void main() {
  final stone = RegExp("STONE,.*?= '#\\w{6}', '#(\\w{6})'").firstMatch(
    File('scripts/build_app_icons.py').readAsStringSync(),
  )![1]!;

  /// The size and how much of the picture is (nearly) the colour of the stones.
  Future<(int, int, double)> read(String path) async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    final wanted = [
      for (var i = 0; i < 6; i += 2) int.parse(stone.substring(i, i + 2), radix: 16),
    ];
    var found = 0;
    for (var at = 0; at < data.lengthInBytes; at += 4) {
      if ([0, 1, 2].every(
        (c) => (data.getUint8(at + c) - wanted[c]).abs() < 12,
      )) {
        found++;
      }
    }
    return (image.width, image.height, found / (image.width * image.height));
  }

  test('all platform icons show the app, at the right size', () async {
    const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final icons = {
      for (final (name, size) in [
        ('mdpi', 48),
        ('hdpi', 72),
        ('xhdpi', 96),
        ('xxhdpi', 144),
        ('xxxhdpi', 192),
      ])
        for (final icon in ['ic_launcher', 'ic_launcher_wheelchair'])
          'android/app/src/main/res/mipmap-$name/$icon.png': size,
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
      for (final icon in AppIcon.values) icon.asset: 192,
    };
    for (final MapEntry(key: path, value: size) in icons.entries) {
      final (width, height, share) = await read(path);
      expect((width, height), (size, size), reason: path);
      expect(share, greaterThan(.25), reason: path);
    }
  });

  test('the phone always starts with exactly one icon, under known names', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final aliases = {
      for (final alias in RegExp(
        r'<activity-alias(.*?)</activity-alias>',
        dotAll: true,
      ).allMatches(manifest))
        RegExp('android:name="(.*?)"').firstMatch(alias[1]!)![1]!:
            alias[1]!.contains('android:enabled="true"'),
    };
    // Phones remember these names: an app that loses one can lose its icon.
    expect(aliases, {'.MainActivity': true, '.WheelchairIcon': false});
    expect(
      'android.intent.category.LAUNCHER'.allMatches(manifest),
      hasLength(aliases.length),
    );
  });

  test('the web app carries its own name', () {
    final manifest =
        jsonDecode(File('web/manifest.json').readAsStringSync()) as Map;
    expect(manifest['name'], 'Kaldırımlar');
    expect(manifest['description'], isNot(contains('Flutter')));
  });
}
