import 'dart:io';

import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/platform/file_bytes_factory.dart';
import '../../data/storage/gallery_photos_mobile.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import 'photo_crop_page.dart';
import 'quick_photo.dart';

/// Opens the in-app camera and returns the photo the user took or picked.
Future<QuickPhoto?> captureQuickPhoto(BuildContext context) =>
    Navigator.of(context).push<QuickPhoto>(
      MaterialPageRoute(builder: (_) => const QuickCameraScreen()),
    );

/// Opens Android's own photo picker with every photo; null when cancelled.
Future<QuickPhoto?> pickQuickPhoto() async {
  final path = GalleryPhotos.isSupported
      ? await GalleryPhotos.pick()
      : (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;
  if (path == null) return null;
  final bytes = await readLocalFileBytes(path);
  if (bytes == null) throw StateError('Picked photo cannot be read');
  return QuickPhoto(path: path, bytes: bytes);
}

/// Cutting is done by the Android side.
bool get canCropPhotos => GalleryPhotos.isSupported;

/// The part of [photo] inside [frame], as a new photo.
Future<QuickPhoto> cropQuickPhoto(QuickPhoto photo, CropFrame frame) async {
  final path = await GalleryPhotos.crop(
    photo.path,
    left: frame.left,
    top: frame.top,
    width: frame.width,
    height: frame.height,
  );
  final bytes = path == null ? null : await readLocalFileBytes(path);
  if (bytes == null) throw StateError('Photo cannot be cropped');
  return QuickPhoto(
    path: path!,
    bytes: bytes,
    fromInAppCamera: photo.fromInAppCamera,
  );
}

class QuickCameraScreen extends StatefulWidget {
  const QuickCameraScreen({super.key});

  @override
  State<QuickCameraScreen> createState() => _QuickCameraScreenState();
}

class _QuickCameraScreenState extends State<QuickCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;

  /// False while another app or the gallery is in front.
  bool _isWanted = false;

  /// Two cameras opened at the same time would close each other.
  bool _isOpening = false;
  Future<void> _released = Future.value();
  String? _cameraError;
  bool _isBusy = false;
  bool _torchOn = false;

  /// The camera stays off while the gallery is open.
  bool _galleryOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _isWanted = false;
    _release(_camera);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Also after the question for the permission; it is being opened then.
      if (!_galleryOpen) _startCamera();
    } else if (state == AppLifecycleState.paused) {
      // Release the camera so other apps can use it while we are hidden.
      _closeCamera();
    }
  }

  void _startCamera() {
    if (_isWanted) return;
    _isWanted = true;
    if (!_isOpening) _openCamera();
  }

  void _closeCamera() {
    _isWanted = false;
    final camera = _camera;
    if (camera == null) return;
    setState(() {
      _camera = null;
      _torchOn = false;
    });
    _released = _release(camera);
  }

  /// A camera that never started cannot be released, and need not be.
  Future<void> _release(CameraController? camera) async {
    try {
      await camera?.dispose();
    } catch (_) {}
  }

  Future<void> _openCamera() async {
    _isOpening = true;
    CameraController? opened;
    String? error;
    try {
      await _released;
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
    } catch (e) {
      error = e is CameraException && e.code.contains('AccessDenied')
          ? 'Kamera izni verilmedi. İzni telefon ayarlarından açabilir veya galeriden fotoğraf seçebilirsiniz.'
          : 'Kamera açılamadı. Galeriden fotoğraf seçebilirsiniz.';
    }
    if (!_isWanted || error != null) {
      await _release(opened);
      opened = null;
    }
    _isOpening = false;
    if (!mounted) return;
    if (opened == null && error == null) {
      // Left while it was opening, and maybe back again since.
      if (_isWanted) await _openCamera();
      return;
    }
    setState(() {
      _camera = opened;
      _cameraError = error;
    });
  }

  Future<void> _finishWith(String path, {bool fromCamera = false}) async {
    final bytes = await readLocalFileBytes(path);
    if (!mounted) return;
    if (bytes == null) {
      showMessage(context, 'Fotoğraf okunamadı. Lütfen tekrar deneyin.');
      return;
    }
    var used = path;
    if (fromCamera) {
      used = await _addToGallery(path);
      if (!mounted) return;
    }
    Navigator.of(context).pop(
      QuickPhoto(path: used, bytes: bytes, fromInAppCamera: fromCamera),
    );
  }

  /// A shot belongs in the gallery right away, also when the complaint is
  /// thrown away. Returns the file to go on with; the shot is never lost.
  Future<String> _addToGallery(String path) async {
    if (!GalleryPhotos.isSupported) return path;
    final String? saved;
    try {
      saved = await GalleryPhotos.save(path);
    } catch (_) {
      if (mounted) {
        showMessage(
          context,
          'Fotoğraf galeriye kaydedilemedi, şikayetinizde duruyor.',
        );
      }
      return path;
    }
    if (saved == null) return path;
    try {
      await File(path).delete();
    } catch (_) {
      // Android empties its cache folder by itself, too.
    }
    return saved;
  }

  Future<void> _guarded(Future<void> Function() action) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) showMessage(context, 'Fotoğraf alınamadı. Lütfen tekrar deneyin.');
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
        _galleryOpen = true;
        _closeCamera();
        QuickPhoto? photo;
        try {
          photo = await pickQuickPhoto();
        } finally {
          _galleryOpen = false;
          if (mounted && photo == null) _startCamera();
        }
        if (photo != null && mounted) Navigator.of(context).pop(photo);
      });

  Future<void> _toggleTorch() async {
    final next = !_torchOn;
    try {
      await _camera?.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {
      if (mounted) showMessage(context, 'Bu telefonda ışık açılamadı.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Theme(
      data: AppTheme.dark,
      child: MessagePlace(
        hasButton: true,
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
                  child: Center(
                    child: switch ((camera, _cameraError)) {
                      (final camera?, _) => CameraPreview(camera),
                      (_, final error?) => Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            error,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      _ => const CircularProgressIndicator(),
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                    vertical: AppSpacing.gap,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton.outlined(
                          tooltip: 'Galeriden seç',
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(56),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppSpacing.controlRadius),
                            ),
                          ),
                          onPressed: _isBusy ? null : _pickFromGallery,
                          icon: const Icon(Icons.photo_library_outlined),
                        ),
                      ),
                      _ShutterButton(
                        onPressed: _isBusy || camera == null ? null : _shoot,
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
          side: BorderSide(color: AppTheme.seed, width: 6),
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
