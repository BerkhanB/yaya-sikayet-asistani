import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/service_interfaces.dart';
import '../shared/app_widgets.dart';
import 'plate_photo_views.dart';
import 'quick_photo.dart';

/// Where the car stands, with the topic and detail it stands for.
class ParkingPlace {
  final String label;
  final IconData icon;
  final String templateId;
  final String subOptionId;

  const ParkingPlace(this.label, this.icon, this.templateId, this.subOptionId);

  /// Always in this order, so repeated reports become a habit.
  static const all = [
    ParkingPlace(
      'Kaldırıma',
      Icons.directions_walk,
      'sidewalk_parking_vehicle',
      'on_sidewalk',
    ),
    ParkingPlace(
      'Engelli rampasına',
      Icons.accessible,
      'sidewalk_parking_ramp',
      'in_front_of_ramp',
    ),
    ParkingPlace(
      'Yaya geçidine',
      Icons.transfer_within_a_station,
      'sidewalk_parking_crosswalk',
      'on_crosswalk',
    ),
    ParkingPlace(
      'Durağa',
      Icons.directions_bus_outlined,
      'sidewalk_parking_crosswalk',
      'at_bus_stop',
    ),
  ];

  /// Every other detail of the parking topics.
  static List<ParkingPlace> othersIn(List<ComplaintTemplate> templates) => [
        for (final topic in templates)
          if (topic.requiresPlate)
            for (final option in topic.subOptions)
              if (!all.any(
                (p) => p.templateId == topic.id && p.subOptionId == option.id,
              ))
                ParkingPlace(
                  option.label,
                  Icons.directions_car_outlined,
                  topic.id,
                  option.id,
                ),
      ];
}

/// The three answers to a plate that was read from the photo.
class PlateAnswers extends StatelessWidget {
  final VoidCallback onCorrect;
  final VoidCallback onEdit;
  final VoidCallback onUnknown;

  const PlateAnswers({
    super.key,
    required this.onCorrect,
    required this.onEdit,
    required this.onUnknown,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpacing.gap),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onCorrect,
                  child: const Text('Doğru'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onEdit,
                  child: const Text('Düzenle'),
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: onUnknown,
            child: const Text('Plakayı bilmiyorum'),
          ),
        ],
      );
}

/// The car, its plate and where it stands, on one page. The plate is optional
/// and never keeps the user from choosing the place.
class ParkingStep extends StatefulWidget {
  /// Null for a complaint without a photo.
  final QuickPhoto? photo;

  /// Cars with a readable plate in [photo].
  final List<DetectedPlateBox> cars;
  final DetectedPlateBox? selected;
  final ValueChanged<DetectedPlateBox> onSelect;

  /// Still looking for plates.
  final bool isReading;
  final PlateCandidate? plate;

  /// The user went on without a plate.
  final bool isPlateSkipped;
  final VoidCallback onPlateCorrect;
  final VoidCallback onEditPlate;
  final VoidCallback onPlateUnknown;
  final List<ParkingPlace> otherPlaces;
  final ValueChanged<ParkingPlace> onPlace;

  const ParkingStep({
    super.key,
    required this.photo,
    required this.cars,
    required this.selected,
    required this.onSelect,
    required this.isReading,
    required this.plate,
    required this.isPlateSkipped,
    required this.onPlateCorrect,
    required this.onEditPlate,
    required this.onPlateUnknown,
    required this.otherPlaces,
    required this.onPlace,
  });

  @override
  State<ParkingStep> createState() => _ParkingStepState();
}

class _ParkingStepState extends State<ParkingStep> {
  bool _showOthers = false;
  final _placePart = GlobalKey();

  Widget? _buildPhoto() {
    final photo = widget.photo;
    final selected = widget.selected;
    if (photo == null) return null;
    return PhotoStage(
      child: selected == null
          ? PlateZoomView(imageBytes: photo.bytes)
          : CarPhotoView(
              imageBytes: photo.bytes,
              cars: widget.cars,
              selected: selected,
              onSelect: widget.onSelect,
            ),
    );
  }

  Widget _buildPlate(BuildContext context) {
    final photo = widget.photo;
    final plate = widget.plate;
    final text = Theme.of(context).textTheme;
    if (plate == null) {
      final isReading = widget.isReading && !widget.isPlateSkipped;
      return RowsCard(
        rows: [
          SummaryRow(
            state: isReading ? PartState.busy : PartState.add,
            title: 'Plaka',
            detail: isReading
                ? 'Plaka aranıyor…'
                : widget.isPlateSkipped
                    ? 'Plakasız devam edebilirsiniz.'
                    : photo == null
                        ? 'Biliyorsanız ekleyin.'
                        : 'Plaka tespit edilemedi.',
            action: 'Plaka ekle',
            semanticAction: 'Plaka ekle',
            onPressed: widget.onEditPlate,
          ),
        ],
      );
    }
    if (plate.isVerified) {
      return RowsCard(
        rows: [
          SummaryRow(
            state: PartState.done,
            title: 'Plaka',
            value: plate.plate,
            detail: 'Doğrulandı',
            action: 'Değiştir',
            semanticAction: 'Plakayı değiştir',
            onPressed: widget.onEditPlate,
          ),
        ],
      );
    }
    return AppPanel(
      children: [
        const PartHeader('Tespit edilen plaka'),
        if (widget.cars.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Başka bir araçsa fotoğrafta üstüne dokunun.',
              style: text.bodyMedium,
            ),
          ),
        if (photo != null && widget.selected != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
              child: SizedBox(
                height: 84,
                width: double.infinity,
                // Only to compare; "Düzenle" has the one that can be moved.
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black,
                    child: PlateZoomView(
                      imageBytes: photo.bytes,
                      plate: widget.selected,
                    ),
                  ),
                ),
              ),
            ),
          ),
        PlateSign(plate.plate),
        PlateAnswers(
          onCorrect: widget.onPlateCorrect,
          onEdit: widget.onEditPlate,
          onUnknown: widget.onPlateUnknown,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AppPageBody(
        top: _buildPhoto(),
        nextStep: _placePart,
        children: [
          _buildPlate(context),
          Column(
            key: _placePart,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.gap,
            children: [
              const PageQuestion('Araç nereye park etmiş?'),
              for (final place in ParkingPlace.all)
                ChoiceTile(
                  icon: place.icon,
                  title: place.label,
                  onTap: () => widget.onPlace(place),
                ),
              if (_showOthers)
                RowsCard(
                  rows: [
                    for (final place in widget.otherPlaces)
                      ListTile(
                        title: Text(place.label),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => widget.onPlace(place),
                      ),
                  ],
                )
              else
                ChoiceTile(
                  icon: Icons.more_horiz,
                  title: 'Diğer park ihlalleri',
                  onTap: () => setState(() => _showOthers = true),
                ),
            ],
          ),
        ],
      );
}
