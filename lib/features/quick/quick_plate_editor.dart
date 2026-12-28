import 'package:material_ui/material_ui.dart';

import '../../core/validators/turkish_validators.dart';
import '../../domain/services/service_interfaces.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/keyboard.dart';
import 'plate_photo_views.dart';
import 'quick_photo.dart';

/// What the user decided about a plate; [plate] is null when it is unknown.
typedef PlateAnswer = ({String? plate});

/// The one place where a plate is written or corrected, with the photo zoomed
/// in above it. Returns null when cancelled.
class QuickPlateEditor extends StatefulWidget {
  /// Plate to correct; null adds one.
  final String? current;
  final QuickPhoto? photo;

  /// Plates read from [photo] that the complaint does not have yet.
  final List<DetectedPlateBox> readPlates;

  const QuickPlateEditor({
    super.key,
    this.current,
    this.photo,
    this.readPlates = const [],
  });

  @override
  State<QuickPlateEditor> createState() => _QuickPlateEditorState();
}

class _QuickPlateEditorState extends State<QuickPlateEditor>
    with FocusAfterOpening {
  late final _field = TextEditingController(text: widget.current);
  late DetectedPlateBox? _shown = widget.readPlates
          .where((b) => b.plate == widget.current)
          .firstOrNull ??
      widget.readPlates.firstOrNull;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _use(DetectedPlateBox read) => setState(() {
        _shown = read;
        _field.text = read.plate;
        _error = null;
      });

  Future<void> _save() async {
    final typed = _field.text.trim();
    var plate = TurkishValidators.formatTurkishPlate(typed);
    if (plate == null) {
      if (!TurkishValidators.isPlausibleForeignOrSpecialPlate(typed)) {
        setState(
          () => _error =
              'Geçersiz plaka biçimi (ör. 34 ABC 123 veya 34 A 12345).',
        );
        return;
      }
      plate = typed.toUpperCase();
      final isForeign = await askYesNo(
        context,
        title: 'Yabancı veya özel plaka mı?',
        message:
            '"$plate" standart Türkiye plaka biçimine uymuyor. Yine de eklensin mi?',
        yes: 'Evet, ekle',
        no: 'Düzelt',
      );
      if (isForeign != true || !mounted) return;
    }
    Navigator.of(context).pop<PlateAnswer>((plate: plate));
  }

  Future<void> _markUnknown() async {
    final proceed = await askYesNo(
      context,
      title: 'Plakasız devam edilsin mi?',
      message:
          'Hatalı park şikayetinde ceza yazılabilmesi için plaka çok önemlidir. Fotoğrafta okunmuyorsa plakasız devam edebilirsiniz.',
      yes: 'Plakasız devam et',
      no: 'Geri dön',
    );
    if (proceed == true && mounted) {
      Navigator.of(context).pop<PlateAnswer>((plate: null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final others = widget.readPlates
        .where((b) => b.plate != _field.text.trim())
        .toList();
    return AppPage(
      title: widget.current == null ? 'Plaka ekle' : 'Plakayı düzelt',
      top: photo == null
          ? null
          : PhotoStage(
              child: PlateZoomView(imageBytes: photo.bytes, plate: _shown),
            ),
      bottom: FilledButton(
        onPressed: _save,
        child: const Text('Plakayı kaydet'),
      ),
      children: [
        TextField(
          controller: _field,
          focusNode: pageFocus,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: 'Plaka',
            hintText: 'Örn: 34 ABC 123',
            errorText: _error,
            errorMaxLines: 2,
          ),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _save(),
        ),
        if (others.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PartHeader('Fotoğrafta okunan plakalar'),
              Wrap(
                spacing: 8,
                children: [
                  for (final read in others)
                    ActionChip(
                      label: Text(read.plate),
                      onPressed: () => _use(read),
                    ),
                ],
              ),
            ],
          ),
        if (widget.current != null)
          TextButton(
            onPressed: _markUnknown,
            child: const Text('Plakayı bilmiyorum'),
          ),
      ],
    );
  }
}
