import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_template.dart';
import '../shared/app_widgets.dart';
import '../shared/keyboard.dart';
import '../shared/saved_photos.dart';
import 'quick_photo.dart';

/// Topics whose place on the road is asked, with the car and its plate.
const kParkingGroupId = 'hatali_park';

/// The chosen topic. [note] is what the user wrote about the problem and wants
/// in the official text; null when the topic was only searched for.
typedef TopicChoice = ({ComplaintTemplate topic, String? note});

typedef TopicSuggester = Future<List<TemplateMatch>> Function(String text);

IconData _groupIcon(String? groupId) => switch (groupId) {
      kParkingGroupId => Icons.directions_car_outlined,
      'kaldirim_isgali' => Icons.block,
      'yaya_altyapi' => Icons.construction,
      'temizlik_aydinlatma' => Icons.lightbulb_outline,
      _ => Icons.report_outlined,
    };

/// Topics of one main category; a topic in several is listed in its first one.
List<ComplaintTemplate> _topicsOf(
  TemplateGroup group,
  List<ComplaintTemplate> all,
) =>
    all.where((t) => t.mainGroup == group).toList();

const _searchDecoration = InputDecoration(
  labelText: 'Ara veya sorunu kısaca yazın',
  prefixIcon: Icon(Icons.search),
);

/// Topics as small buttons that are chosen with one tap.
class TopicChips extends StatelessWidget {
  final List<ComplaintTemplate> topics;
  final ValueChanged<ComplaintTemplate> onTap;

  const TopicChips({super.key, required this.topics, required this.onTap});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          for (final topic in topics)
            ActionChip(
              label: Text(topic.label),
              onPressed: () => onTap(topic),
            ),
        ],
      );
}

/// Search, frequent topics and every topic under its category, one category
/// open at a time.
class TopicBrowser extends StatefulWidget {
  final List<ComplaintTemplate> templates;
  final List<ComplaintTemplate> mostUsed;
  final TopicSuggester suggest;
  final String? selectedId;
  final String? openGroupId;

  /// Offers to put a described problem into the official text.
  final bool canAddNote;

  /// Opened to search, so the keyboard comes up at once.
  final bool startsWithSearch;
  final ValueChanged<TopicChoice> onChoose;

  const TopicBrowser({
    super.key,
    required this.templates,
    required this.mostUsed,
    required this.suggest,
    required this.onChoose,
    this.selectedId,
    this.openGroupId,
    this.canAddNote = true,
    this.startsWithSearch = false,
  });

  @override
  State<TopicBrowser> createState() => _TopicBrowserState();
}

class _TopicBrowserState extends State<TopicBrowser>
    with FocusAfterOpening {
  @override
  bool get focusesAfterOpening => widget.startsWithSearch;

  String _text = '';
  List<ComplaintTemplate> _found = const [];
  int _search = 0;
  bool _addsNote = true;
  late String? _openGroupId = widget.openGroupId;

  /// "duba" looks for a topic; a few words describe what happened.
  bool get _isDescription =>
      widget.canAddNote && _text.split(RegExp(r'\s+')).length >= 3;

  bool _isNamed(ComplaintTemplate topic) {
    final names = TurkishValidators.foldToAsciiUpper(
      [
        topic.label,
        topic.title,
        topic.mainGroup?.title ?? '',
        for (final option in topic.subOptions) option.label,
      ].join(' '),
    );
    return TurkishValidators.foldToAsciiUpper(_text)
        .split(RegExp(r'\s+'))
        .every(names.contains);
  }

  Future<void> _find(String text) async {
    _text = text.trim();
    final search = ++_search;
    final matches = _text.isEmpty
        ? const <TemplateMatch>[]
        : await widget.suggest(_text);
    if (!mounted || search != _search) return;
    setState(() {
      _found = _text.isEmpty
          ? const []
          : {
              for (final m in matches.where((m) => m.score >= 1.4).take(3))
                m.template,
              ...widget.templates.where(_isNamed),
            }.toList();
    });
  }

  void _choose(ComplaintTemplate topic) => widget.onChoose(
        (topic: topic, note: _isDescription && _addsNote ? _text : null),
      );

  Widget _buildTopic(ComplaintTemplate topic) {
    final isSelected = topic.id == widget.selectedId;
    return ListTile(
      // Lines up with the category's name, not with its icon.
      contentPadding: const EdgeInsets.only(left: 56, right: 16),
      title: Text(topic.label),
      selected: isSelected,
      trailing: Icon(isSelected ? Icons.check : Icons.chevron_right),
      onTap: () => _choose(topic),
    );
  }

  Widget _buildGroup(TemplateGroup group) {
    final isOpen = group.id == _openGroupId;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: isOpen,
            child: ListTile(
              minTileHeight: 60,
              leading: Icon(
                _groupIcon(group.id),
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(
                group.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              trailing: Icon(isOpen ? Icons.expand_less : Icons.expand_more),
              onTap: () =>
                  setState(() => _openGroupId = isOpen ? null : group.id),
            ),
          ),
          if (isOpen)
            for (final topic in _topicsOf(group, widget.templates)) ...[
              const Divider(height: 1, indent: 56),
              _buildTopic(topic),
            ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.gap,
        children: [
          TextField(
            focusNode: pageFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.search,
            decoration: _searchDecoration,
            onChanged: _find,
          ),
          if (_text.isNotEmpty) ...[
            if (_isDescription)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _addsNote,
                onChanged: (on) => setState(() => _addsNote = on ?? false),
                title: const Text('Yazdığım başvuru metnine de eklensin'),
              ),
            if (_found.isEmpty)
              const Text('Uygun konu bulunamadı. Aşağıdaki listeden seçin.')
            else
              RowsCard(rows: [for (final topic in _found) _buildTopic(topic)]),
          ],
          // Also when nothing fits what was written.
          if (_found.isEmpty && widget.mostUsed.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PartHeader('Sık kullanılanlar'),
                TopicChips(topics: widget.mostUsed, onTap: _choose),
              ],
            ),
          for (final group in kTemplateGroups) _buildGroup(group),
        ],
      );
}

/// Every topic on a page of its own; returns the [TopicChoice].
class TopicPickerPage extends StatelessWidget {
  final List<ComplaintTemplate> templates;
  final List<ComplaintTemplate> mostUsed;
  final TopicSuggester suggest;
  final QuickPhoto? photo;
  final String? selectedId;
  final String? openGroupId;
  final bool canAddNote;
  final bool startsWithSearch;

  const TopicPickerPage({
    super.key,
    required this.templates,
    required this.mostUsed,
    required this.suggest,
    this.photo,
    this.selectedId,
    this.openGroupId,
    this.canAddNote = true,
    this.startsWithSearch = false,
  });

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    return AppPage(
      title: 'Şikayet konusu',
      children: [
        if (photo != null)
          Align(
            alignment: Alignment.centerLeft,
            child: _TapToEnlarge(
              photo: photo,
              child: PhotoThumb(bytes: photo.bytes, label: 'Fotoğrafı büyüt'),
            ),
          ),
        TopicBrowser(
          templates: templates,
          mostUsed: mostUsed,
          suggest: suggest,
          selectedId: selectedId,
          openGroupId: openGroupId,
          canAddNote: canAddNote,
          startsWithSearch: startsWithSearch,
          onChoose: (choice) => Navigator.of(context).pop(choice),
        ),
      ],
    );
  }
}

class _TapToEnlarge extends StatelessWidget {
  final QuickPhoto photo;
  final Widget child;

  const _TapToEnlarge({required this.photo, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: () => openPhoto(context, () async => photo.bytes),
          child: child,
        ),
      );
}

/// First step with a photo: what is it about? Nothing here waits for the photo
/// to be read, and nothing moves when that is done.
class PhotoTopicStep extends StatelessWidget {
  final QuickPhoto photo;

  /// A plate was read, so the car may be the problem. It is only a suggestion.
  final bool suggestsParking;
  final bool isReading;

  /// Frequent topics other than parking, which has its own answer.
  final List<ComplaintTemplate> mostUsed;
  final ValueChanged<ComplaintTemplate> onTopic;
  final VoidCallback onParking;

  /// Opens the list of all topics, at one category or ready to search.
  final void Function({String? groupId, bool search}) onBrowse;
  final Widget? extra;

  const PhotoTopicStep({
    super.key,
    required this.photo,
    required this.suggestsParking,
    required this.isReading,
    required this.mostUsed,
    required this.onTopic,
    required this.onParking,
    required this.onBrowse,
    this.extra,
  });

  /// Nothing is suggested before the whole photo was read.
  bool get _isSuggested => suggestsParking && !isReading;

  @override
  Widget build(BuildContext context) => AppPageBody(
        children: [
          Card(
            child: _TapToEnlarge(
              photo: photo,
              child: Image.memory(
                photo.bytes,
                height: 160,
                width: double.infinity,
                cacheHeight: 480,
                fit: BoxFit.cover,
                semanticLabel: 'Şikayet fotoğrafını büyüt',
                errorBuilder: (_, _, _) => const SizedBox(
                  height: 160,
                  child:
                      Center(child: Icon(Icons.image_not_supported_outlined)),
                ),
              ),
            ),
          ),
          const PageQuestion('Neyi bildirmek istiyorsunuz?'),
          TextField(
            readOnly: true,
            decoration: _searchDecoration,
            onTap: () => onBrowse(search: true),
          ),
          MarkedAnswer(
            isMarked: _isSuggested,
            text: _isSuggested ? 'Önerilen konu' : '',
            radius: AppSpacing.radius,
            child: ChoiceTile(
              icon: _groupIcon(kParkingGroupId),
              title: 'Hatalı Park',
              subtitle: isReading
                  ? 'Plaka aranıyor…'
                  : _isSuggested
                      ? 'Plaka tespit edildi'
                      : 'Yanlış yere park eden araç',
              onTap: onParking,
            ),
          ),
          for (final topic in mostUsed)
            ChoiceTile(
              icon: _groupIcon(topic.mainGroup?.id),
              title: topic.label,
              subtitle: 'Sık kullanılan',
              onTap: () => onTopic(topic),
            ),
          for (final group in kTemplateGroups)
            if (group.id != kParkingGroupId)
              ChoiceTile(
                icon: _groupIcon(group.id),
                title: group.title,
                onTap: () => onBrowse(groupId: group.id),
              ),
          OutlinedButton(
            onPressed: onBrowse,
            child: const Text('Tüm konuları göster'),
          ),
          ?extra,
        ],
      );
}
