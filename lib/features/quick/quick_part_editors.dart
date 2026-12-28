import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_capabilities.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_description.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/keyboard.dart';

/// Institutions that accept this topic at this address; returns chosen ids.
class QuickPortalPicker extends StatefulWidget {
  final List<PortalAdapter> available;
  final List<String> selectedIds;

  /// The topic's own choice at this address.
  final List<String> recommendedIds;
  final bool isParking;
  final bool onMainRoad;

  /// Who looks after this topic; empty when there is nothing to explain.
  final String authorityNote;

  const QuickPortalPicker({
    super.key,
    required this.available,
    required this.selectedIds,
    required this.recommendedIds,
    required this.isParking,
    required this.onMainRoad,
    this.authorityNote = '',
  });

  @override
  State<QuickPortalPicker> createState() => _QuickPortalPickerState();
}

class _QuickPortalPickerState extends State<QuickPortalPicker> {
  late final Set<String> _selected = {...widget.selectedIds};
  final _error = GlobalKey();
  bool _triedToSave = false;

  void _save() {
    if (_selected.isEmpty) {
      setState(() => _triedToSave = true);
      WidgetsBinding.instance
          .addPostFrameCallback((_) => scrollToPart(_error.currentContext));
      return;
    }
    Navigator.of(context).pop([
      for (final p in widget.available)
        if (_selected.contains(p.id)) p.id,
    ]);
  }

  Widget _buildPortal(PortalAdapter portal) {
    final isRecommended = widget.recommendedIds.contains(portal.id);
    final theme = Theme.of(context);
    return Card(
      child: CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(portal.displayName, style: theme.textTheme.titleMedium),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isRecommended)
              Text(
                'Önerilen',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            for (final line in [
              portal.reasonFor(
                isParking: widget.isParking,
                onMainRoad: widget.onMainRoad,
              ),
              portal.submissionMethod(
                opensAutofill: PlatformCapabilities.supportsWebViewAutofill,
              ),
              ?portal.signIn,
            ])
              Text(line),
            if (portal.warning case final warning?)
              Text(
                warning,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
          ],
        ),
        value: _selected.contains(portal.id),
        onChanged: (on) => setState(
          () => on == true
              ? _selected.add(portal.id)
              : _selected.remove(portal.id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recommended = [
      for (final p in widget.available)
        if (widget.recommendedIds.contains(p.id)) p,
    ];
    final others = [
      for (final p in widget.available)
        if (!recommended.contains(p)) p,
    ];
    final count = _selected.length;
    return AppPage(
      title: 'Kurum seçimi',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            count > 1
                ? '$count kurum seçildi, $count ayrı başvuru hazırlanır'
                : '$count kurum seçildi',
            textAlign: TextAlign.center,
          ),
          FilledButton(
            onPressed: _save,
            child: const Text('Seçimi kaydet'),
          ),
        ],
      ),
      children: [
        if (_triedToSave && _selected.isEmpty)
          NoticeCard(
            key: _error,
            tone: NoticeTone.error,
            title: 'En az bir kurum seçin',
          ),
        if (widget.authorityNote.isNotEmpty) Text(widget.authorityNote),
        if (recommended.isNotEmpty) ...[
          PartHeader(
            recommended.length > 1 ? 'Önerilen kurumlar' : 'Önerilen kurum',
          ),
          for (final portal in recommended) _buildPortal(portal),
        ],
        if (others.isNotEmpty) ...[
          PartHeader(recommended.isEmpty ? 'Kurumlar' : 'Diğer kurumlar'),
          for (final portal in others) _buildPortal(portal),
        ],
      ],
    );
  }
}

/// One text to send, with the version the app wrote and the sites' limits.
class QuickTextPart {
  final String key;
  final String label;
  final String current;
  final String generated;
  final int minLength;
  final int maxLength;

  const QuickTextPart({
    required this.key,
    required this.label,
    required this.current,
    required this.generated,
    required this.minLength,
    required this.maxLength,
  });
}

/// Returns only the texts that differ from what the app wrote.
class QuickTextEditor extends StatefulWidget {
  final List<QuickTextPart> parts;

  const QuickTextEditor({super.key, required this.parts});

  @override
  State<QuickTextEditor> createState() => _QuickTextEditorState();
}

class _QuickTextEditorState extends State<QuickTextEditor> {
  late final Map<String, TextEditingController> _fields = {
    for (final p in widget.parts) p.key: TextEditingController(text: p.current),
  };

  late final Map<String, GlobalKey> _parts = {
    for (final p in widget.parts) p.key: GlobalKey(),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  String _text(QuickTextPart part) => _fields[part.key]!.text.trim();

  bool _fits(QuickTextPart part) {
    final length = _text(part).length;
    return length >= part.minLength && length <= part.maxLength;
  }

  /// A text that does not fit already says why under its field.
  void _save() {
    for (final part in widget.parts) {
      if (_fits(part)) continue;
      scrollToPart(_parts[part.key]!.currentContext);
      showMessage(context, '${part.label}: metnin uzunluğunu düzeltin.');
      return;
    }
    Navigator.of(context).pop({
      for (final p in widget.parts)
        if (_text(p) != p.generated.trim()) p.key: _text(p),
    });
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'Metni değiştir',
        bottom: FilledButton(
          onPressed: _save,
          child: const Text('Metni kaydet'),
        ),
        children: [
          for (final part in widget.parts) ...[
            TextField(
              key: _parts[part.key],
              controller: _fields[part.key],
              minLines: 6,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: part.label,
                helperText: '${_text(part).length} / ${part.maxLength} karakter',
                errorText: _fits(part)
                    ? null
                    : '${part.minLength} ile ${part.maxLength} karakter arasında olmalı (şu an ${_text(part).length})',
                errorMaxLines: 2,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_text(part) != part.generated.trim())
              TextButton(
                onPressed: () => setState(
                  () => _fields[part.key]!.text = part.generated,
                ),
                child: const Text('Uygulamanın metnine dön'),
              ),
          ],
        ],
      );
}

/// Edits one short free text; returns the new text, possibly empty.
class QuickLineEditor extends StatefulWidget {
  final String title;
  final String hint;
  final String initial;

  const QuickLineEditor({
    super.key,
    required this.title,
    required this.hint,
    required this.initial,
  });

  @override
  State<QuickLineEditor> createState() => _QuickLineEditorState();
}

class _QuickLineEditorState extends State<QuickLineEditor>
    with FocusAfterOpening {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: widget.title,
        bottom: FilledButton(
          onPressed: () => Navigator.of(context).pop(_field.text.trim()),
          child: const Text('Kaydet'),
        ),
        children: [
          TextField(
            controller: _field,
            focusNode: pageFocus,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: widget.title,
              hintText: widget.hint,
            ),
          ),
        ],
      );
}
