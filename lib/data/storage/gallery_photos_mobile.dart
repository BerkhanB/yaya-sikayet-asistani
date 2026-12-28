import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Photos chosen from the Android gallery, with lasting access to the original.
/// While a complaint is open the app works on a temporary copy; the name of its
/// folder is the link (`content://…`) that the history keeps.
abstract final class GalleryPhotos {
  static const channel = MethodChannel('yaya/gallery_photos');

  static bool get isSupported =>
      defaultTargetPlatform == TargetPlatform.android;

  /// Opens the standard photo picker; the path of the temporary copy, or null
  /// when the user cancels.
  static Future<String?> pick() => channel.invokeMethod<String>('pick');

  /// Link to the original of a temporary copy, or null when it has none.
  static String? linkOf(String path) {
    final parts = path.split(RegExp(r'[/\\]'));
    if (parts.length < 3 || parts[parts.length - 3] != 'gallery') return null;
    try {
      final link = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[parts.length - 2])),
      );
      return link.startsWith('content://') ? link : null;
    } on FormatException {
      return null;
    }
  }

  static Future<bool> isReadable(String link) async =>
      await _call<bool>('isReadable', {'link': link}) ?? false;

  /// The original as a JPG no larger than [maxSide]; null when it is gone.
  static Future<Uint8List?> load(String link, {required int maxSide}) async {
    try {
      return await _call<Uint8List>('load', {'link': link, 'maxSide': maxSide});
    } on PlatformException {
      return null;
    }
  }

  /// Gives up access to every original that no complaint shows any more.
  static Future<void> releaseExcept(Iterable<String> links) =>
      _call<void>('releaseExcept', {'links': links.toList()});

  /// Null on devices without this Android part.
  static Future<T?> _call<T>(String method, Map<String, Object> args) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }
}
