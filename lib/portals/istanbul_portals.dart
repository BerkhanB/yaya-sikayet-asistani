import '../core/validators/turkish_validators.dart';
import 'besiktas_adapter.dart';
import 'bridge360_adapter.dart';
import 'cimer_adapter.dart';
import 'edevlet_ebelediye_adapter.dart';
import 'esenler_adapter.dart';
import 'portal_adapter.dart';
import 'ulakbel_adapter.dart';
import 'universal_ebelediye_adapter.dart';
import 'whatsapp_adapter.dart';

/// All 39 official Istanbul districts in Turkish uppercase (alphabetical).
const List<String> kIstanbulDistricts = [
  'ADALAR',
  'ARNAVUTKÖY',
  'ATAŞEHİR',
  'AVCILAR',
  'BAĞCILAR',
  'BAHÇELİEVLER',
  'BAKIRKÖY',
  'BAŞAKŞEHİR',
  'BAYRAMPAŞA',
  'BEŞİKTAŞ',
  'BEYKOZ',
  'BEYLİKDÜZÜ',
  'BEYOĞLU',
  'BÜYÜKÇEKMECE',
  'ÇATALCA',
  'ÇEKMEKÖY',
  'ESENLER',
  'ESENYURT',
  'EYÜPSULTAN',
  'FATİH',
  'GAZİOSMANPAŞA',
  'GÜNGÖREN',
  'KADIKÖY',
  'KAĞITHANE',
  'KARTAL',
  'KÜÇÜKÇEKMECE',
  'MALTEPE',
  'PENDİK',
  'SANCAKTEPE',
  'SARIYER',
  'SİLİVRİ',
  'SULTANBEYLİ',
  'SULTANGAZİ',
  'ŞİLE',
  'ŞİŞLİ',
  'TUZLA',
  'ÜMRANİYE',
  'ÜSKÜDAR',
  'ZEYTİNBURNU',
];

/// Verified Istanbul district municipalities running Aphel Bridge 360 (v1 & v2).
const List<PortalAdapter> kIstanbulBridge360Adapters = [
  BesiktasPortalAdapter(),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'atasehir_bel',
      displayName: 'Ataşehir Belediyesi',
      shortName: 'Ataşehir Bel.',
      district: 'ATAŞEHİR',
      entryUrl: 'https://bridge.atasehir.bel.tr/web-ticket.html?tscf=1',
      hostname: 'bridge.atasehir.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'avcilar_bel',
      displayName: 'Avcılar Belediyesi',
      shortName: 'Avcılar Bel.',
      district: 'AVCILAR',
      entryUrl: 'https://bridge.avcilar.bel.tr/web-ticket.html?tscf=4',
      hostname: 'bridge.avcilar.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'bakirkoy_bel',
      displayName: 'Bakırköy Belediyesi',
      shortName: 'Bakırköy Bel.',
      district: 'BAKIRKÖY',
      entryUrl: 'https://cozum.bakirkoy.bel.tr/web-ticket.html?tscf=1',
      hostname: 'cozum.bakirkoy.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'basaksehir_bel',
      displayName: 'Başakşehir Belediyesi',
      shortName: 'Başakşehir Bel.',
      district: 'BAŞAKŞEHİR',
      entryUrl: 'https://ortak.basaksehir.bel.tr/web-ticket.html?tscf=1',
      hostname: 'ortak.basaksehir.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'beykoz_bel',
      displayName: 'Beykoz Belediyesi',
      shortName: 'Beykoz Bel.',
      district: 'BEYKOZ',
      entryUrl: 'https://gorev.beykoz.bel.tr/web-ticket-v2.html?tscf=3',
      hostname: 'gorev.beykoz.bel.tr',
      isV2: true,
      requiresSmsOtp: true,
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'beyoglu_bel',
      displayName: 'Beyoğlu Belediyesi',
      shortName: 'Beyoğlu Bel.',
      district: 'BEYOĞLU',
      entryUrl: 'https://iletisim.beyoglu.bel.tr/web-ticket.html?tscf=1',
      hostname: 'iletisim.beyoglu.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'catalca_bel',
      displayName: 'Çatalca Belediyesi',
      shortName: 'Çatalca Bel.',
      district: 'ÇATALCA',
      entryUrl: 'https://bridge360.catalca.bel.tr/web-ticket.html?tscf=1',
      hostname: 'bridge360.catalca.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'eyupsultan_bel',
      displayName: 'Eyüpsultan Belediyesi',
      shortName: 'Eyüpsultan Bel.',
      district: 'EYÜPSULTAN',
      entryUrl: 'https://esim.eyupsultan.bel.tr/web-ticket.html?tscf=1',
      hostname: 'esim.eyupsultan.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'fatih_bel',
      displayName: 'Fatih Belediyesi',
      shortName: 'Fatih Bel.',
      district: 'FATİH',
      entryUrl: 'https://fabim.fatih.bel.tr/web-ticket.html?tscf=2',
      hostname: 'fabim.fatih.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'gungoren_bel',
      displayName: 'Güngören Belediyesi',
      shortName: 'Güngören Bel.',
      district: 'GÜNGÖREN',
      entryUrl: 'https://bridge360.gungoren.bel.tr/web-ticket.html?tscf=1',
      hostname: 'bridge360.gungoren.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'kadikoy_bel',
      displayName: 'Kadıköy Belediyesi',
      shortName: 'Kadıköy Bel.',
      district: 'KADIKÖY',
      entryUrl: 'https://bridge.kadikoy.bel.tr/web-ticket.html?tscf=2',
      hostname: 'bridge.kadikoy.bel.tr',
      requiresSmsOtp: true,
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'kartal_bel',
      displayName: 'Kartal Belediyesi',
      shortName: 'Kartal Bel.',
      district: 'KARTAL',
      entryUrl: 'https://kimer360.kartal.bel.tr/web-ticket-v2.html?tscf=1',
      hostname: 'kimer360.kartal.bel.tr',
      isV2: true,
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'kucukcekmece_bel',
      displayName: 'Küçükçekmece Belediyesi',
      shortName: 'Küçükçekmece Bel.',
      district: 'KÜÇÜKÇEKMECE',
      entryUrl: 'https://iletisim.kucukcekmece.bel.tr/web-ticket.html?tscf=5',
      hostname: 'iletisim.kucukcekmece.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'maltepe_bel',
      displayName: 'Maltepe Belediyesi',
      shortName: 'Maltepe Bel.',
      district: 'MALTEPE',
      entryUrl: 'https://bridge.maltepe.bel.tr/web-ticket.html?tscf=118',
      hostname: 'bridge.maltepe.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'pendik_bel',
      displayName: 'Pendik Belediyesi',
      shortName: 'Pendik Bel.',
      district: 'PENDİK',
      entryUrl: 'https://uygulama.pendik.bel.tr/web-ticket.html?tscf=1',
      hostname: 'uygulama.pendik.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'sariyer_bel',
      displayName: 'Sarıyer Belediyesi',
      shortName: 'Sarıyer Bel.',
      district: 'SARIYER',
      entryUrl: 'https://iletisim.sariyer.bel.tr/web-ticket.html?tscf=1',
      hostname: 'iletisim.sariyer.bel.tr',
      requiresSmsOtp: true,
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'sile_bel',
      displayName: 'Şile Belediyesi',
      shortName: 'Şile Bel.',
      district: 'ŞİLE',
      entryUrl: 'https://bridge360.sile.bel.tr/web-ticket.html?tscf=1',
      hostname: 'bridge360.sile.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'sisli_bel',
      displayName: 'Şişli Belediyesi',
      shortName: 'Şişli Bel.',
      district: 'ŞİŞLİ',
      entryUrl: 'https://iletisim.sisli.bel.tr/web-ticket-v2.html?tscf=1',
      hostname: 'iletisim.sisli.bel.tr',
      isV2: true,
      requiresSmsOtp: true,
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'umraniye_bel',
      displayName: 'Ümraniye Belediyesi',
      shortName: 'Ümraniye Bel.',
      district: 'ÜMRANİYE',
      entryUrl: 'https://bridge.umraniye.bel.tr/web-ticket.html?tscf=1',
      hostname: 'bridge.umraniye.bel.tr',
    ),
  ),
  Bridge360PortalAdapter(
    Bridge360PortalConfig(
      id: 'uskudar_bel',
      displayName: 'Üsküdar Belediyesi',
      shortName: 'Üsküdar Bel.',
      district: 'ÜSKÜDAR',
      entryUrl: 'https://shpanel.uskudar.bel.tr/web-ticket.html?tscf=1',
      hostname: 'shpanel.uskudar.bel.tr',
    ),
  ),
];

/// Verified Istanbul official WhatsApp complaint/tip lines.
const List<PortalAdapter> kIstanbulWhatsAppAdapters = [
  WhatsAppPortalAdapter(
    id: 'ibb_whatsapp',
    displayName: 'İBB Çözüm Merkezi (WhatsApp 153)',
    shortName: 'İBB WhatsApp',
    whatsappPhone: '905521530034',
    coverage: PortalCoverage(city: 'İSTANBUL'),
    role: PortalRole.metropolitanMunicipality,
    botMenuHint: true,
  ),
  WhatsAppPortalAdapter(
    id: 'arnavutkoy_whatsapp',
    displayName: 'Arnavutköy Belediyesi (WhatsApp)',
    shortName: 'Arnavutköy WA',
    whatsappPhone: '905309195000',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'ARNAVUTKÖY'),
    role: PortalRole.districtMunicipality,
  ),
  WhatsAppPortalAdapter(
    id: 'atasehir_whatsapp',
    displayName: 'Ataşehir Belediyesi (WhatsApp)',
    shortName: 'Ataşehir WA',
    whatsappPhone: '905301664873',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'ATAŞEHİR'),
    role: PortalRole.districtMunicipality,
  ),
  WhatsAppPortalAdapter(
    id: 'bagcilar_whatsapp',
    displayName: 'Bağcılar Belediyesi (WhatsApp)',
    shortName: 'Bağcılar WA',
    whatsappPhone: '905524100600',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'BAĞCILAR'),
    role: PortalRole.districtMunicipality,
  ),
  WhatsAppPortalAdapter(
    id: 'bakirkoy_whatsapp',
    displayName: 'Bakırköy Belediyesi (WhatsApp)',
    shortName: 'Bakırköy WA',
    whatsappPhone: '905529127336',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'BAKIRKÖY'),
    role: PortalRole.districtMunicipality,
  ),
  WhatsAppPortalAdapter(
    id: 'beykoz_whatsapp',
    displayName: 'Beykoz Belediyesi (WhatsApp)',
    shortName: 'Beykoz WA',
    whatsappPhone: '905338131010',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'BEYKOZ'),
    role: PortalRole.districtMunicipality,
  ),
  WhatsAppPortalAdapter(
    id: 'esenyurt_whatsapp',
    displayName: 'Esenyurt Belediyesi (WhatsApp)',
    shortName: 'Esenyurt WA',
    whatsappPhone: '905338970000',
    coverage: PortalCoverage(city: 'İSTANBUL', district: 'ESENYURT'),
    role: PortalRole.districtMunicipality,
  ),
];

/// Verified Istanbul district municipalities running ulakBELL
/// (`WebBasvuru` or `WebForm`).
const List<PortalAdapter> kIstanbulUlakbelAdapters = [
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'bahcelievler_bel',
      displayName: 'Bahçelievler Belediyesi',
      shortName: 'Bahçelievler Bel.',
      district: 'BAHÇELİEVLER',
      entryUrl: 'https://ulakbel.bahcelievler.bel.tr/WebBasvuru#/',
      hostname: 'ulakbel.bahcelievler.bel.tr',
      requiresSmsOtp: true,
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'buyukcekmece_bel',
      displayName: 'Büyükçekmece Belediyesi',
      shortName: 'Büyükçekmece Bel.',
      district: 'BÜYÜKÇEKMECE',
      entryUrl: 'https://ulakbel.bcekmece.bel.tr/WebForm',
      hostname: 'ulakbel.bcekmece.bel.tr',
      isWebForm: true,
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'esenyurt_bel',
      displayName: 'Esenyurt Belediyesi',
      shortName: 'Esenyurt Bel.',
      district: 'ESENYURT',
      entryUrl:
          'https://ulakbel.esenyurt.bel.tr/WebForm/istek-sikayet-bilgi-edinme',
      hostname: 'ulakbel.esenyurt.bel.tr',
      isWebForm: true,
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'gaziosmanpasa_bel',
      displayName: 'Gaziosmanpaşa Belediyesi',
      shortName: 'Gaziosmanpaşa Bel.',
      district: 'GAZİOSMANPAŞA',
      entryUrl: 'https://beyazmasa.gaziosmanpasa.bel.tr/WebBasvuru/#/',
      hostname: 'beyazmasa.gaziosmanpasa.bel.tr',
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'sultanbeyli_bel',
      displayName: 'Sultanbeyli Belediyesi',
      shortName: 'Sultanbeyli Bel.',
      district: 'SULTANBEYLİ',
      entryUrl: 'https://ulakbel.sultanbeyli.bel.tr/WebBasvuru/isteksikayet#/',
      hostname: 'ulakbel.sultanbeyli.bel.tr',
      requiresSmsOtp: true,
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'sultangazi_bel',
      displayName: 'Sultangazi Belediyesi',
      shortName: 'Sultangazi Bel.',
      district: 'SULTANGAZİ',
      entryUrl:
          'https://ulakbel.sultangazi.bel.tr/WebBasvuru/istekvesikayet-web',
      hostname: 'ulakbel.sultangazi.bel.tr',
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'tuzla_bel',
      displayName: 'Tuzla Belediyesi',
      shortName: 'Tuzla Bel.',
      district: 'TUZLA',
      entryUrl: 'https://ulakbel.tuzla.bel.tr/WebForm',
      hostname: 'ulakbel.tuzla.bel.tr',
      isWebForm: true,
      requiresSmsOtp: true,
    ),
  ),
  UlakbelPortalAdapter(
    UlakbelPortalConfig(
      id: 'zeytinburnu_bel',
      displayName: 'Zeytinburnu Belediyesi',
      shortName: 'Zeytinburnu Bel.',
      district: 'ZEYTİNBURNU',
      entryUrl: 'https://ulakbel.zeytinburnu.bel.tr:8880/WebBasvuru//#/',
      hostname: 'ulakbel.zeytinburnu.bel.tr',
    ),
  ),
];

/// Verified Istanbul district municipalities running Universal Yazılım
/// e-Belediye (`/SikayetOneri/DilekSikayetOlustur`).
const List<PortalAdapter> kIstanbulUniversalAdapters = [
  UniversalEbelediyeAdapter(
    UniversalPortalConfig(
      id: 'bayrampasa_bel',
      displayName: 'Bayrampaşa Belediyesi',
      shortName: 'Bayrampaşa Bel.',
      district: 'BAYRAMPAŞA',
      entryUrl:
          'https://ebelediye.bayrampasa.bel.tr/SikayetOneri/DilekSikayetOlustur',
      hostname: 'ebelediye.bayrampasa.bel.tr',
    ),
  ),
  UniversalEbelediyeAdapter(
    UniversalPortalConfig(
      id: 'kagithane_bel',
      displayName: 'Kağıthane Belediyesi',
      shortName: 'Kağıthane Bel.',
      district: 'KAĞITHANE',
      entryUrl:
          'https://e-belediye.kagithane.bel.tr/SikayetOneri/DilekSikayetOlustur/',
      hostname: 'e-belediye.kagithane.bel.tr',
    ),
  ),
  UniversalEbelediyeAdapter(
    UniversalPortalConfig(
      id: 'sancaktepe_bel',
      displayName: 'Sancaktepe Belediyesi',
      shortName: 'Sancaktepe Bel.',
      district: 'SANCAKTEPE',
      entryUrl:
          'https://e-belediye.sancaktepe.bel.tr/SikayetOneri/DilekSikayetOlustur/',
      hostname: 'e-belediye.sancaktepe.bel.tr',
      requiresSmsOtp: true,
    ),
  ),
];

/// Custom public Web SPA district portals (currently Esenler OMIS).
const List<PortalAdapter> kIstanbulCustomWebAdapters = [
  EsenlerPortalAdapter(),
];

/// Nationwide official portals requiring manual e-Devlet authentication.
const List<PortalAdapter> kNationalPortalAdapters = [
  CimerPortalAdapter(),
  EdevletEbelediyeAdapter(),
];

/// Official spelling of an İstanbul district, or null when it is not one.
String? resolveIstanbulDistrict(String raw) {
  final folded = TurkishValidators.foldToAsciiUpper(raw);
  if (folded.isEmpty) return null;
  for (final d in kIstanbulDistricts) {
    if (TurkishValidators.foldToAsciiUpper(d) == folded) return d;
  }
  return null;
}
