import 'package:material_ui/material_ui.dart';

import '../../core/validators/turkish_validators.dart';
import '../../data/geo/istanbul_address_directory.dart';

/// Editable ComboBox combining direct text entry, inline Turkish-insensitive
/// suggestion chips, and a searchable modal bottom-sheet picker with a clear
/// "use what I typed" fallback for unlisted/non-Istanbul locations.
class SearchableOptionField extends StatefulWidget {
  final TextEditingController controller;
  final String labelText;
  final String? hintText;
  final String? helperText;
  final List<String> options;
  final List<String> prioritizedOptions;
  final bool isLoadingOptions;
  final ValueChanged<String> onChanged;
  final String pickerTitle;
  final String pickerSearchHint;
  final Key? fieldKey;
  final Key? dropdownButtonKey;

  const SearchableOptionField({
    super.key,
    required this.controller,
    required this.labelText,
    this.hintText,
    this.helperText,
    required this.options,
    this.prioritizedOptions = const [],
    this.isLoadingOptions = false,
    required this.onChanged,
    required this.pickerTitle,
    this.pickerSearchHint = 'Ara veya yeni yaz...',
    this.fieldKey,
    this.dropdownButtonKey,
  });

  @override
  State<SearchableOptionField> createState() => _SearchableOptionFieldState();
}

class _SearchableOptionFieldState extends State<SearchableOptionField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusOrTextChanged);
    widget.controller.addListener(_onFocusOrTextChanged);
  }

  @override
  void didUpdateWidget(covariant SearchableOptionField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onFocusOrTextChanged);
      widget.controller.addListener(_onFocusOrTextChanged);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusOrTextChanged);
    widget.controller.removeListener(_onFocusOrTextChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusOrTextChanged() {
    if (mounted) setState(() {});
  }

  void _applySelection(String value) {
    widget.controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    widget.onChanged(value);
  }

  Future<void> _openPickerSheet() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SearchableOptionPickerSheet(
        title: widget.pickerTitle,
        searchHint: widget.pickerSearchHint,
        options: widget.options,
        prioritizedOptions: widget.prioritizedOptions,
        initialQuery: widget.controller.text.trim(),
      ),
    );
    if (selected == null || !mounted) return;
    _applySelection(selected);
  }

  @override
  Widget build(BuildContext context) {
    final currentText = widget.controller.text.trim();
    final foldedCurrent = TurkishValidators.foldToAsciiUpper(currentText);
    final hasExactMatch = currentText.isNotEmpty &&
        widget.options.any(
          (o) => TurkishValidators.foldToAsciiUpper(o) == foldedCurrent,
        );

    final inlineSuggestions = (_focusNode.hasFocus &&
            currentText.isNotEmpty &&
            !hasExactMatch &&
            widget.options.isNotEmpty)
        ? IstanbulAddressDirectory.filterOptions(
            widget.options,
            currentText,
            prioritize: widget.prioritizedOptions,
            limit: 5,
          )
        : const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          focusNode: _focusNode,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            helperText: widget.helperText,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              key: widget.dropdownButtonKey,
              tooltip: widget.pickerTitle,
              icon: Icon(
                widget.isLoadingOptions
                    ? Icons.hourglass_top
                    : Icons.arrow_drop_down,
              ),
              onPressed: _openPickerSheet,
            ),
          ),
          onChanged: widget.onChanged,
        ),
        if (inlineSuggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: inlineSuggestions
                  .map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        onPressed: () {
                          _applySelection(s);
                          _focusNode.unfocus();
                        },
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class _SearchableOptionPickerSheet extends StatefulWidget {
  final String title;
  final String searchHint;
  final List<String> options;
  final List<String> prioritizedOptions;
  final String initialQuery;

  const _SearchableOptionPickerSheet({
    required this.title,
    required this.searchHint,
    required this.options,
    required this.prioritizedOptions,
    required this.initialQuery,
  });

  @override
  State<_SearchableOptionPickerSheet> createState() =>
      _SearchableOptionPickerSheetState();
}

class _SearchableOptionPickerSheetState
    extends State<_SearchableOptionPickerSheet> {
  late final TextEditingController _searchCtrl;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim();
    final filtered = IstanbulAddressDirectory.filterOptions(
      widget.options,
      query,
      prioritize: widget.prioritizedOptions,
      limit: 150,
    );
    final foldedQuery = TurkishValidators.foldToAsciiUpper(query);
    final hasExactMatch = query.isNotEmpty &&
        widget.options.any(
          (o) => TurkishValidators.foldToAsciiUpper(o) == foldedQuery,
        );
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (widget.options.isNotEmpty)
                          Text(
                            '${widget.options.length} kayıt',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: widget.searchHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length +
                    ((query.isNotEmpty && !hasExactMatch) ? 1 : 0) +
                    (widget.options.isEmpty ? 1 : 0),
                itemBuilder: (ctx, idx) {
                  if (widget.options.isEmpty && idx == 0) {
                    return const ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text(
                        'Bu ilçe için çevrimdışı liste bulunamadı; serbest yazıp kullanabilirsiniz.',
                      ),
                    );
                  }
                  final offset = widget.options.isEmpty ? 1 : 0;
                  final customIdx = offset;
                  if (query.isNotEmpty && !hasExactMatch && idx == customIdx) {
                    return ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: Text('Listede yoksa yazdığımı kullan: "$query"'),
                      onTap: () => Navigator.of(ctx).pop(query),
                    );
                  }
                  final listIdx = idx -
                      offset -
                      ((query.isNotEmpty && !hasExactMatch) ? 1 : 0);
                  final item = filtered[listIdx];
                  final isPriority = widget.prioritizedOptions.any(
                    (p) =>
                        TurkishValidators.foldToAsciiUpper(p) ==
                        TurkishValidators.foldToAsciiUpper(item),
                  );
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      isPriority
                          ? Icons.history
                          : Icons.location_on_outlined,
                      size: 18,
                    ),
                    title: Text(item),
                    onTap: () => Navigator.of(ctx).pop(item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
