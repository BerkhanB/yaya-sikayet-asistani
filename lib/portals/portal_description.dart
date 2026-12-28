import 'portal_adapter.dart';

/// What the user should know about an institution before choosing it. Derived
/// from the adapter, so a new institution is described without extra work.
extension PortalDescription on PortalAdapter {
  /// Why it is offered for this complaint.
  /// [onMainRoad] is only known for İstanbul.
  String reasonFor({required bool isParking, bool onMainRoad = false}) =>
      switch (role) {
        PortalRole.metropolitanMunicipality when onMainRoad =>
          'Bu yol ana arter, büyükşehir belediyesinin sorumluluğunda.',
        PortalRole.nationalEmergency => isParking
            ? 'Park ihbarlarını 112 işler; belediye ceza kesmez.'
            : 'Acil ve güvenlikle ilgili ihbarlar',
        PortalRole.districtMunicipality => isParking
            ? 'Duba ve zabıta denetimi talepleri; hatalı park cezası kesmez.'
            : 'İlçedeki kaldırım, altyapı ve temizlik talepleri',
        PortalRole.metropolitanMunicipality => isParking
            ? 'Ana yol ve duraklardaki talepler; hatalı park cezası kesmez.'
            : 'Ana yollar, duraklar ve şehir geneli hizmetler',
        PortalRole.nationalPortal => 'Tüm kamu kurumlarına resmi başvuru yolu',
      };

  /// Shown wherever the institution is chosen or its form is open; null when
  /// there is nothing to warn about.
  String? get warning => role == PortalRole.nationalEmergency
      ? 'Acil durumda bu formu kullanmayın, 112\'yi arayın.'
      : null;

  /// How the complaint gets there.
  String submissionMethod({required bool opensAutofill}) {
    if (isWhatsAppChannel) return 'WhatsApp mesajı olarak gönderilir';
    return opensAutofill && supportsAssistedJsFill
        ? 'Form otomatik doldurulur'
        : 'Metni kopyalayıp siteye yapıştırırsınız';
  }

  /// What the user has to sign in or confirm with; null when nothing.
  String? get signIn {
    if (authMode == PortalAuthMode.edevletManual) return 'e-Devlet girişi gerekli';
    final needsSms = authMode == PortalAuthMode.smsManual ||
        const {
          PortalVerificationMode.smsOtp,
          PortalVerificationMode.recaptchaAndSmsOtp,
          PortalVerificationMode.imageCaptchaAndSmsOtp,
        }.contains(verificationMode);
    return needsSms ? 'Telefonunuza gelen SMS kodu gerekli' : null;
  }
}
