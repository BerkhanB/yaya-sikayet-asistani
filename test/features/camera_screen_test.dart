import 'dart:async';
import 'dart:math';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sikayet_uygulamasi/features/quick/quick_capture_mobile.dart';

/// A phone with one camera. Like CameraX, two open cameras disturb each other,
/// and one that never started cannot be released.
class FakeCamera extends CameraPlatform {
  /// Waits like the question for the camera permission.
  final permission = Completer<void>();
  Object? failure;

  /// File the next shot is said to be in.
  String? shot;

  @override
  Future<XFile> takePicture(int cameraId) async => XFile(shot!);
  int _lastId = 0;
  int mostOpen = 0;
  final open = <int>{};

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(
          name: 'back',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
      ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    final id = ++_lastId;
    open.add(id);
    mostOpen = max(mostOpen, open.length);
    await permission.future;
    return id;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    if (failure case final failure?) throw failure;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          1080,
          1920,
          ExposureMode.auto,
          true,
          FocusMode.auto,
          true,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {}

  @override
  Widget buildPreview(int cameraId) => Text('preview $cameraId');

  @override
  Future<void> dispose(int cameraId) async {
    open.remove(cameraId);
    if (failure != null) throw StateError('preview was never started');
  }
}

void main() {
  // Made inside the test, so that it uses the clock of the test.
  FakeCamera installCamera() {
    final camera = FakeCamera();
    CameraPlatform.instance = camera;
    return camera;
  }

  Future<void> show(WidgetTester tester) async {
    addTearDown(
      () => tester.binding
          .handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    await tester.pumpWidget(const MaterialApp(home: QuickCameraScreen()));
    await tester.pump();
  }

  void go(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);

  // The first photo of every new user: the question lies over the app, and the
  // app comes back while the camera is still being opened.
  testWidgets('the camera opens once when its permission is asked',
      (tester) async {
    final camera = installCamera();
    await show(tester);
    go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    camera.permission.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('preview'), findsOneWidget);
    expect(camera.mostOpen, 1);
  });

  testWidgets('a camera that does not open is said, not waited for',
      (tester) async {
    final camera = installCamera();
    camera.failure = CameraException('x', 'x');
    camera.permission.complete();
    await show(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Kamera açılamadı'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('leaving the app while the camera opens releases it',
      (tester) async {
    final camera = installCamera();
    await show(tester);
    go(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    camera.permission.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(camera.open, isEmpty);

    go(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('preview'), findsOneWidget);
    expect(camera.mostOpen, 1);
  });
}
