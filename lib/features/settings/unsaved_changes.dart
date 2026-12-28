import 'package:material_ui/material_ui.dart';

import '../shared/dialogs.dart';

/// Asks before a page with changes that are not saved is left.
class UnsavedChangesGuard extends StatelessWidget {
  final bool Function() hasChanges;

  /// Answers false when something has to be corrected first.
  final Future<bool> Function() save;
  final Widget child;

  const UnsavedChangesGuard({
    super.key,
    required this.hasChanges,
    required this.save,
    required this.child,
  });

  Future<void> _leave(BuildContext context) async {
    if (hasChanges()) {
      final wantsSave = await askYesNo(
        context,
        title: 'Değişiklikler kaydedilsin mi?',
        message: 'Yaptığınız değişiklikler henüz kaydedilmedi.',
        yes: 'Kaydet',
        no: 'Kaydetme',
      );
      if (wantsSave == null || wantsSave && !await save()) return;
    }
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave(context);
        },
        child: child,
      );
}
