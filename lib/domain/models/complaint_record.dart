enum ComplaintStatus { draft, submitted, resolved }

/// Represents a single portal submission linked to a parent Incident (`ComplaintRecord`).
class PortalSubmission {
  final String portalId;
  final String trackingNumber;
  final ComplaintStatus status;
  final DateTime submittedAt;

  /// Exact portal-specific text submitted to this institution (e.g., concise
  /// 112 dispatch text vs. full municipal legal petition).
  final String submittedDescription;

  const PortalSubmission({
    required this.portalId,
    this.trackingNumber = '',
    this.status = ComplaintStatus.submitted,
    required this.submittedAt,
    this.submittedDescription = '',
  });

  PortalSubmission copyWith({
    String? trackingNumber,
    ComplaintStatus? status,
    String? submittedDescription,
  }) {
    return PortalSubmission(
      portalId: portalId,
      trackingNumber: trackingNumber ?? this.trackingNumber,
      status: status ?? this.status,
      submittedAt: submittedAt,
      submittedDescription: submittedDescription ?? this.submittedDescription,
    );
  }

  Map<String, dynamic> toJson() => {
        'portalId': portalId,
        'trackingNumber': trackingNumber,
        'status': status.name,
        'submittedAt': submittedAt.toIso8601String(),
        if (submittedDescription.isNotEmpty)
          'submittedDescription': submittedDescription,
      };

  factory PortalSubmission.fromJson(Map<String, dynamic> json) {
    final statusStr = (json['status'] ?? 'submitted') as String;
    final parsedStatus = ComplaintStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => ComplaintStatus.submitted,
    );
    return PortalSubmission(
      portalId: json['portalId'] as String,
      trackingNumber: (json['trackingNumber'] ?? '') as String,
      status: parsedStatus,
      submittedAt: DateTime.parse(json['submittedAt'] as String),
      submittedDescription: (json['submittedDescription'] ?? '') as String,
    );
  }
}

/// Represents a real-world pedestrian Incident (Olay) that can have 1..N linked
/// portal submissions (e.g., 112 İhbar Web + Beşiktaş Belediyesi under one incident).
class ComplaintRecord {
  final String id;
  final DateTime createdAt;
  final DateTime observedAt;
  final String templateId;
  final String templateTitle;
  final String category;
  final double? latitude;
  final double? longitude;
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String extraAddress;
  final List<String> plates;
  final String description;
  final List<String> photoPaths;
  final List<String> referencedRecordIds;
  final List<PortalSubmission> submissions;

  ComplaintRecord({
    required this.id,
    required this.createdAt,
    DateTime? observedAt,
    String? portalId,
    String trackingNumber = '',
    ComplaintStatus status = ComplaintStatus.submitted,
    List<PortalSubmission>? submissions,
    required this.templateId,
    required this.templateTitle,
    required this.category,
    this.latitude,
    this.longitude,
    this.city = 'İSTANBUL',
    this.district = 'BEŞİKTAŞ',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.extraAddress = '',
    this.plates = const [],
    required this.description,
    this.photoPaths = const [],
    this.referencedRecordIds = const [],
  })  : observedAt = observedAt ?? createdAt,
        submissions = submissions ??
            (portalId != null
                ? [
                    PortalSubmission(
                      portalId: portalId,
                      trackingNumber: trackingNumber,
                      status: status,
                      submittedAt: createdAt,
                    ),
                  ]
                : const []);

  String get portalId =>
      submissions.isNotEmpty ? submissions.first.portalId : 'besiktas_bel';

  String get trackingNumber =>
      submissions.isNotEmpty ? submissions.first.trackingNumber : '';

  ComplaintStatus get status {
    if (submissions.isEmpty) return ComplaintStatus.draft;
    if (submissions.every((s) => s.status == ComplaintStatus.resolved)) {
      return ComplaintStatus.resolved;
    }
    if (submissions.any((s) => s.status == ComplaintStatus.submitted)) {
      return ComplaintStatus.submitted;
    }
    return ComplaintStatus.draft;
  }

  bool get isActiveForCitation =>
      submissions.any((s) => s.status == ComplaintStatus.submitted);

  PortalSubmission? submissionFor(String portalId) {
    for (final s in submissions) {
      if (s.portalId == portalId) return s;
    }
    return null;
  }

  String get formattedDate {
    final d = createdAt.day.toString().padLeft(2, '0');
    final m = createdAt.month.toString().padLeft(2, '0');
    final y = createdAt.year.toString();
    return '$d.$m.$y';
  }

  String get shortLocation {
    final parts = [neighborhood, street]
        .where((p) => p.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return '$district / $city';
    return parts.join(', ');
  }

  ComplaintRecord upsertSubmission(PortalSubmission submission) {
    final next = List<PortalSubmission>.from(submissions);
    final idx = next.indexWhere((s) => s.portalId == submission.portalId);
    if (idx >= 0) {
      next[idx] = submission;
    } else {
      next.add(submission);
    }
    return copyWith(submissions: next);
  }

  ComplaintRecord copyWith({
    String? trackingNumber,
    ComplaintStatus? status,
    String? description,
    List<String>? photoPaths,
    List<PortalSubmission>? submissions,
  }) {
    List<PortalSubmission> resolvedSubs = submissions ?? this.submissions;
    if (submissions == null && (trackingNumber != null || status != null)) {
      if (resolvedSubs.isNotEmpty) {
        resolvedSubs = [
          resolvedSubs.first.copyWith(
            trackingNumber: trackingNumber,
            status: status,
          ),
          ...resolvedSubs.skip(1),
        ];
      }
    }

    return ComplaintRecord(
      id: id,
      createdAt: createdAt,
      observedAt: observedAt,
      submissions: resolvedSubs,
      templateId: templateId,
      templateTitle: templateTitle,
      category: category,
      latitude: latitude,
      longitude: longitude,
      city: city,
      district: district,
      neighborhood: neighborhood,
      street: street,
      doorNo: doorNo,
      extraAddress: extraAddress,
      plates: plates,
      description: description ?? this.description,
      photoPaths: photoPaths ?? this.photoPaths,
      referencedRecordIds: referencedRecordIds,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'observedAt': observedAt.toIso8601String(),
        'templateId': templateId,
        'templateTitle': templateTitle,
        'category': category,
        'latitude': latitude,
        'longitude': longitude,
        'city': city,
        'district': district,
        'neighborhood': neighborhood,
        'street': street,
        'doorNo': doorNo,
        'extraAddress': extraAddress,
        'plates': plates,
        'description': description,
        'photoPaths': photoPaths,
        'referencedRecordIds': referencedRecordIds,
        'submissions': submissions.map((s) => s.toJson()).toList(),
      };

  factory ComplaintRecord.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.parse(json['createdAt'] as String);
    final observedAt = json['observedAt'] != null
        ? DateTime.parse(json['observedAt'] as String)
        : createdAt;

    List<PortalSubmission> parsedSubmissions;
    if (json['submissions'] is List) {
      parsedSubmissions = (json['submissions'] as List<dynamic>)
          .map((e) => PortalSubmission.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      // Backwards-compatible migration from legacy flat v1 record
      final statusStr = (json['status'] ?? 'submitted') as String;
      final parsedStatus = ComplaintStatus.values.firstWhere(
        (s) => s.name == statusStr,
        orElse: () => ComplaintStatus.submitted,
      );
      parsedSubmissions = [
        PortalSubmission(
          portalId: (json['portalId'] ?? 'besiktas_bel') as String,
          trackingNumber: (json['trackingNumber'] ?? '') as String,
          status: parsedStatus,
          submittedAt: createdAt,
        ),
      ];
    }

    return ComplaintRecord(
      id: json['id'] as String,
      createdAt: createdAt,
      observedAt: observedAt,
      submissions: parsedSubmissions,
      templateId: json['templateId'] as String,
      templateTitle: (json['templateTitle'] ?? json['templateId']) as String,
      category: (json['category'] ?? 'yaya_guvenligi') as String,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      city: (json['city'] ?? 'İSTANBUL') as String,
      district: (json['district'] ?? 'BEŞİKTAŞ') as String,
      neighborhood: (json['neighborhood'] ?? '') as String,
      street: (json['street'] ?? '') as String,
      doorNo: (json['doorNo'] ?? '') as String,
      extraAddress: (json['extraAddress'] ?? '') as String,
      plates: List<String>.from((json['plates'] ?? const []) as List),
      description: (json['description'] ?? '') as String,
      photoPaths: List<String>.from((json['photoPaths'] ?? const []) as List),
      referencedRecordIds:
          List<String>.from((json['referencedRecordIds'] ?? const []) as List),
    );
  }
}
