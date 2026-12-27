import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Android's own photo picker shown inside the camera screen. It needs no photo
/// permission: the app only receives the photo the user taps. Available on
/// Android 14+ with a recent system update; callers show a gallery button when
/// it is missing.
class GalleryStrip extends StatefulWidget {
  static const _viewType = 'yaya/gallery_strip';
  static const _support = MethodChannel('yaya/gallery_strip/support');

  static Future<bool> isSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _support.invokeMethod<bool>('isSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  final ValueChanged<String> onPhotoPicked;
  final VoidCallback onUnavailable;

  const GalleryStrip({
    super.key,
    required this.onPhotoPicked,
    required this.onUnavailable,
  });

  @override
  State<GalleryStrip> createState() => _GalleryStripState();
}

class _GalleryStripState extends State<GalleryStrip> {
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  void _listen(int viewId) {
    _channel = MethodChannel('yaya/gallery_strip/$viewId')
      ..setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'picked') {
          widget.onPhotoPicked(call.arguments as String);
        } else if (call.method == 'unavailable') {
          widget.onUnavailable();
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    // The picker draws on its own surface, which only hybrid composition shows.
    return PlatformViewLink(
      viewType: GalleryStrip._viewType,
      surfaceFactory: (_, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      ),
      onCreatePlatformView: (params) {
        _listen(params.id);
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: GalleryStrip._viewType,
          layoutDirection: TextDirection.ltr,
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}
