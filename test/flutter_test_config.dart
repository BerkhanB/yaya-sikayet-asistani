import 'dart:async';
import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:sikayet_uygulamasi/features/quick/address_map.dart';

/// Empty map pictures: tests have neither a network nor a cache folder.
class _OfflineTiles extends TileProvider {
  static final _pixel = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    ),
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _pixel;
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AddressMap.debugTileProvider = _OfflineTiles();
  await testMain();
}
