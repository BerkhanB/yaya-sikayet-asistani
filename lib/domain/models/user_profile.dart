import '../../core/validators/turkish_validators.dart';

class UserProfile {
  final String firstName;
  final String lastName;
  final String identityNumber;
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
  final bool shareFullAddressWith112;

  const UserProfile({
    this.firstName = '',
    this.lastName = '',
    this.identityNumber = '',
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
    this.shareFullAddressWith112 = false,
  });

  String get fullName => '$firstName $lastName'.trim();

  String? get normalizedPhone =>
      TurkishValidators.normalizeTurkishPhone(phoneNumber);

  bool get hasValidTc => TurkishValidators.isValidTcKimlik(identityNumber);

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
      normalizedPhone != null;

  UserProfile copyWith({
    String? firstName,
    String? lastName,
    String? identityNumber,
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
    bool? shareFullAddressWith112,
  }) {
    return UserProfile(
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      identityNumber: identityNumber ?? this.identityNumber,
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
      shareFullAddressWith112:
          shareFullAddressWith112 ?? this.shareFullAddressWith112,
    );
  }

  Map<String, dynamic> toJson() => {
        'firstName': firstName,
        'lastName': lastName,
        'identityNumber': identityNumber,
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
        'shareFullAddressWith112': shareFullAddressWith112,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        firstName: (json['firstName'] ?? '') as String,
        lastName: (json['lastName'] ?? '') as String,
        identityNumber: (json['identityNumber'] ?? '') as String,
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
        shareFullAddressWith112:
            (json['shareFullAddressWith112'] ?? false) as bool,
      );
}
