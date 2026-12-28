import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/geo/geo_utils.dart';
import '../../core/geo/turkish_cities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/services/service_interfaces.dart';
import '../shared/address_fields.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/searchable_option_field.dart';
import 'address_map.dart';
import 'quick_address.dart';

/// Tells which official street name the typed one will be matched to.
String? _streetMatchHint(String typed, List<String> officialStreets) {
  if (typed.trim().isEmpty) return null;
  final typedFold = TurkishValidators.foldToAsciiUpper(typed);
  if (officialStreets.isNotEmpty) {
    final match = GeoUtils.matchOfficialStreet(typed, officialStreets);
    final matched = match.matched;
    if (matched != null &&
        TurkishValidators.foldToAsciiUpper(matched) != typedFold) {
      return 'Resmi eşleşme: $matched';
    }
    if (match.isAmbiguous) {
      return 'Birden fazla sokak eşleşti: ${match.candidates.take(2).join(', ')}';
    }
  }
  final expanded = GeoUtils.expandTurkishStreetAbbreviations(typed);
  return typedFold != TurkishValidators.foldToAsciiUpper(expanded)
      ? 'Form eşleştirmesi: $expanded'
      : null;
}

enum _Leave { confirm, stay, discard }

/// Changes only the address of the complaint; returns null when cancelled.
/// The map and the fields follow each other: moving the map writes the
/// address, and "Haritada bul" shows the written address on the map.
class QuickAddressEditor extends StatefulWidget {
  final AppController controller;
  final QuickAddress? initial;

  /// The coordinates are where the phone is now, not where the photo was
  /// surely taken; a different street makes them wrong.
  final bool coordinatesAreUncertain;

  const QuickAddressEditor({
    super.key,
    required this.controller,
    required this.initial,
    required this.coordinatesAreUncertain,
  });

  @override
  State<QuickAddressEditor> createState() => _QuickAddressEditorState();
}

class _QuickAddressEditorState extends State<QuickAddressEditor> {
  /// Shown until a place is known.
  static const _istanbul = LatLng(41.0430, 29.0060);

  final _city = TextEditingController();
  final _district = TextEditingController();
  final _neighborhood = TextEditingController();
  final _street = TextEditingController();
  final _door = TextEditingController();
  final _extra = TextEditingController();
  final _map = MapController();
  final _searchFocus = FocusNode();

  final _cityPart = GlobalKey();
  final _districtPart = GlobalKey();
  final _neighborhoodPart = GlobalKey();

  /// The user wanted to go on, so empty required fields are now errors.
  bool _showMissing = false;

  double? _latitude;
  double? _longitude;
  LocationSource _source = LocationSource.manual;
  bool _includeCoordinates = true;
  bool _coordinatesAreFresh = false;
  bool _isLocating = false;

  /// Only the newest lookup may write into the fields; typing ends it (S-10).
  int _lookup = 0;
  bool _typed = false;

  List<String> _streets = const [];
  bool _isLoadingStreets = false;
  int _streetLoad = 0;
  String _areaCity = '';
  String _areaDistrict = '';

  /// The address as the page opened, to know whether leaving loses something.
  late final QuickAddress _opened;

  AppController get _controller => widget.controller;

  bool get _mapAllowed => _controller.profile.allowExternalGeocoding;

  bool get _isIstanbul =>
      TurkishValidators.foldToAsciiUpper(_city.text) == 'ISTANBUL';

  bool get _isComplete =>
      _city.text.trim().isNotEmpty &&
      _district.text.trim().isNotEmpty &&
      _neighborhood.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final start = widget.initial ?? const QuickAddress();
    // Only the city is suggested when nothing is known; the rest of the home
    // address must never slip into an incident (S-02).
    final homeCity = _controller.profile.defaultCity.trim();
    _write(start);
    if (start.city.isEmpty) {
      _city.text = homeCity.isNotEmpty ? homeCity : 'İSTANBUL';
    }
    _extra.text = start.extraAddress;
    _includeCoordinates = start.includeCoordinates;
    _opened = _read();
    _rememberArea();
    _loadStreets();
  }

  @override
  void dispose() {
    for (final c in [_city, _district, _neighborhood, _street, _door, _extra]) {
      c.dispose();
    }
    _map.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Everything a lookup can change, for writing it and for taking it back.
  QuickAddress _read() => QuickAddress(
        city: _city.text.trim(),
        district: _district.text.trim(),
        neighborhood: _neighborhood.text.trim(),
        street: _street.text.trim(),
        doorNo: _door.text.trim(),
        extraAddress: _extra.text.trim(),
        latitude: _latitude,
        longitude: _longitude,
        source: _source,
        includeCoordinates: _includeCoordinates,
        origin: AddressOrigin.user,
      );

  void _write(QuickAddress address) {
    _city.text = address.city;
    _district.text = address.district;
    _neighborhood.text = address.neighborhood;
    _street.text = address.street;
    _door.text = address.doorNo;
    _setPoint(address.latitude, address.longitude, address.source);
  }

  void _setPoint(double? latitude, double? longitude, LocationSource source) {
    _latitude = latitude;
    _longitude = longitude;
    _source = source;
  }

  void _clearPoint() => _setPoint(null, null, LocationSource.manual);

  Future<void> _loadStreets() async {
    final load = ++_streetLoad;
    final hasArea = _isIstanbul &&
        _district.text.trim().isNotEmpty &&
        _neighborhood.text.trim().isNotEmpty;
    setState(() {
      _streets = const [];
      _isLoadingStreets = hasArea;
    });
    if (!hasArea) return;
    final streets = await _controller.loadStreetsFor(
      district: _district.text,
      neighborhood: _neighborhood.text,
    );
    if (!mounted || load != _streetLoad) return;
    setState(() {
      _streets = streets;
      _isLoadingStreets = false;
    });
  }

  void _rememberArea() {
    _areaCity = TurkishValidators.foldToAsciiUpper(_city.text);
    _areaDistrict = TurkishValidators.foldToAsciiUpper(_district.text);
  }

  void _userTyped() {
    _typed = true;
    _lookup++;
    _isLocating = false;
  }

  void _changeCity(String value) {
    if (TurkishValidators.foldToAsciiUpper(value) == _areaCity) return;
    setState(() {
      _userTyped();
      _district.clear();
      _neighborhood.clear();
      _street.clear();
      _door.clear();
      _clearPoint();
      _rememberArea();
    });
    _loadStreets();
  }

  void _changeDistrict(String value) {
    if (TurkishValidators.foldToAsciiUpper(value) == _areaDistrict) return;
    setState(() {
      _userTyped();
      _district.text = value;
      _neighborhood.clear();
      _street.clear();
      _door.clear();
      _clearPoint();
      _rememberArea();
    });
    _loadStreets();
  }

  Future<void> _allowMap() async {
    try {
      await _controller.saveProfile(
        _controller.profile.copyWith(allowExternalGeocoding: true),
      );
    } catch (e) {
      if (mounted) showMessage(context, 'İzin kaydedilemedi: $e');
    }
    if (mounted) setState(() {});
  }

  /// Runs one lookup; a newer one or typing makes its answer worthless.
  Future<void> _look(Future<void> Function(bool Function() isCurrent) action)
      async {
    final lookup = ++_lookup;
    setState(() => _isLocating = true);
    try {
      await action(() => mounted && lookup == _lookup);
    } catch (_) {
      if (mounted && lookup == _lookup) {
        showMessage(context, 'Konum alınamadı. Lütfen tekrar deneyin.');
      }
    } finally {
      if (mounted && lookup == _lookup) setState(() => _isLocating = false);
    }
  }

  QuickAddress _addressOf(ResolvedAddress found) => QuickAddress.found(
        found,
        neighborhoodsOf: _controller.neighborhoodsForDistrict,
      );

  void _moveMap(double latitude, double longitude) {
    if (!_mapAllowed) return;
    _map.move(LatLng(latitude, longitude), AddressMap.streetZoom);
  }

  Future<void> _useCurrentLocation() => _look((isCurrent) async {
        final found = await _controller.detectCurrentGpsLocation();
        if (!mounted || !isCurrent()) return;
        if (found == null) {
          showMessage(
            context,
            'Konum alınamadı. Konum servisini ve iznini kontrol edin.',
          );
          return;
        }
        if (_typed && _latitude != null) {
          showMessage(context, 'Elle girdiğiniz adres korundu.');
          return;
        }
        final address = _addressOf(found);
        final fillsText = address.isComplete && !_typed;
        setState(() {
          _coordinatesAreFresh = true;
          if (fillsText) {
            _write(address);
            _rememberArea();
          } else {
            _setPoint(address.latitude, address.longitude, address.source);
          }
        });
        _moveMap(found.latitude, found.longitude);
        if (fillsText) {
          _loadStreets();
        } else {
          showMessage(
            context,
            _typed
                ? 'Elle girdiğiniz adres korundu; yalnızca koordinat eklendi.'
                : 'Koordinat alındı, adresi elle yazın.',
          );
        }
      });

  /// The user put the pin somewhere: that place decides the address. What was
  /// typed before can be brought back.
  Future<void> _usePoint(LatLng point) => _look((isCurrent) async {
        final before = _read();
        final wasTyped = _typed;
        setState(() {
          _coordinatesAreFresh = true;
          _setPoint(point.latitude, point.longitude, LocationSource.manual);
        });
        final found = await _controller.resolveAddressOf(
          ResolvedAddress(
            latitude: point.latitude,
            longitude: point.longitude,
            source: LocationSource.manual,
          ),
        );
        if (!mounted || !isCurrent()) return;
        final address = found == null ? null : _addressOf(found);
        if (address == null || address.district.isEmpty) {
          showMessage(
            context,
            'Bu noktanın adresi bulunamadı. Adresi aşağıya yazın.',
          );
          return;
        }
        setState(() {
          _write(address);
          _typed = false;
          _rememberArea();
        });
        _loadStreets();
        if (wasTyped) {
          showMessage(
            context,
            'Adres haritadaki noktaya göre yazıldı.',
            action: SnackBarAction(
              label: 'Geri al',
              onPressed: () {
                if (!mounted) return;
                setState(() {
                  _userTyped();
                  _write(before);
                  _rememberArea();
                });
                _loadStreets();
              },
            ),
          );
        }
      });

  void _choosePlace(ResolvedAddress place) {
    _moveMap(place.latitude, place.longitude);
    _usePoint(LatLng(place.latitude, place.longitude));
  }

  /// A map on its way has no address yet, and an older answer is worthless now.
  void _mapMoves() {
    _lookup++;
    setState(() => _isLocating = true);
  }

  /// Shows the written address on the map without changing what is written.
  Future<void> _showOnMap() => _look((isCurrent) async {
        final written = _read();
        final directory = _controller.addressDirectory;
        final known = _isIstanbul
            ? await directory.placeOfStreet(
                district: written.district,
                neighborhood: written.neighborhood,
                street: written.street,
              )
            : null;
        final places = known != null
            ? [known]
            : await _controller.geocodingService.searchPlaces(
                [
                  written.street,
                  written.neighborhood,
                  written.district,
                  written.city,
                ].where((part) => part.isNotEmpty).join(', '),
              );
        final area = places.isEmpty && _isIstanbul
            ? await directory.placeOfNeighborhood(
                district: written.district,
                neighborhood: written.neighborhood,
              )
            : null;
        if (!mounted || !isCurrent()) return;
        if (area != null) {
          // Only near the place: the address gets no coordinates from this.
          setState(_clearPoint);
          _moveMap(area.latitude, area.longitude);
          showMessage(
            context,
            '${written.street.isEmpty ? 'Mahalle' : 'Bu sokak haritada yok, mahalle'} gösteriliyor. İğneyi sorunun yerine siz getirin.',
          );
          return;
        }
        if (places.isEmpty) {
          showMessage(
            context,
            'Bu adres haritada bulunamadı. Haritayı kaydırarak seçin.',
          );
          return;
        }
        final place = places.first;
        setState(() {
          _coordinatesAreFresh = true;
          _setPoint(place.latitude, place.longitude, LocationSource.manual);
        });
        _moveMap(place.latitude, place.longitude);
      });

  bool _isMissing(TextEditingController field) =>
      _showMissing && field.text.trim().isEmpty;

  /// First required field that was found empty when the user wanted to go on.
  GlobalKey? get _missingPart => _isMissing(_city)
      ? _cityPart
      : _isMissing(_district)
          ? _districtPart
          : (_isMissing(_neighborhood) ? _neighborhoodPart : null);

  /// Marks the required fields that are empty and goes to the first one.
  void _goToMissing() {
    setState(() => _showMissing = true);
    scrollToPart(_missingPart?.currentContext);
  }

  void _save() {
    if (_isLocating) {
      showMessage(context, 'Adres hâlâ bulunuyor. Bitince tekrar dokunun.');
      return;
    }
    if (!_isComplete) return _goToMissing();
    final before = widget.initial;
    final movedAway = before?.neighborhood != _neighborhood.text.trim() ||
        before?.street != _street.text.trim();
    if (widget.coordinatesAreUncertain && !_coordinatesAreFresh && movedAway) {
      _clearPoint();
    }
    Navigator.of(context).pop(_read());
  }

  static Object _content(QuickAddress a) => (
        a.city,
        a.district,
        a.neighborhood,
        a.street,
        a.doorNo,
        a.extraAddress,
        a.latitude,
        a.longitude,
        a.includeCoordinates,
      );

  /// Going back never drops a changed address silently.
  Future<void> _leave() async {
    final now = _read();
    if (!_isLocating && _content(now) == _content(_opened)) {
      Navigator.of(context).pop();
      return;
    }
    final hadAddress = widget.initial?.isComplete ?? false;
    final answer = await askChoice(
      context,
      title: 'Adresi değiştirdiniz ama onaylamadınız',
      message: [
        if (!now.isEmpty && !_isLocating) 'Yeni adres: ${now.oneLine}',
        hadAddress
            ? 'Onaylamadan çıkarsanız önceki adres kalır.'
            : 'Onaylamadan çıkarsanız adres boş kalır.',
      ].join('\n\n'),
      choices: const [
        (_Leave.confirm, 'Yeni adresle devam et'),
        (_Leave.stay, 'Düzenlemeye devam et'),
        (_Leave.discard, 'Onaylamadan çık'),
      ],
    );
    if (!mounted) return;
    if (answer == _Leave.confirm) _save();
    if (answer == _Leave.discard) Navigator.of(context).pop();
  }

  Widget? _buildMap(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    final height = media.size.height - media.viewInsets.bottom;
    if (!_mapAllowed) {
      if (keyboardOpen) return null;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: NoticeCard(
          title: 'Haritadan seçin',
          text:
              'Harita OpenStreetMap\'ten gelir. Baktığınız yerin konumu bu servise ve telefonunuzun adres servisine (çoğu telefonda Google) gönderilir. İkisini de Ayarlar\'dan kapatabilirsiniz.',
          actions: [
            FilledButton(
              onPressed: _allowMap,
              child: const Text('Haritayı aç'),
            ),
            OutlinedButton(
              onPressed: _isLocating ? null : _useCurrentLocation,
              child: const Text('Konumumu bul'),
            ),
          ],
        ),
      );
    }
    final latitude = _latitude;
    final longitude = _longitude;
    return ListenableBuilder(
      listenable: _searchFocus,
      // The form needs the room while the user types into it.
      builder: (_, map) => Visibility(
        visible: !keyboardOpen || _searchFocus.hasFocus,
        maintainState: true,
        child: map!,
      ),
      child: SizedBox(
        height: height * 0.4,
        child: AddressMap(
          controller: _map,
          center: latitude != null && longitude != null
              ? LatLng(latitude, longitude)
              : _istanbul,
          zoom: latitude != null ? AddressMap.streetZoom : 11,
          hasPoint: latitude != null,
          isBusy: _isLocating,
          searchFocus: _searchFocus,
          onMoving: _mapMoves,
          onMoved: _usePoint,
          onLocate: _useCurrentLocation,
          onSearch: (query) => _controller.searchPlaces(
            query,
            istanbulDistrict: _isIstanbul ? _district.text.trim() : '',
          ),
          onPlaceChosen: _choosePlace,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    void typed(String _) => setState(_userTyped);
    final summary = _read();
    final latitude = _latitude;
    final longitude = _longitude;
    return PopScope<QuickAddress>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AppPage(
        title: 'Adresi değiştir',
        top: _buildMap(context),
        nextStep: _missingPart,
        bottom: FilledButton(
          onPressed: _save,
          child: const Text('Adresi onayla'),
        ),
        children: [
          AppPanel(
            children: [
              const PartHeader('Seçili adres'),
              Text(
                summary.isEmpty
                    ? (_mapAllowed
                        ? 'Haritayı sorunun yerine kaydırın veya aşağıya yazın.'
                        : 'Adresi aşağıya yazın.')
                    : summary.oneLine,
                style: text.titleMedium,
              ),
              if (!_isComplete)
                Text('İl, ilçe ve mahalle gerekli.', style: text.bodySmall),
            ],
          ),
          SearchableOptionField(
            key: _cityPart,
            controller: _city,
            errorText: _isMissing(_city) ? 'İli seçin veya yazın' : null,
            dropdownButtonKey: const ValueKey('address_city_dropdown_btn'),
            labelText: 'İl *',
            hintText: 'İl seçin veya yazın',
            options: kTurkishCities,
            pickerTitle: 'İl seçin',
            pickerSearchHint: 'İl ara...',
            onChanged: _changeCity,
          ),
          KeyedSubtree(
            key: _districtPart,
            child: _isIstanbul
                ? IstanbulDistrictField(
                    label: 'İlçe *',
                    district: _district.text,
                    errorText: _isMissing(_district) ? 'İlçeyi seçin' : null,
                    onChanged: _changeDistrict,
                  )
                : TextField(
                    key: const ValueKey('address_district_text_field'),
                    controller: _district,
                    decoration: InputDecoration(
                      labelText: 'İlçe *',
                      hintText: 'Örn: Çankaya',
                      errorText: _isMissing(_district) ? 'İlçeyi yazın' : null,
                    ),
                    onChanged: typed,
                  ),
          ),
          NeighborhoodField(
            key: _neighborhoodPart,
            errorText:
                _isMissing(_neighborhood) ? 'Mahalleyi seçin veya yazın' : null,
            label: 'Mahalle *',
            controller: _neighborhood,
            buttonKey: const ValueKey('address_neighborhood_dropdown_btn'),
            district: _district.text,
            options: _isIstanbul
                ? _controller.neighborhoodsForDistrict(_district.text)
                : const [],
            onChanged: (_) {
              _userTyped();
              _loadStreets();
            },
          ),
          StreetField(
            label: 'Cadde / Sokak',
            controller: _street,
            buttonKey: const ValueKey('address_street_dropdown_btn'),
            area: _neighborhood.text.trim().isNotEmpty
                ? _neighborhood.text
                : _district.text,
            options: _isIstanbul ? _streets : const [],
            recent: _isIstanbul
                ? _controller.recentStreetsFor(
                    district: _district.text,
                    neighborhood: _neighborhood.text,
                  )
                : const [],
            isLoading: _isIstanbul && _isLoadingStreets,
            helperText: _streetMatchHint(_street.text, _streets),
            onChanged: typed,
          ),
          if (_mapAllowed)
            OutlinedButton.icon(
              onPressed: _isLocating
                  ? null
                  : (_district.text.trim().isEmpty ? _goToMissing : _showOnMap),
              icon: const Icon(Icons.map_outlined),
              label: const Text('Haritada bul'),
            ),
          if (_door.text.trim().isEmpty)
            Text(
              'Birçok kurum kapı no ister. Bulunamadıysa en yakın binanın numarasını yazın.',
              style: text.bodySmall,
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _door,
                  decoration: const InputDecoration(labelText: 'Kapı No'),
                  onChanged: typed,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _extra,
                  decoration: const InputDecoration(
                    labelText: 'Adres tarifi',
                    hintText: 'Örn: Eczanenin önü',
                  ),
                  // The directions belong to no lookup, so they end none.
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (latitude != null && longitude != null)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Koordinat (${switch (_source) {
                          LocationSource.exif => 'fotoğraf',
                          LocationSource.gps => 'GPS',
                          LocationSource.manual => 'harita',
                        }}): ${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}',
                        style: text.bodySmall,
                      ),
                      FilterChip(
                        label: const Text('Metne koordinat ekle'),
                        selected: _includeCoordinates,
                        onSelected: (on) =>
                            setState(() => _includeCoordinates = on),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('clear_coords_btn'),
                  tooltip: 'Koordinatı temizle',
                  icon: const Icon(Icons.location_off_outlined),
                  onPressed: () => setState(_clearPoint),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
