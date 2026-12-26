import '../../core/validators/turkish_validators.dart';

enum LocationSource { exif, gps, manual }

/// Links a detected or manually entered license plate to its source photo and
/// explicit user verification status. Unverified OCR plates NEVER enter the
/// official complaint description until confirmed by the user.
class PlateCandidate {
  final String plate;
  final String? sourcePhotoPath;
  final bool isVerified;

  const PlateCandidate({
    required this.plate,
    this.sourcePhotoPath,
    this.isVerified = false,
  });

  String get canonical => TurkishValidators.canonicalPlate(plate);

  PlateCandidate copyWith({
    String? plate,
    String? sourcePhotoPath,
    bool? isVerified,
  }) {
    return PlateCandidate(
      plate: plate ?? this.plate,
      sourcePhotoPath: sourcePhotoPath ?? this.sourcePhotoPath,
      isVerified: isVerified ?? this.isVerified,
    );
  }

  Map<String, dynamic> toJson() => {
        'plate': plate,
        'sourcePhotoPath': sourcePhotoPath,
        'isVerified': isVerified,
      };

  factory PlateCandidate.fromJson(Map<String, dynamic> json) => PlateCandidate(
        plate: (json['plate'] ?? '') as String,
        sourcePhotoPath: json['sourcePhotoPath'] as String?,
        isVerified: (json['isVerified'] ?? false) as bool,
      );
}

class ComplaintDraft {
  final String templateId;
  final String selectedSubOptionId;
  final List<String> selectedPortals;
  final List<String> photoPaths;
  final double? latitude;
  final double? longitude;
  final bool includeCoordinatesInText;
  final LocationSource locationSource;
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String extraAddress;
  final List<PlateCandidate> plateCandidates;
  final String vehicleDescription;
  final String userNote;
  final List<String> referencedRecordIds;
  final String renderedDescription;
  final Map<String, String> portalDescriptions;
  final DateTime observedAt;

  ComplaintDraft({
    required this.templateId,
    this.selectedSubOptionId = '',
    this.selectedPortals = const ['besiktas_bel'],
    this.photoPaths = const [],
    this.latitude,
    this.longitude,
    this.includeCoordinatesInText = true,
    this.locationSource = LocationSource.manual,
    this.city = 'İSTANBUL',
    this.district = 'BEŞİKTAŞ',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.extraAddress = '',
    List<PlateCandidate>? plateCandidates,
    List<String> detectedPlates = const [],
    this.vehicleDescription = '',
    this.userNote = '',
    this.referencedRecordIds = const [],
    this.renderedDescription = '',
    this.portalDescriptions = const {},
    DateTime? observedAt,
  })  : plateCandidates = plateCandidates ??
            detectedPlates
                .map((p) => PlateCandidate(plate: p, isVerified: true))
                .toList(growable: false),
        observedAt = observedAt ?? DateTime.now();

  /// Returns portal-specific rendered text when available (e.g., short 112 dispatch),
  /// falling back cleanly to the primary [renderedDescription].
  String descriptionForPortal(String portalId) {
    final override = portalDescriptions[portalId]?.trim();
    if (override != null && override.isNotEmpty) {
      return override;
    }
    return renderedDescription;
  }

  /// Only user-confirmed plates enter the official complaint text & submission.
  List<String> get detectedPlates => plateCandidates
      .where((c) => c.isVerified)
      .map((c) => c.plate)
      .toList(growable: false);

  List<PlateCandidate> get unverifiedPlates =>
      plateCandidates.where((c) => !c.isVerified).toList(growable: false);

  /// Removes a photo and automatically cleans up any plate candidates sourced from it.
  ComplaintDraft removePhotoPath(String path) {
    final nextPhotos = photoPaths.where((p) => p != path).toList();
    final nextPlates =
        plateCandidates.where((c) => c.sourcePhotoPath != path).toList();
    return copyWith(photoPaths: nextPhotos, plateCandidates: nextPlates);
  }

  /// Adds OCR candidates as unverified (awaiting user tap to confirm).
  ComplaintDraft addDetectedPlatesFromPhoto(
    List<String> plates,
    String sourcePhotoPath,
  ) {
    final existing = plateCandidates.map((c) => c.canonical).toSet();
    final next = List<PlateCandidate>.from(plateCandidates);
    for (final p in plates) {
      final cand = PlateCandidate(
        plate: p,
        sourcePhotoPath: sourcePhotoPath,
        isVerified: false,
      );
      if (existing.add(cand.canonical)) {
        next.add(cand);
      }
    }
    return copyWith(plateCandidates: next);
  }

  ComplaintDraft verifyPlate(String canonicalPlate) {
    final next = plateCandidates
        .map(
          (c) => c.canonical == canonicalPlate
              ? c.copyWith(isVerified: true)
              : c,
        )
        .toList();
    return copyWith(plateCandidates: next);
  }

  ComplaintDraft removePlate(String canonicalPlate) {
    final next = plateCandidates
        .where((c) => c.canonical != canonicalPlate)
        .toList();
    return copyWith(plateCandidates: next);
  }

  ComplaintDraft addManualVerifiedPlate(String formattedPlate) {
    final cand = PlateCandidate(plate: formattedPlate, isVerified: true);
    final existing = plateCandidates.map((c) => c.canonical).toSet();
    if (!existing.add(cand.canonical)) {
      return verifyPlate(cand.canonical);
    }
    return copyWith(plateCandidates: [...plateCandidates, cand]);
  }

  ComplaintDraft copyWith({
    String? templateId,
    String? selectedSubOptionId,
    List<String>? selectedPortals,
    List<String>? photoPaths,
    double? latitude,
    double? longitude,
    bool clearCoordinates = false,
    bool? includeCoordinatesInText,
    LocationSource? locationSource,
    String? city,
    String? district,
    String? neighborhood,
    String? street,
    String? doorNo,
    String? extraAddress,
    List<PlateCandidate>? plateCandidates,
    List<String>? detectedPlates,
    String? vehicleDescription,
    String? userNote,
    List<String>? referencedRecordIds,
    String? renderedDescription,
    Map<String, String>? portalDescriptions,
    DateTime? observedAt,
  }) {
    final resolvedCandidates = plateCandidates ??
        (detectedPlates != null
            ? detectedPlates
                .map((p) => PlateCandidate(plate: p, isVerified: true))
                .toList(growable: false)
            : this.plateCandidates);

    return ComplaintDraft(
      templateId: templateId ?? this.templateId,
      selectedSubOptionId: selectedSubOptionId ?? this.selectedSubOptionId,
      selectedPortals: selectedPortals ?? this.selectedPortals,
      photoPaths: photoPaths ?? this.photoPaths,
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      includeCoordinatesInText:
          includeCoordinatesInText ?? this.includeCoordinatesInText,
      locationSource: locationSource ?? this.locationSource,
      city: city ?? this.city,
      district: district ?? this.district,
      neighborhood: neighborhood ?? this.neighborhood,
      street: street ?? this.street,
      doorNo: doorNo ?? this.doorNo,
      extraAddress: extraAddress ?? this.extraAddress,
      plateCandidates: resolvedCandidates,
      vehicleDescription: vehicleDescription ?? this.vehicleDescription,
      userNote: userNote ?? this.userNote,
      referencedRecordIds: referencedRecordIds ?? this.referencedRecordIds,
      renderedDescription: renderedDescription ?? this.renderedDescription,
      portalDescriptions: portalDescriptions ?? this.portalDescriptions,
      observedAt: observedAt ?? this.observedAt,
    );
  }

  /// Returns true when the user has entered non-default work worth protecting.
  bool hasMeaningfulWork({
    String defaultNeighborhood = '',
    String defaultStreet = '',
  }) {
    return photoPaths.isNotEmpty ||
        plateCandidates.isNotEmpty ||
        vehicleDescription.trim().isNotEmpty ||
        userNote.trim().isNotEmpty ||
        doorNo.trim().isNotEmpty ||
        extraAddress.trim().isNotEmpty ||
        referencedRecordIds.isNotEmpty ||
        (street.trim().isNotEmpty && street.trim() != defaultStreet.trim()) ||
        (neighborhood.trim().isNotEmpty &&
            neighborhood.trim() != defaultNeighborhood.trim());
  }

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'selectedSubOptionId': selectedSubOptionId,
        'selectedPortals': selectedPortals,
        'photoPaths': photoPaths,
        'latitude': latitude,
        'longitude': longitude,
        'includeCoordinatesInText': includeCoordinatesInText,
        'locationSource': locationSource.name,
        'city': city,
        'district': district,
        'neighborhood': neighborhood,
        'street': street,
        'doorNo': doorNo,
        'extraAddress': extraAddress,
        'plateCandidates': plateCandidates.map((c) => c.toJson()).toList(),
        'vehicleDescription': vehicleDescription,
        'userNote': userNote,
        'referencedRecordIds': referencedRecordIds,
        'renderedDescription': renderedDescription,
        'portalDescriptions': portalDescriptions,
        'observedAt': observedAt.toIso8601String(),
      };

  factory ComplaintDraft.fromJson(Map<String, dynamic> json) {
    final locStr = (json['locationSource'] ?? 'manual') as String;
    final locSource = LocationSource.values.firstWhere(
      (e) => e.name == locStr,
      orElse: () => LocationSource.manual,
    );
    final rawPortalDescs =
        json['portalDescriptions'] as Map<String, dynamic>? ?? const {};
    return ComplaintDraft(
      templateId: (json['templateId'] ?? 'sidewalk_parking_vehicle') as String,
      selectedSubOptionId: (json['selectedSubOptionId'] ?? '') as String,
      selectedPortals: List<String>.from(
        (json['selectedPortals'] ?? const ['besiktas_bel']) as List,
      ),
      photoPaths: List<String>.from((json['photoPaths'] ?? const []) as List),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      includeCoordinatesInText:
          (json['includeCoordinatesInText'] ?? true) as bool,
      locationSource: locSource,
      city: (json['city'] ?? 'İSTANBUL') as String,
      district: (json['district'] ?? 'BEŞİKTAŞ') as String,
      neighborhood: (json['neighborhood'] ?? '') as String,
      street: (json['street'] ?? '') as String,
      doorNo: (json['doorNo'] ?? '') as String,
      extraAddress: (json['extraAddress'] ?? '') as String,
      plateCandidates: (json['plateCandidates'] as List<dynamic>? ?? const [])
          .map((e) => PlateCandidate.fromJson(e as Map<String, dynamic>))
          .toList(),
      vehicleDescription: (json['vehicleDescription'] ?? '') as String,
      userNote: (json['userNote'] ?? '') as String,
      referencedRecordIds:
          List<String>.from((json['referencedRecordIds'] ?? const []) as List),
      renderedDescription: (json['renderedDescription'] ?? '') as String,
      portalDescriptions:
          rawPortalDescs.map((k, v) => MapEntry(k, v.toString())),
      observedAt: json['observedAt'] != null
          ? DateTime.tryParse(json['observedAt'] as String)
          : null,
    );
  }
}
