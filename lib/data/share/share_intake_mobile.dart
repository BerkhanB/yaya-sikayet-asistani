import 'dart:async';
import 'dart:io';

import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../domain/services/service_interfaces.dart';

class PlatformShareIntakeService implements ShareIntakeService {
  final _controller = StreamController<List<String>>.broadcast();
  StreamSubscription<List<SharedMediaFile>>? _sub;

  static bool get _isMobileOs => Platform.isAndroid || Platform.isIOS;

  PlatformShareIntakeService() {
    if (!_isMobileOs) return;
    _sub = ReceiveSharingIntent.instance.getMediaStream().listen(
      (files) {
        final paths = files
            .where((f) => f.type == SharedMediaType.image && f.path.isNotEmpty)
            .map((f) => f.path)
            .toList(growable: false);
        if (paths.isNotEmpty) {
          _controller.add(paths);
        }
      },
      onError: (_) {},
    );
  }

  @override
  bool get isSupported => _isMobileOs;

  @override
  Future<List<String>> getInitialSharedPhotoPaths() async {
    if (!_isMobileOs) return const [];
    try {
      final files = await ReceiveSharingIntent.instance
          .getInitialMedia()
          .timeout(const Duration(seconds: 3));
      final paths = files
          .where((f) => f.type == SharedMediaType.image && f.path.isNotEmpty)
          .map((f) => f.path)
          .toList(growable: false);
      if (paths.isNotEmpty) {
        await ReceiveSharingIntent.instance.reset();
      }
      return paths;
    } catch (_) {
      return const [];
    }
  }

  @override
  Stream<List<String>> get sharedPhotoPathsStream => _controller.stream;

  @override
  void dispose() {
    _sub?.cancel();
    _controller.close();
  }
}
