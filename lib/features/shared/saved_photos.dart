import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'app_widgets.dart';

typedef PhotoLoader = Future<Uint8List?> Function(
  String storedPath, {
  required int maxSide,
});

/// Pictures of an earlier complaint; a tap shows one in full size.
class SavedPhotos extends StatelessWidget {
  final List<String> paths;
  final PhotoLoader load;

  const SavedPhotos({super.key, required this.paths, required this.load});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final path in paths)
            _LoadedPhoto(
              key: ValueKey(path),
              load: () => load(path, maxSide: 360),
              builder: (bytes) => Semantics(
                // A name of its own instead of one with the texts around it.
                container: true,
                button: bytes != null,
                child: InkWell(
                  onTap: bytes == null
                      ? null
                      : () => openPhoto(
                            context,
                            () => load(path, maxSide: 2048),
                          ),
                  child: PhotoThumb(
                    bytes: bytes,
                    label: bytes == null
                        ? 'Fotoğraf artık galeride yok'
                        : 'Şikayet fotoğrafını büyüt',
                  ),
                ),
              ),
            ),
        ],
      );
}

/// First picture of a complaint in a list; the row itself is what is tapped.
class CoverPhoto extends StatelessWidget {
  final String? path;
  final PhotoLoader load;

  const CoverPhoto({super.key, required this.path, required this.load});

  @override
  Widget build(BuildContext context) => switch (path) {
        null => const PhotoThumb(
            bytes: null,
            label: 'Fotoğrafsız başvuru',
            missingIcon: Icons.edit_note,
          ),
        final path => _LoadedPhoto(
            key: ValueKey(path),
            load: () => load(path, maxSide: 360),
            builder: (bytes) => PhotoThumb(
              bytes: bytes,
              label: bytes == null
                  ? 'Fotoğraf artık galeride yok'
                  : 'Şikayet fotoğrafı',
            ),
          ),
      };
}

/// Shows one picture in full size; two fingers zoom.
Future<void> openPhoto(
  BuildContext context,
  Future<Uint8List?> Function() load,
) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _PhotoPage(load: load)),
    );

class _PhotoPage extends StatelessWidget {
  final Future<Uint8List?> Function() load;

  const _PhotoPage({required this.load});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Fotoğraf')),
        body: SafeArea(
          child: Center(
            child: _LoadedPhoto(
              load: load,
              waiting: const CircularProgressIndicator(),
              builder: (bytes) => bytes == null
                  ? const Text('Fotoğraf açılamadı.')
                  : InteractiveViewer(
                      maxScale: 6,
                      child: SizedBox.expand(
                        child: Image.memory(
                          bytes,
                          fit: BoxFit.contain,
                          semanticLabel: 'Şikayet fotoğrafı',
                        ),
                      ),
                    ),
            ),
          ),
        ),
      );
}

/// Loads once, not again on every rebuild of the list.
class _LoadedPhoto extends StatefulWidget {
  final Future<Uint8List?> Function() load;
  final Widget Function(Uint8List? bytes) builder;
  final Widget waiting;

  const _LoadedPhoto({
    super.key,
    required this.load,
    required this.builder,
    this.waiting = const SizedBox.square(dimension: PhotoThumb.size),
  });

  @override
  State<_LoadedPhoto> createState() => _LoadedPhotoState();
}

class _LoadedPhotoState extends State<_LoadedPhoto> {
  late final Future<Uint8List?> _photo = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _photo,
        builder: (_, result) => result.connectionState != ConnectionState.done
            ? widget.waiting
            : widget.builder(result.data),
      );
}
