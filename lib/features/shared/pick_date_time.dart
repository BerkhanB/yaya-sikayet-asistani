import 'package:material_ui/material_ui.dart';

/// Asks for the incident date, then the time; null when either is cancelled.
Future<DateTime?> pickIncidentDateTime(
  BuildContext context,
  DateTime current,
) async {
  final date = await showDatePicker(
    context: context,
    initialDate: current,
    firstDate: DateTime(2020),
    lastDate: DateTime.now().add(const Duration(days: 1)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}
