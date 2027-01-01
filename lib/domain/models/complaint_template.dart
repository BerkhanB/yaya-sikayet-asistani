class TemplateGroup {
  final String id;
  final String title;
  final String shortTitle;

  const TemplateGroup({
    required this.id,
    required this.title,
    required this.shortTitle,
  });
}

const List<TemplateGroup> kTemplateGroups = [
  TemplateGroup(
    id: 'hatali_park',
    title: 'Hatalı Park',
    shortTitle: 'Hatalı Park',
  ),
  TemplateGroup(
    id: 'kaldirim_isgali',
    title: 'Kaldırım İşgali',
    shortTitle: 'Kaldırım İşgali',
  ),
  TemplateGroup(
    id: 'yaya_altyapi',
    title: 'Yaya Altyapısı & Güvenlik',
    shortTitle: 'Altyapı & Güvenlik',
  ),
  TemplateGroup(
    id: 'temizlik_aydinlatma',
    title: 'Temizlik, Bitki & Aydınlatma',
    shortTitle: 'Temizlik & Aydınlatma',
  ),
];

/// Default target of topics the metropolitan municipality looks after. Any
/// other municipal id stands for the district municipality of the place.
const kMetropolitanPortal = 'metropolitan_municipality';

class TemplateSubOption {
  final String id;
  final String label;
  final String text;
  final String shortText;

  /// What is asked for with this detail, for texts with `{talep_aksiyonu}`.
  final String actionText;

  /// Shown when the danger cannot wait for a written complaint.
  final String safetyAlert;

  /// First the district's job on an ana arter as well, e.g. a building site:
  /// whoever gave the permit inspects it.
  final bool isDistrictMatter;

  const TemplateSubOption({
    required this.id,
    required this.label,
    required this.text,
    this.shortText = '',
    this.actionText = '',
    this.safetyAlert = '',
    this.isDistrictMatter = false,
  });

  factory TemplateSubOption.fromJson(Map<String, dynamic> json) {
    return TemplateSubOption(
      id: json['id'] as String,
      label: json['label'] as String,
      text: json['text'] as String,
      shortText: (json['shortText'] ?? '') as String,
      actionText: (json['actionText'] ?? '') as String,
      safetyAlert: (json['safetyAlert'] ?? '') as String,
      isDistrictMatter: (json['isDistrictMatter'] ?? false) as bool,
    );
  }
}

class ComplaintTemplate {
  final String id;
  final String title;
  final String shortTitle;

  /// Name on the app's own screens. [title] and [shortTitle] go to the official
  /// sites and stay as they are.
  final String label;
  final String category;
  final List<String> groupIds;
  final List<String> defaultPortals;
  final String besiktasContentType;
  final bool requiresPlate;
  final List<String> keywords;
  final String bodyTemplate;
  final Map<String, String> portalBodyTemplates;
  final List<TemplateSubOption> subOptions;

  /// Parts of the text about the metropolitan municipality, and what they say
  /// in a province without one.
  final Map<String, String> elsewhere;

  /// Who looks after this problem, shown where the institution is chosen.
  final String authorityNote;
  final String optionalPromptHint;

  /// Main category the topic is listed under; a topic in several categories
  /// belongs to its first one.
  TemplateGroup? get mainGroup {
    for (final group in kTemplateGroups) {
      if (group.id == groupIds.firstOrNull) return group;
    }
    return null;
  }

  const ComplaintTemplate({
    required this.id,
    required this.title,
    required this.shortTitle,
    String? label,
    required this.category,
    this.groupIds = const [],
    required this.defaultPortals,
    required this.besiktasContentType,
    required this.requiresPlate,
    required this.keywords,
    required this.bodyTemplate,
    this.portalBodyTemplates = const {},
    this.subOptions = const [],
    this.elsewhere = const {},
    this.authorityNote = '',
    required this.optionalPromptHint,
  }) : label = label ?? shortTitle;

  String templateForPortal(String? portalId) {
    if (portalId != null) {
      final override = portalBodyTemplates[portalId];
      if (override != null && override.trim().isNotEmpty) {
        return override;
      }
    }
    return bodyTemplate;
  }

  bool get supports112 =>
      defaultPortals.contains('ihbar_112') ||
      portalBodyTemplates.containsKey('ihbar_112');

  String get municipalContentType => besiktasContentType;

  bool get targetsMunicipalityByDefault =>
      defaultPortals.any((id) => id != 'ihbar_112');

  bool get prefersMetropolitan => defaultPortals.contains(kMetropolitanPortal);

  /// See [TemplateSubOption.isDistrictMatter].
  bool isDistrictMatter(String subOptionId) =>
      resolveSubOption(subOptionId)?.isDistrictMatter ?? false;

  bool get isParkingTemplate => groupIds.contains('hatali_park');

  TemplateSubOption? resolveSubOption(String selectedId) {
    if (subOptions.isEmpty) return null;
    if (selectedId.trim().isNotEmpty) {
      for (final opt in subOptions) {
        if (opt.id == selectedId) return opt;
      }
    }
    return subOptions.first;
  }

  factory ComplaintTemplate.fromJson(Map<String, dynamic> json) {
    final rawPortalBodies =
        json['portalBodyTemplates'] as Map<String, dynamic>? ?? const {};
    final portalBodies = rawPortalBodies.map(
      (k, v) => MapEntry(k, v.toString()),
    );
    final rawSubOpts = json['subOptions'] as List<dynamic>? ?? const [];

    return ComplaintTemplate(
      id: json['id'] as String,
      title: json['title'] as String,
      shortTitle: (json['shortTitle'] ?? json['title']) as String,
      label: json['label'] as String?,
      category: json['category'] as String,
      groupIds: List<String>.from((json['groupIds'] ?? const []) as List),
      defaultPortals: List<String>.from(json['defaultPortals'] as List),
      besiktasContentType: (json['besiktasContentType'] ?? 'ŞİKAYET') as String,
      requiresPlate: (json['requiresPlate'] ?? false) as bool,
      keywords: List<String>.from(json['keywords'] as List),
      bodyTemplate: json['bodyTemplate'] as String,
      portalBodyTemplates: portalBodies,
      subOptions: rawSubOpts
          .map((e) => TemplateSubOption.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      elsewhere: Map<String, String>.from(
        (json['elsewhere'] ?? const <String, String>{}) as Map,
      ),
      authorityNote: (json['authorityNote'] ?? '') as String,
      optionalPromptHint: (json['optionalPromptHint'] ?? '') as String,
    );
  }
}

class TemplateMatch {
  final ComplaintTemplate template;
  final double score;
  final List<String> matchedKeywords;

  const TemplateMatch({
    required this.template,
    required this.score,
    required this.matchedKeywords,
  });
}
