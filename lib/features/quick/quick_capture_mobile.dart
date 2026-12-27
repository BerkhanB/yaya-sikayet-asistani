import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/file_bytes_factory.dart';
import 'gallery_strip_mobile.dart';
import 'quick_photo.dart';

/// Opens the in-app camera and returns the photo the user took or picked.
Future<QuickPhoto?> captureQuickPhoto(BuildContext context) =>
    Navigator.of(context).push<QuickPhoto>(
      MaterialPageRoute(builder: (_) => const QuickCameraScreen()),
    );

class QuickCameraScreen extends StatefulWidget {
  const QuickCameraScreen({super.key});

  @override
  State<QuickCameraScreen> createState() => _QuickCameraScreenState();
}

class _QuickCameraScreenState extends State<QuickCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  int _openAttempt = 0;
  String? _cameraError;
  bool _isBusy = false;
  bool _torchOn = false;
  bool _showStrip = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
    GalleryStrip.isSupported().then((supported) {
      if (mounted && supported) setState(() => _showStrip = true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _openAttempt++;
    _camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_camera == null) _openCamera();
    } else if (state == AppLifecycleState.paused) {
      // Release the camera so other apps can use it while we are hidden.
      _openAttempt++;
      final camera = _camera;
      if (camera != null) {
        setState(() {
          _camera = null;
          _torchOn = false;
        });
        camera.dispose();
      }
    }
  }

  Future<void> _openCamera() async {
    final attempt = ++_openAttempt;
    CameraController? opened;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('none', 'no camera');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      opened = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
      );
      await opened.initialize();
      await opened.setFlashMode(FlashMode.off);
      if (!mounted || attempt != _openAttempt) {
        await opened.dispose();
        return;
      }
      setState(() {
        _camera = opened;
        _cameraError = null;
      });
    } catch (e) {
      await opened?.dispose();
      if (!mounted || attempt != _openAttempt) return;
      final denied = e is CameraException && e.code.contains('AccessDenied');
      setState(() {
        _cameraError = denied
            ? 'Kamera izni verilmedi. İzni telefon ayarlarından açabilir veya galeriden fotoğraf seçebilirsiniz.'
            : 'Kamera açılamadı. Galeriden fotoğraf seçebilirsiniz.';
      });
    }
  }

  void _showMessage(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _finishWith(String path, {bool fromCamera = false}) async {
    final bytes = await readLocalFileBytes(path);
    if (!mounted) return;
    if (bytes == null) {
      _showMessage('Fotoğraf okunamadı. Lütfen tekrar deneyin.');
      return;
    }
    Navigator.of(context).pop(
      QuickPhoto(path: path, bytes: bytes, fromInAppCamera: fromCamera),
    );
  }

  Future<void> _guarded(Future<void> Function() action) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _showMessage('Fotoğraf alınamadı. Lütfen tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _shoot() => _guarded(() async {
        final camera = _camera;
        if (camera == null) return;
        final file = await camera.takePicture();
        await _finishWith(file.path, fromCamera: true);
      });

  Future<void> _pickFromGallery() => _guarded(() async {
        final file = await ImagePicker()
            .pickImage(source: ImageSource.gallery, imageQuality: 88);
        if (file != null) await _finishWith(file.path);
      });

  Future<void> _toggleTorch() async {
    final next = !_torchOn;
    try {
      await _camera?.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {
      if (mounted) _showMessage('Bu telefonda ışık açılamadı.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Theme(
      data: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F6D5E),
          brightness: Brightness.dark,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: const Text('Fotoğraf çekin'),
          actions: [
            if (camera != null)
              IconButton(
                tooltip: _torchOn ? 'Işığı kapat' : 'Işığı aç',
                onPressed: _toggleTorch,
                icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (camera != null)
                      CameraPreview(camera)
                    else if (_cameraError != null)
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          _cameraError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      )
                    else
                      const CircularProgressIndicator(),
                    if (camera != null)
                      Positioned(
                        bottom: 20,
                        child: _ShutterButton(
                          onPressed: _isBusy ? null : _shoot,
                        ),
                      ),
                  ],
                ),
              ),
              if (_showStrip)
                SizedBox(
                  height: 220,
                  child: GalleryStrip(
                    onPhotoPicked: (path) => _guarded(() => _finishWith(path)),
                    onUnavailable: () => setState(() => _showStrip = false),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.tonalIcon(
                      onPressed: _isBusy ? null : _pickFromGallery,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Galeriden seç'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _ShutterButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: 'Fotoğraf çek',
      child: Material(
        color: onPressed == null ? Colors.white54 : Colors.white,
        shape: const CircleBorder(
          side: BorderSide(color: Color(0xFF0F6D5E), width: 6),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: const SizedBox(width: 80, height: 80),
        ),
      ),
    );
  }
}
