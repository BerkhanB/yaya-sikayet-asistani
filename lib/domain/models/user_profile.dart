import '../../core/validators/turkish_validators.dart';
import '../../portals/portal_adapter.dart';
import 'complaint_draft.dart';

class UserProfile {
  final String firstName;
  final String lastName;
  final String identityNumber;
  final String idSerialNumber;
  final bool requireBiometricForSensitive;
  final String birthDay;
  final String birthMonth;
  final String birthYear;
  final String phoneNumber;
  final String email;
  final String defaultCity;
  final String defaultDistrict;
  final String defaultNeighborhood;
  final String defaultStreet;
  final String defaultAddress;
  final bool autoCheckConsents;
  final bool allowExternalGeocoding;

  /// Only counts together with [allowExternalGeocoding].
  final bool usePhoneAddressService;
  final bool shareFullAddressWith112;

  const UserProfile({
    this.firstName = '',
    this.lastName = '',
    this.identityNumber = '',
    this.idSerialNumber = '',
    this.requireBiometricForSensitive = true,
    this.birthDay = '',
    this.birthMonth = '',
    this.birthYear = '',
    this.phoneNumber = '',
    this.email = '',
    this.defaultCity = 'İSTANBUL',
    this.defaultDistrict = 'BEŞİKTAŞ',
    this.defaultNeighborhood = '',
    this.defaultStreet = '',
    this.defaultAddress = '',
    this.autoCheckConsents = true,
    this.allowExternalGeocoding = false,
    this.usePhoneAddressService = true,
    this.shareFullAddressWith112 = false,
  });

  String get fullName => '$firstName $lastName'.trim();

  String? get normalizedPhone =>
      TurkishValidators.normalizeTurkishPhone(phoneNumber);

  bool get hasValidTc => TurkishValidators.isValidTcKimlik(identityNumber);

  bool get hasValidIdSerial =>
      TurkishValidators.isValidTurkishIdSerial(idSerialNumber);

  bool get hasValidEmail => TurkishValidators.isValidEmail(email);

  bool get isReadyForBesiktas =>
      hasValidTc &&
      fullName.isNotEmpty &&
      normalizedPhone != null &&
      birthDay.isNotEmpty &&
      birthMonth.isNotEmpty &&
      birthYear.isNotEmpty;

  bool get isReadyFor112 =>
      hasValidTc &&
      firstName.trim().isNotEmpty &&
      lastName.trim().isNotEmpty &&
      normalizedPhone != null &&
      hasValidEmail;

  /// Returns user-facing Turkish labels for mandatory profile/draft fields
  /// missing before launching [portals].
  List<String> missingFieldsFor({
    required List<PortalAdapter> portals,
    required ComplaintDraft draft,
    required bool isWeb,
  }) {
    final missing = <String>[];
    void addUnique(String label) {
      if (!missing.contains(label)) missing.add(label);
    }

    final needsNeighborhood = portals.any(
      (p) => p.fillCapability == PortalFillCapability.webViewAutofill,
    );
    if (needsNeighborhood && draft.neighborhood.trim().isEmpty) {
      addUnique('Olay Mahallesi');
    }
    if (isWeb) return missing;

    for (final p in portals) {
      if (p.fillCapability != PortalFillCapability.webViewAutofill) continue;
      if (p.id == 'ihbar_112') {
        if (!hasValidTc) addUnique('Geçerli T.C. Kimlik No (112)');
        if (firstName.trim().isEmpty) addUnique('Ad (112)');
        if (lastName.trim().isEmpty) addUnique('Soyad (112)');
        if (normalizedPhone == null) addUnique('Cep Telefonu (112)');
        if (!hasValidEmail) addUnique('Geçerli E-Posta (112)');
      } else {
        if (!hasValidTc) addUnique('Geçerli T.C. Kimlik No (${p.shortName})');
        if (fullName.isEmpty) addUnique('Ad Soyad (${p.shortName})');
        if (normalizedPhone == null) addUnique('Cep Telefonu (${p.shortName})');
        if (birthDay.isEmpty || birthMonth.isEmpty || birthYear.isEmpty) {
          addUnique('Doğum Tarihi (${p.shortName})');
        }
      }
    }
    return missing;
  }

  UserProfile copyWith({
    String? firstName,
    String? lastName,
    String? identityNumber,
    String? idSerialNumber,
    bool? requireBiometricForSensitive,
    String? birthDay,
    String? birthMonth,
    String? birthYear,
    String? phoneNumber,
    String? email,
    String? defaultCity,
    String? defaultDistrict,
    String? defaultNeighborhood,
    String? defaultStreet,
    String? defaultAddress,
    bool? autoCheckConsents,
    bool? allowExternalGeocoding,
    bool? usePhoneAddressService,
    bool? shareFullAddressWith112,
  }) {
    return UserProfile(
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      identityNumber: identityNumber ?? this.identityNumber,
      idSerialNumber: idSerialNumber ?? this.idSerialNumber,
      requireBiometricForSensitive:
          requireBiometricForSensitive ?? this.requireBiometricForSensitive,
      birthDay: birthDay ?? this.birthDay,
      birthMonth: birthMonth ?? this.birthMonth,
      birthYear: birthYear ?? this.birthYear,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      email: email ?? this.email,
      defaultCity: defaultCity ?? this.defaultCity,
      defaultDistrict: defaultDistrict ?? this.defaultDistrict,
      defaultNeighborhood: defaultNeighborhood ?? this.defaultNeighborhood,
      defaultStreet: defaultStreet ?? this.defaultStreet,
      defaultAddress: defaultAddress ?? this.defaultAddress,
      autoCheckConsents: autoCheckConsents ?? this.autoCheckConsents,
      allowExternalGeocoding:
          allowExternalGeocoding ?? this.allowExternalGeocoding,
      usePhoneAddressService:
          usePhoneAddressService ?? this.usePhoneAddressService,
      shareFullAddressWith112:
          shareFullAddressWith112 ?? this.shareFullAddressWith112,
    );
  }

  Map<String, dynamic> toJson() => {
        'firstName': firstName,
        'lastName': lastName,
        'identityNumber': identityNumber,
        'idSerialNumber': idSerialNumber,
        'requireBiometricForSensitive': requireBiometricForSensitive,
        'birthDay': birthDay,
        'birthMonth': birthMonth,
        'birthYear': birthYear,
        'phoneNumber': phoneNumber,
        'email': email,
        'defaultCity': defaultCity,
        'defaultDistrict': defaultDistrict,
        'defaultNeighborhood': defaultNeighborhood,
        'defaultStreet': defaultStreet,
        'defaultAddress': defaultAddress,
        'autoCheckConsents': autoCheckConsents,
        'allowExternalGeocoding': allowExternalGeocoding,
        'usePhoneAddressService': usePhoneAddressService,
        'shareFullAddressWith112': shareFullAddressWith112,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        firstName: (json['firstName'] ?? '') as String,
        lastName: (json['lastName'] ?? '') as String,
        identityNumber: (json['identityNumber'] ?? '') as String,
        idSerialNumber: (json['idSerialNumber'] ?? '') as String,
        requireBiometricForSensitive:
            (json['requireBiometricForSensitive'] ?? true) as bool,
        birthDay: (json['birthDay'] ?? '') as String,
        birthMonth: (json['birthMonth'] ?? '') as String,
        birthYear: (json['birthYear'] ?? '') as String,
        phoneNumber: (json['phoneNumber'] ?? '') as String,
        email: (json['email'] ?? '') as String,
        defaultCity: (json['defaultCity'] ?? 'İSTANBUL') as String,
        defaultDistrict: (json['defaultDistrict'] ?? 'BEŞİKTAŞ') as String,
        defaultNeighborhood: (json['defaultNeighborhood'] ?? '') as String,
        defaultStreet: (json['defaultStreet'] ?? '') as String,
        defaultAddress: (json['defaultAddress'] ?? '') as String,
        autoCheckConsents: (json['autoCheckConsents'] ?? true) as bool,
        allowExternalGeocoding:
            (json['allowExternalGeocoding'] ?? false) as bool,
        usePhoneAddressService:
            (json['usePhoneAddressService'] ?? true) as bool,
        shareFullAddressWith112:
            (json['shareFullAddressWith112'] ?? false) as bool,
      );
}
