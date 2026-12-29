import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Short message at the bottom; it always goes away by itself.
void showMessage(BuildContext context, String text, {SnackBarAction? action}) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: action,
          // Flutter keeps a message with a button until it is tapped.
          persist: false,
          duration: Duration(seconds: action == null ? 4 : 6),
        ),
      );

Future<void> copyText(
  BuildContext context,
  String text, {
  required String message,
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showMessage(context, message);
}

/// Opens [url] in the phone's browser; without one the address is copied.
Future<void> openWebPage(BuildContext context, String url) async {
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // Handled like a phone without a browser.
  }
  if (opened || !context.mounted) return;
  await copyText(context, url, message: 'Sayfa açılamadı, adresi kopyalandı.');
}

/// Asks a question with two answers. True for [yes], false for [no] and null
/// when the user closes the question without answering.
Future<bool?> askYesNo(
  BuildContext context, {
  required String title,
  required String message,
  required String yes,
  required String no,
  bool mustAnswer = false,
}) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: !mustAnswer,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(no),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(yes),
          ),
        ],
      ),
    );

/// Asks a question with more than two answers, one under the other; the first is
/// the suggested one. Null when closed without answering.
Future<T?> askChoice<T>(
  BuildContext context, {
  required String title,
  required String message,
  required List<(T, String)> choices,
}) =>
    showDialog<T>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(message),
              const SizedBox(height: 4),
              for (final (index, (value, label)) in choices.indexed)
                index == 0
                    ? FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(value),
                        child: Text(label, textAlign: TextAlign.center),
                      )
                    : OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(value),
                        child: Text(label, textAlign: TextAlign.center),
                      ),
            ],
          ),
        ),
      ),
    );

/// Tells something the user has to read; it has one button.
Future<void> tell(
  BuildContext context, {
  required String title,
  required String message,
  String button = 'Tamam',
}) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(button),
          ),
        ],
      ),
    );

/// Asks for one text; null when cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  required String confirm,
  String initial = '',
  int maxLines = 1,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: title,
        label: label,
        confirm: confirm,
        initial: initial,
        maxLines: maxLines,
      ),
    );

class _TextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String confirm;
  final String initial;
  final int maxLines;

  const _TextDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.initial,
    required this.maxLines,
  });

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _field,
          autofocus: true,
          maxLines: widget.maxLines,
          decoration: InputDecoration(labelText: widget.label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_field.text.trim()),
            child: Text(widget.confirm),
          ),
        ],
      );
}
