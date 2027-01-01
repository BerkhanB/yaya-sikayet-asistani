import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';

/// The part of the frame under the finger, with its name for screen readers.
enum CropHandle {
  inside('Çerçevenin içi', 0, 0),
  topLeft('Sol üst köşe', -1, -1),
  top('Üst kenar', 0, -1),
  topRight('Sağ üst köşe', 1, -1),
  left('Sol kenar', -1, 0),
  right('Sağ kenar', 1, 0),
  bottomLeft('Sol alt köşe', -1, 1),
  bottom('Alt kenar', 0, 1),
  bottomRight('Sağ alt köşe', 1, 1);

  const CropHandle(this.label, this.horizontal, this.vertical);

  final String label;

  /// Which side it moves: -1 left or top, 1 right or bottom, 0 neither.
  final int horizontal;
  final int vertical;
}

/// What is kept of a photo, as fractions 0..1 of the picture as it is shown
/// (its rotation applied).
@immutable
class CropFrame {
  final double left;
  final double top;
  final double width;
  final double height;

  const CropFrame(this.left, this.top, this.width, this.height);

  static const whole = CropFrame(0, 0, 1, 1);

  double get right => left + width;
  double get bottom => top + height;

  bool get isWhole => width > 0.999 && height > 0.999;

  /// The frame after [handle] was moved by [dx] and [dy]. It stays inside the
  /// picture and is never smaller than [minWidth] times [minHeight].
  CropFrame drag(
    CropHandle handle,
    double dx,
    double dy, {
    double minWidth = 0.1,
    double minHeight = 0.1,
  }) {
    if (handle == CropHandle.inside) {
      return CropFrame(
        (left + dx).clamp(0.0, math.max(0.0, 1 - width)),
        (top + dy).clamp(0.0, math.max(0.0, 1 - height)),
        width,
        height,
      );
    }
    var newLeft = left;
    var newTop = top;
    var newRight = right;
    var newBottom = bottom;
    if (handle.horizontal < 0) {
      newLeft = (left + dx).clamp(0.0, math.max(0.0, right - minWidth));
    } else if (handle.horizontal > 0) {
      newRight = (right + dx).clamp(math.min(1.0, left + minWidth), 1.0);
    }
    if (handle.vertical < 0) {
      newTop = (top + dy).clamp(0.0, math.max(0.0, bottom - minHeight));
    } else if (handle.vertical > 0) {
      newBottom = (bottom + dy).clamp(math.min(1.0, top + minHeight), 1.0);
    }
    return CropFrame(newLeft, newTop, newRight - newLeft, newBottom - newTop);
  }

  @override
  bool operator ==(Object other) =>
      other is CropFrame &&
      (other.left - left).abs() < 1e-9 &&
      (other.top - top).abs() < 1e-9 &&
      (other.width - width).abs() < 1e-9 &&
      (other.height - height).abs() < 1e-9;

  @override
  int get hashCode => Object.hash(
        left.toStringAsFixed(6),
        top.toStringAsFixed(6),
        width.toStringAsFixed(6),
        height.toStringAsFixed(6),
      );

  @override
  String toString() => 'CropFrame($left, $top, $width, $height)';
}

/// A full photo need not be decoded in all its pixels to be looked at.
ImageProvider _shown(Uint8List bytes) => ResizeImage(
      MemoryImage(bytes),
      width: 2048,
      height: 2048,
      policy: ResizeImagePolicy.fit,
    );

/// Shows a photo of the open complaint in full size. With [crop] it can also be
/// cut; the page stays until that is done, so nothing is sent in between.
Future<void> openQuickPhoto(
  BuildContext context,
  Uint8List bytes, {
  Future<void> Function(CropFrame frame)? crop,
}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _QuickPhotoPage(bytes: bytes, crop: crop),
      ),
    );

class _QuickPhotoPage extends StatefulWidget {
  final Uint8List bytes;
  final Future<void> Function(CropFrame frame)? crop;

  const _QuickPhotoPage({required this.bytes, required this.crop});

  @override
  State<_QuickPhotoPage> createState() => _QuickPhotoPageState();
}

class _QuickPhotoPageState extends State<_QuickPhotoPage> {
  bool _isCropping = false;

  Future<void> _crop() async {
    final frame = await Navigator.of(context).push<CropFrame>(
      MaterialPageRoute(builder: (_) => PhotoCropPage(bytes: widget.bytes)),
    );
    if (frame == null || !mounted) return;
    setState(() => _isCropping = true);
    try {
      await widget.crop!(frame);
      if (!mounted) return;
      // A photo shared meanwhile may have opened a page on top of this one.
      final page = ModalRoute.of(context)!;
      page.isCurrent
          ? Navigator.of(context).pop()
          : Navigator.of(context).removeRoute(page);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isCropping = false);
      showMessage(context, 'Fotoğraf kırpılamadı. Lütfen tekrar deneyin.');
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_isCropping,
        child: MessagePlace(
          hasButton: widget.crop != null,
          child: Scaffold(
            appBar: AppBar(title: const Text('Fotoğraf')),
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: _isCropping
                        ? const Center(child: CircularProgressIndicator())
                        : InteractiveViewer(
                            maxScale: 6,
                            child: SizedBox.expand(
                              child: Image(
                                image: _shown(widget.bytes),
                                fit: BoxFit.contain,
                                semanticLabel: 'Eklenen fotoğraf',
                                errorBuilder: (_, _, _) => const Center(
                                  child: Text('Fotoğraf açılamadı.'),
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (widget.crop != null)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.page),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _isCropping ? null : _crop,
                          icon: const Icon(Icons.crop),
                          label: const Text('Kırp'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// The whole photo with a frame to drag; answers with the [CropFrame], or null
/// when the user gives up or keeps everything.
class PhotoCropPage extends StatefulWidget {
  final Uint8List bytes;

  const PhotoCropPage({super.key, required this.bytes});

  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  late final ImageProvider _image = _shown(widget.bytes);
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (mounted) setState(() => _size = size);
    },
    onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    },
  );
  ImageStream? _stream;

  /// Of the picture as shown; null until it is decoded.
  Size? _size;
  bool _failed = false;
  CropFrame _frame = CropFrame.whole;

  CropFrame _startFrame = CropFrame.whole;
  Offset _startPoint = Offset.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream != null) return;
    _stream = _image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MessagePlace(
        hasButton: true,
        child: Scaffold(
          appBar: AppBar(title: const Text('Fotoğrafı kırp')),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: switch (_size) {
                    _ when _failed =>
                      const Center(child: Text('Fotoğraf açılamadı.')),
                    null => const Center(child: CircularProgressIndicator()),
                    final size => LayoutBuilder(
                        builder: (_, box) => _editor(size, box.biggest),
                      ),
                  },
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  child: Row(
                    spacing: AppSpacing.gap,
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Vazgeç'),
                        ),
                      ),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.of(context)
                              .pop(_frame.isWhole ? null : _frame),
                          child: const Text('Kırp'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  /// Side of a touch target.
  static const _touch = 48.0;

  /// Smallest frame on the screen, so that its handles stay apart.
  static const _minSide = 96.0;

  Widget _editor(Size picture, Size space) {
    // Room around the picture, so that a corner on its edge can still be held.
    final room = Size(
      math.max(1, space.width - _touch),
      math.max(1, space.height - _touch),
    );
    final shown = applyBoxFit(BoxFit.contain, picture, room).destination;
    final photo = Alignment.center.inscribe(shown, Offset.zero & space);
    final frame = Rect.fromLTWH(
      photo.left + _frame.left * photo.width,
      photo.top + _frame.top * photo.height,
      _frame.width * photo.width,
      _frame.height * photo.height,
    );

    Widget handle(CropHandle part, Rect area, {Widget? child}) =>
        Positioned.fromRect(
          rect: area,
          child: Semantics(
            container: true,
            label: part.label,
            child: GestureDetector(
              key: ValueKey(part),
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onPanStart: (details) {
                _startFrame = _frame;
                _startPoint = details.globalPosition;
              },
              onPanUpdate: (details) {
                final moved = details.globalPosition - _startPoint;
                setState(() {
                  _frame = _startFrame.drag(
                    part,
                    moved.dx / photo.width,
                    moved.dy / photo.height,
                    minWidth: math.min(1, _minSide / photo.width),
                    minHeight: math.min(1, _minSide / photo.height),
                  );
                });
              },
              child: child ?? const SizedBox.expand(),
            ),
          ),
        );

    return Stack(
      children: [
        Positioned.fromRect(
          rect: photo,
          child: Image(
            key: const ValueKey('crop-photo'),
            image: _image,
            fit: BoxFit.fill,
            semanticLabel: 'Kırpılacak fotoğraf',
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _FramePainter(photo, frame)),
          ),
        ),
        handle(CropHandle.inside, frame),
        for (final part in CropHandle.values.skip(1))
          handle(
            part,
            Rect.fromCenter(
              center: Offset(
                frame.center.dx + part.horizontal * frame.width / 2,
                frame.center.dy + part.vertical * frame.height / 2,
              ),
              width: _touch,
              height: _touch,
            ),
          ),
      ],
    );
  }
}

/// Dims what will be cut off and draws the frame with its handles.
class _FramePainter extends CustomPainter {
  final Rect photo;
  final Rect frame;

  const _FramePainter(this.photo, this.frame);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(photo)
        ..addRect(frame),
      Paint()..color = Colors.black54,
    );
    // White on black is seen on any photo.
    for (final (color, width) in [(Colors.black, 4.0), (Colors.white, 2.0)]) {
      canvas.drawRect(
        frame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color,
      );
    }
    for (final part in CropHandle.values.skip(1)) {
      final center = Offset(
        frame.center.dx + part.horizontal * frame.width / 2,
        frame.center.dy + part.vertical * frame.height / 2,
      );
      canvas.drawCircle(center, 9, Paint()..color = Colors.black);
      canvas.drawCircle(center, 7, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.photo != photo || old.frame != frame;
}
