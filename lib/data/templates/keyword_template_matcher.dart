import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/service_interfaces.dart';

/// Phase 1 lightweight local template matcher (zero model / zero network).
/// Can be swapped cleanly with an on-device TFLite/ONNX classifier in Phase 3.
class KeywordTemplateMatcher implements TemplateMatcherService {
  @override
  Future<List<TemplateMatch>> rankTemplates(
    String freeText,
    List<ComplaintTemplate> templates, {
    bool hasPlate = false,
  }) async {
    final normalizedText = TurkishValidators.foldToAsciiUpper(freeText);
    final tokens = normalizedText
        .split(RegExp(r'[^A-Z0-9]+'))
        .where((t) => t.length >= 2)
        .toSet();

    final matches = <TemplateMatch>[];

    for (final template in templates) {
      var score = 0.0;
      final matched = <String>[];

      for (final rawKw in template.keywords) {
        final kw = TurkishValidators.foldToAsciiUpper(rawKw);
        if (kw.isEmpty) continue;

        if (kw.contains(' ')) {
          // Multi-word phrase match gets higher weight.
          if (normalizedText.contains(kw)) {
            score += 3.0;
            matched.add(rawKw);
          }
        } else {
          if (tokens.contains(kw)) {
            score += 2.0;
            matched.add(rawKw);
          } else if (kw.length >= 4 && normalizedText.contains(kw)) {
            // Prefix/root stem match for Turkish suffixes (e.g. "kaldırımda" -> "kaldirim")
            score += 1.4;
            matched.add(rawKw);
          }
        }
      }

      if (hasPlate && template.requiresPlate) {
        score += 3.5;
        matched.add('plaka');
      }

      matches.add(
        TemplateMatch(
          template: template,
          score: score,
          matchedKeywords: matched,
        ),
      );
    }

    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches;
  }
}
