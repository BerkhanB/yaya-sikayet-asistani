import 'package:material_ui/material_ui.dart';

import '../../core/validators/turkish_validators.dart';

/// Asks for a plate when there is no photo to read it from. Returns it in the
/// official format, or null when cancelled or not valid.
Future<String?> askPlate(BuildContext context) async {
  var typed = '';
  final added = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Plaka Ekle'),
      content: TextField(
        autofocus: true,
        onChanged: (value) => typed = value,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          hintText: 'Örn: 34 ABC 123',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(typed.trim()),
          child: const Text('Ekle'),
        ),
      ],
    ),
  );

  if (added == null || added.isEmpty || !context.mounted) return null;
  String? formatted = TurkishValidators.formatTurkishPlate(added);
  if (formatted == null) {
    if (!TurkishValidators.isPlausibleForeignOrSpecialPlate(added)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Geçersiz plaka biçimi (ör. 34 ABC 123 veya 34 A 12345).',
          ),
        ),
      );
      return null;
    }
    final upper = added.toUpperCase();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yabancı / Özel Plaka Olarak Ekle'),
        content: Text(
          '"$upper" standart Türkiye plaka biçimine uymuyor. Yabancı veya özel plaka olarak eklemek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Evet, Ekle'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    formatted = upper;
  }
  return formatted;
}
