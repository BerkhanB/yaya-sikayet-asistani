import 'package:material_ui/material_ui.dart';

import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';

/// Every topic, grouped; returns the chosen one.
class QuickTopicPicker extends StatelessWidget {
  final List<ComplaintTemplate> templates;
  final String selectedId;

  const QuickTopicPicker({
    super.key,
    required this.templates,
    required this.selectedId,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Konuyu değiştir')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          for (final group in kTemplateGroups) ...[
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Text(
                group.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            // A topic in several groups is listed once, under its first group.
            for (final t in templates)
              if (t.groupIds.firstOrNull == group.id)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t.shortTitle),
                  subtitle: Text(t.title),
                  selected: t.id == selectedId,
                  trailing: t.id == selectedId ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(t),
                ),
          ],
        ],
      ),
    );
  }
}

/// Institutions that accept this topic at this address; returns chosen ids.
class QuickPortalPicker extends StatefulWidget {
  final List<PortalAdapter> available;
  final List<String> selectedIds;
  final bool isParking;

  const QuickPortalPicker({
    super.key,
    required this.available,
    required this.selectedIds,
    required this.isParking,
  });

  @override
  State<QuickPortalPicker> createState() => _QuickPortalPickerState();
}

class _QuickPortalPickerState extends State<QuickPortalPicker> {
  late final Set<String> _selected = {...widget.selectedIds};

  static String? _note(PortalAdapter portal) {
    if (portal.isWhatsAppChannel) return 'WhatsApp mesajı olarak gider';
    if (portal.authMode == PortalAuthMode.edevletManual) {
      return 'e-Devlet girişi ister';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final showParkingNote = widget.isParking &&
        widget.available.any(
          (p) =>
              _selected.contains(p.id) &&
              (p.role == PortalRole.districtMunicipality ||
                  p.role == PortalRole.metropolitanMunicipality),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Kurumu değiştir')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: [
                  for (final portal in widget.available)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(portal.displayName),
                      subtitle: switch (_note(portal)) {
                        final note? => Text(note),
                        null => null,
                      },
                      value: _selected.contains(portal.id),
                      onChanged: (on) => setState(
                        () => on == true
                            ? _selected.add(portal.id)
                            : _selected.remove(portal.id),
                      ),
                    ),
                  if (showParkingNote)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'Belediyeler hatalı park cezası kesmez, bildirimi 112\'ye yönlendirir. Belediyeyi duba veya zabıta denetimi de istiyorsanız ekleyin.',
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => Navigator.of(context).pop([
                            for (final p in widget.available)
                              if (_selected.contains(p.id)) p.id,
                          ]),
                  child: const Text('Kurumu kaydet'),
                ),
              ),
            ),
          ],
        ),
      ),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Metni değiştir')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                children: [
                  for (final part in widget.parts) ...[
                    TextField(
                      controller: _fields[part.key],
                      minLines: 6,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        labelText: part.label,
                        helperText:
                            '${_text(part).length} / ${part.maxLength} karakter',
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
                    const SizedBox(height: 20),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: widget.parts.every(_fits)
                      ? () => Navigator.of(context).pop({
                            for (final p in widget.parts)
                              if (_text(p) != p.generated.trim())
                                p.key: _text(p),
                          })
                      : null,
                  child: const Text('Metni kaydet'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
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

class _QuickLineEditorState extends State<QuickLineEditor> {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          children: [
            TextField(
              controller: _field,
              autofocus: true,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: widget.title,
                hintText: widget.hint,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(_field.text.trim()),
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );
  }
}
