import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_record.dart';

/// Finds earlier complaints by topic, address, plate or tracking number.
abstract final class HistorySearch {
  /// Every word of [query] has to occur; upper case, Turkish letters and the
  /// spaces of a plate do not matter.
  static bool matches(
    ComplaintRecord record,
    String query, {
    String topicLabel = '',
  }) {
    final text = TurkishValidators.foldToAsciiUpper(
      [
        topicLabel,
        record.templateTitle,
        record.city,
        record.district,
        record.neighborhood,
        record.street,
        record.extraAddress,
        for (final plate in record.plates) ...[
          plate,
          TurkishValidators.canonicalPlate(plate),
        ],
        for (final submission in record.submissions) submission.trackingNumber,
      ].join(' '),
    );
    return TurkishValidators.foldToAsciiUpper(query)
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }
}
