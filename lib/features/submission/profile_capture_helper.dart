import 'dart:convert';

import '../../core/validators/turkish_validators.dart';
import '../../domain/models/user_profile.dart';
import '../../portals/portal_adapter.dart';

/// Validated personal profile fields passively captured from an official portal
/// form inside the embedded WebView (opt-in save only, zero backend).
class CapturedProfileFields {
  final String firstName;
  final String lastName;
  final String identityNumber;
  final String idSerialNumber;
  final String phoneNumber;
  final String email;
  final String birthDay;
  final String birthMonth;
  final String birthYear;

  const CapturedProfileFields({
    this.firstName = '',
    this.lastName = '',
    this.identityNumber = '',
    this.idSerialNumber = '',
    this.phoneNumber = '',
    this.email = '',
    this.birthDay = '',
    this.birthMonth = '',
    this.birthYear = '',
  });

  bool get isEmpty =>
      firstName.isEmpty &&
      lastName.isEmpty &&
      identityNumber.isEmpty &&
      idSerialNumber.isEmpty &&
      phoneNumber.isEmpty &&
      email.isEmpty &&
      birthDay.isEmpty &&
      birthMonth.isEmpty &&
      birthYear.isEmpty;

  static String _clean(dynamic raw) => (raw ?? '').toString().trim();

  static ({String day, String month, String year}) _parseBirthDate(
    String rawDate, {
    String rawDay = '',
    String rawMonth = '',
    String rawYear = '',
  }) {
    var d = '';
    var m = '';
    var y = '';

    final trimmed = rawDate.trim();
    if (trimmed.isNotEmpty) {
      final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(trimmed);
      final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$')
          .firstMatch(trimmed);
      if (iso != null) {
        y = iso.group(1)!;
        m = iso.group(2)!;
        d = iso.group(3)!;
      } else if (dmy != null) {
        d = dmy.group(1)!;
        m = dmy.group(2)!;
        y = dmy.group(3)!;
      }
    }

    if (d.isEmpty) d = rawDay.trim();
    if (m.isEmpty) m = rawMonth.trim();
    if (y.isEmpty) y = rawYear.trim();

    final dayNum = int.tryParse(d);
    final outDay =
        (dayNum != null && dayNum >= 1 && dayNum <= 31) ? dayNum.toString() : '';

    var outMonth = '';
    final monthNum = int.tryParse(m);
    if (monthNum != null && monthNum >= 1 && monthNum <= 12) {
      outMonth = TurkishValidators.turkishMonths[monthNum - 1];
    } else if (m.isNotEmpty) {
      final folded = TurkishValidators.foldToAsciiUpper(m);
      for (final tm in TurkishValidators.turkishMonths) {
        if (TurkishValidators.foldToAsciiUpper(tm) == folded) {
          outMonth = tm;
          break;
        }
      }
    }

    final yearNum = int.tryParse(y);
    final outYear = (yearNum != null && yearNum >= 1920 && yearNum <= 2020)
        ? yearNum.toString()
        : '';

    if (trimmed.isNotEmpty &&
        (outDay.isEmpty || outMonth.isEmpty || outYear.isEmpty)) {
      return (day: '', month: '', year: '');
    }

    return (day: outDay, month: outMonth, year: outYear);
  }

  /// Builds a validated [CapturedProfileFields] from raw JS key-value pairs.
  /// Invalid TC numbers, phone numbers, emails, or out-of-range dates are discarded.
  factory CapturedProfileFields.fromRawMap(Map<String, dynamic> map) {
    var first = _clean(map['firstName']);
    var last = _clean(map['lastName']);
    final full = _clean(map['fullName']);
    if (first.isEmpty && last.isEmpty && full.isNotEmpty) {
      final parts = full.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) {
        last = parts.last;
        first = parts.sublist(0, parts.length - 1).join(' ');
      }
    }

    final rawTc = _clean(map['identityNumber'] ?? map['tc']);
    final validTc = TurkishValidators.isValidTcKimlik(rawTc) ? rawTc : '';

    final rawSerial = _clean(map['idSerialNumber'] ?? map['idSerial']);
    final validSerial = TurkishValidators.isValidTurkishIdSerial(rawSerial)
        ? TurkishValidators.normalizeTurkishIdSerial(rawSerial)
        : '';

    final rawPhone = _clean(map['phoneNumber'] ?? map['phone']);
    final validPhone = TurkishValidators.normalizeTurkishPhone(rawPhone) ?? '';

    final rawEmail = _clean(map['email']);
    final validEmail = TurkishValidators.isValidEmail(rawEmail) ? rawEmail : '';

    final birth = _parseBirthDate(
      _clean(map['birthDateIso'] ?? map['birthDate']),
      rawDay: _clean(map['birthDay']),
      rawMonth: _clean(map['birthMonth']),
      rawYear: _clean(map['birthYear']),
    );

    return CapturedProfileFields(
      firstName: first,
      lastName: last,
      identityNumber: validTc,
      idSerialNumber: validSerial,
      phoneNumber: validPhone,
      email: validEmail,
      birthDay: birth.day,
      birthMonth: birth.month,
      birthYear: birth.year,
    );
  }

  /// Merges newer non-empty valid values from [other] over this instance.
  CapturedProfileFields merge(CapturedProfileFields other) {
    return CapturedProfileFields(
      firstName: other.firstName.isNotEmpty ? other.firstName : firstName,
      lastName: other.lastName.isNotEmpty ? other.lastName : lastName,
      identityNumber: other.identityNumber.isNotEmpty
          ? other.identityNumber
          : identityNumber,
      idSerialNumber: other.idSerialNumber.isNotEmpty
          ? other.idSerialNumber
          : idSerialNumber,
      phoneNumber: other.phoneNumber.isNotEmpty ? other.phoneNumber : phoneNumber,
      email: other.email.isNotEmpty ? other.email : email,
      birthDay: other.birthDay.isNotEmpty ? other.birthDay : birthDay,
      birthMonth: other.birthMonth.isNotEmpty ? other.birthMonth : birthMonth,
      birthYear: other.birthYear.isNotEmpty ? other.birthYear : birthYear,
    );
  }

  /// Returns only valid captured fields that are currently missing/invalid in [profile].
  CapturedProfileFields diffMissingFrom(UserProfile profile) {
    final needBirth = profile.birthDay.trim().isEmpty ||
        profile.birthMonth.trim().isEmpty ||
        profile.birthYear.trim().isEmpty;
    return CapturedProfileFields(
      firstName: profile.firstName.trim().isEmpty ? firstName : '',
      lastName: profile.lastName.trim().isEmpty ? lastName : '',
      identityNumber: !profile.hasValidTc ? identityNumber : '',
      idSerialNumber: !profile.hasValidIdSerial ? idSerialNumber : '',
      phoneNumber: profile.normalizedPhone == null ? phoneNumber : '',
      email: !profile.hasValidEmail ? email : '',
      birthDay: needBirth && profile.birthDay.trim().isEmpty ? birthDay : '',
      birthMonth:
          needBirth && profile.birthMonth.trim().isEmpty ? birthMonth : '',
      birthYear: needBirth && profile.birthYear.trim().isEmpty ? birthYear : '',
    );
  }

  UserProfile applyTo(UserProfile profile) {
    return profile.copyWith(
      firstName:
          profile.firstName.trim().isEmpty && firstName.isNotEmpty
              ? firstName
              : null,
      lastName:
          profile.lastName.trim().isEmpty && lastName.isNotEmpty
              ? lastName
              : null,
      identityNumber: !profile.hasValidTc && identityNumber.isNotEmpty
          ? identityNumber
          : null,
      idSerialNumber: !profile.hasValidIdSerial && idSerialNumber.isNotEmpty
          ? idSerialNumber
          : null,
      phoneNumber: profile.normalizedPhone == null && phoneNumber.isNotEmpty
          ? phoneNumber
          : null,
      email: !profile.hasValidEmail && email.isNotEmpty ? email : null,
      birthDay:
          profile.birthDay.trim().isEmpty && birthDay.isNotEmpty
              ? birthDay
              : null,
      birthMonth:
          profile.birthMonth.trim().isEmpty && birthMonth.isNotEmpty
              ? birthMonth
              : null,
      birthYear:
          profile.birthYear.trim().isEmpty && birthYear.isNotEmpty
              ? birthYear
              : null,
    );
  }

  static String _maskTc(String tc) {
    if (tc.length != 11) return tc;
    return '${tc.substring(0, 3)}******${tc.substring(9)}';
  }

  /// Masks a 9-character Turkish ID card serial number (`A12****67`).
  static String maskIdSerial(String serial) {
    final norm = TurkishValidators.normalizeTurkishIdSerial(serial);
    if (norm.length != 9) return serial;
    return '${norm.substring(0, 3)}****${norm.substring(7)}';
  }

  List<String> summaryLines() {
    final lines = <String>[];
    if (identityNumber.isNotEmpty) {
      lines.add('• T.C. Kimlik No: ${_maskTc(identityNumber)}');
    }
    if (idSerialNumber.isNotEmpty) {
      lines.add(
        '• Kimlik Seri No (şifreli + biyometrik korumalı): ${maskIdSerial(idSerialNumber)}',
      );
    }
    if (firstName.isNotEmpty) lines.add('• Ad: $firstName');
    if (lastName.isNotEmpty) lines.add('• Soyad: $lastName');
    if (phoneNumber.isNotEmpty) lines.add('• Telefon: $phoneNumber');
    if (email.isNotEmpty) lines.add('• E-Posta: $email');
    if (birthDay.isNotEmpty || birthMonth.isNotEmpty || birthYear.isNotEmpty) {
      final parts = [birthDay, birthMonth, birthYear]
          .where((p) => p.isNotEmpty)
          .join(' ');
      lines.add('• Doğum Tarihi: $parts');
    }
    return lines;
  }
}

/// Generates an atomic origin-guarded passive listener script that reads user-entered
/// profile fields on official direct portals (NEVER on `turkiye.gov.tr` or auth origins,
/// and NEVER touching password, OTP, or CAPTCHA inputs). The ID serial is read only from
/// CİMER's own field. The privacy policy describes this; keep both in step.
class ProfileCaptureHelper {
  static String buildPassiveCaptureScript(PortalAdapter portal) {
    final allowedHostsJson = jsonEncode(
      portal.allowedHostnames.map((h) => h.toLowerCase()).toList(),
    );
    return '''
(function () {
  "use strict";
  try {
    const __allowedHosts = $allowedHostsJson;
    const __proto = String((window.location && window.location.protocol) || '').toLowerCase();
    const __host = String((window.location && window.location.hostname) || '').toLowerCase();
    if (__proto !== 'https:' || !__allowedHosts.includes(__host) || __host.includes('turkiye.gov.tr') || window.top !== window || !window.__sikayetBridge) {
      return;
    }

    function norm(s) {
      return String(s || '')
        .replace(/[ıİ]/g, 'I')
        .replace(/[şŞ]/g, 'S')
        .replace(/[ğĞ]/g, 'G')
        .replace(/[üÜ]/g, 'U')
        .replace(/[öÖ]/g, 'O')
        .replace(/[çÇ]/g, 'C')
        .normalize('NFD')
        .replace(/[\\u0300-\\u036f]/g, '')
        .toUpperCase()
        .replace(/\\s+/g, ' ')
        .trim();
    }

    function isBlocked(el) {
      const t = String(el.type || '').toLowerCase();
      if (t === 'password' || t === 'hidden' || t === 'checkbox' || t === 'radio' || t === 'file' || t === 'submit' || t === 'button') {
        return true;
      }
      const name = String(el.name || '');
      if (name === 'Vatandas.SeriSiraNo') return false;
      const sig = norm(name + ' ' + (el.id || '') + ' ' + (el.placeholder || ''));
      return /(SIFRE|PAROLA|PASS|SERI|SIRA|OTP|KOD|CAPTCHA|GUVENLIK|DOGRULAMA|ONAY|TOKEN)/.test(sig);
    }

    function readFields() {
      const out = {};
      const nodes = Array.from(document.querySelectorAll('input, select'));
      for (const el of nodes) {
        if (isBlocked(el)) continue;
        let val = String(el.value || '').trim();
        if (el.tagName === 'SELECT' && el.selectedIndex >= 0) {
          const opt = el.options[el.selectedIndex];
          const optText = opt ? String(opt.text || '').trim() : '';
          if (optText && !/SEC|SEÇ/i.test(optText)) {
            if (/^\\d+\$/.test(val)) {
              // Prefer text for month names when value is numeric or placeholder
              val = val;
            }
          }
        }
        if (!val) continue;
        const sig = norm((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '') + ' ' + (el.getAttribute && el.getAttribute('ng-model') || ''));
        if (!out.idSerialNumber && String(el.name || '') === 'Vatandas.SeriSiraNo') {
          out.idSerialNumber = val;
        } else if (!out.identityNumber && /(TCKIMLIK|TCKN|TC_NO|KIMLIKNO|TC KIMLIK)/.test(sig)) {
          out.identityNumber = val;
        } else if (!out.birthDateIso && el.type === 'date' && /(DOGUM|BIRTH)/.test(sig)) {
          out.birthDateIso = val;
        } else if (!out.birthDateIso && /(DOGUM.?TARIH|BIRTH.?DATE)/.test(sig)) {
          out.birthDateIso = val;
        } else if (!out.birthDay && /(DOGUM.?GUN|BIRTH.?DAY|\\bGUN\\b)/.test(sig)) {
          out.birthDay = val;
        } else if (!out.birthMonth && /(DOGUM.?AY|BIRTH.?MONTH|\\bAY\\b)/.test(sig)) {
          const opt = el.tagName === 'SELECT' && el.selectedIndex >= 0 ? el.options[el.selectedIndex] : null;
          out.birthMonth = opt && opt.text ? String(opt.text).trim() : val;
        } else if (!out.birthYear && /(DOGUM.?YIL|BIRTH.?YEAR|\\bYIL\\b)/.test(sig)) {
          out.birthYear = val;
        } else if (!out.email && (el.type === 'email' || /(EPOSTA|E-POSTA|EMAIL|MAIL)/.test(sig))) {
          out.email = val;
        } else if (!out.phoneNumber && (el.type === 'tel' || /(TELEFON|CEP|GSM|PHONE|MOBILE)/.test(sig))) {
          out.phoneNumber = val;
        } else if (!out.fullName && /(AD.?SOYAD|ADSOYAD|FULL.?NAME)/.test(sig)) {
          out.fullName = val;
        } else if (!out.lastName && /(SOYAD|LAST.?NAME|SURNAME)/.test(sig)) {
          out.lastName = val;
        } else if (!out.firstName && /(\\bAD\\b|ADINIZ|VATANDAS_AD|FIRST.?NAME|NAME)/.test(sig) && !/(SOKAK|CADDE|MAHALLE|KONU|KURUM|DOSYA|USER)/.test(sig)) {
          out.firstName = val;
        }
      }
      return out;
    }

    window.__sikayetReadProfileCapture = readFields;

    function emit() {
      try {
        const fields = readFields();
        if (Object.keys(fields).length > 0 && window.__sikayetBridge) {
          window.__sikayetBridge.postMessage(JSON.stringify({ type: 'profileCapture', fields: fields }));
        }
      } catch (_) {}
    }

    if (!window.__sikayetProfileCaptureBound) {
      window.__sikayetProfileCaptureBound = true;
      let lastSerialEmitted = '';
      document.addEventListener('change', emit, true);
      document.addEventListener('blur', emit, true);
      document.addEventListener('input', function (ev) {
        try {
          const el = ev && ev.target;
          if (el && String(el.name || '') === 'Vatandas.SeriSiraNo') {
            const clean = String(el.value || '').replace(/[^A-Za-z0-9]/g, '').toUpperCase();
            if (clean.length === 9 && clean !== lastSerialEmitted) {
              lastSerialEmitted = clean;
              emit();
            }
          }
        } catch (_) {}
      }, true);
    }
  } catch (_) {}
})();
''';
  }
}
