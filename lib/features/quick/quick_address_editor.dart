import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../portals/istanbul_portals.dart';
import '../composer/composer_section_widgets.dart';
import 'quick_address.dart';

/// Changes only the address of the complaint; returns null when cancelled.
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
  final _city = TextEditingController();
  final _district = TextEditingController();
  final _neighborhood = TextEditingController();
  final _street = TextEditingController();
  final _door = TextEditingController();
  final _extra = TextEditingController();

  double? _latitude;
  double? _longitude;
  LocationSource _source = LocationSource.manual;
  bool _includeCoordinates = true;
  bool _coordinatesAreFresh = false;
  bool _isLocating = false;

  /// Once the user types, a location lookup only adds the point (S-10).
  bool _typed = false;

  List<String> _streets = const [];
  bool _isLoadingStreets = false;
  int _streetLoad = 0;
  String _areaCity = '';
  String _areaDistrict = '';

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
    final homeCity = widget.controller.profile.defaultCity.trim();
    _city.text = start.city.isNotEmpty
        ? start.city
        : (homeCity.isNotEmpty ? homeCity : 'İSTANBUL');
    _district.text = start.district;
    _neighborhood.text = start.neighborhood;
    _street.text = start.street;
    _door.text = start.doorNo;
    _extra.text = start.extraAddress;
    _latitude = start.latitude;
    _longitude = start.longitude;
    _source = start.source;
    _includeCoordinates = start.includeCoordinates;
    _rememberArea();
    _loadStreets();
  }

  @override
  void dispose() {
    for (final c in [_city, _district, _neighborhood, _street, _door, _extra]) {
      c.dispose();
    }
    super.dispose();
  }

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
    final streets = await widget.controller.loadStreetsFor(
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

  void _clearCoordinates() {
    _latitude = null;
    _longitude = null;
    _source = LocationSource.manual;
  }

  void _changeCity(String value) {
    if (TurkishValidators.foldToAsciiUpper(value) == _areaCity) return;
    setState(() {
      _typed = true;
      _district.clear();
      _neighborhood.clear();
      _street.clear();
      _clearCoordinates();
      _rememberArea();
    });
    _loadStreets();
  }

  void _changeDistrict(String value) {
    if (TurkishValidators.foldToAsciiUpper(value) == _areaDistrict) return;
    setState(() {
      _typed = true;
      _district.text = value;
      _neighborhood.clear();
      _street.clear();
      _clearCoordinates();
      _rememberArea();
    });
    _loadStreets();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _isLocating = true);
    String? message;
    try {
      final found = await widget.controller.detectCurrentGpsLocation();
      if (!mounted) return;
      if (found == null) {
        message = 'Konum alınamadı. Konum servisini ve iznini kontrol edin.';
      } else {
        final address = QuickAddress.found(found);
        if (_typed && _latitude != null) {
          message = 'Elle girdiğiniz adres korundu.';
          return;
        }
        final fillsText = address.isComplete && !_typed;
        setState(() {
          _latitude = address.latitude;
          _longitude = address.longitude;
          _source = address.source;
          _coordinatesAreFresh = true;
          if (fillsText) {
            _city.text = address.city;
            _district.text = address.district;
            _neighborhood.text = address.neighborhood;
            _street.text = address.street;
            _door.text = address.doorNo;
            _rememberArea();
          }
        });
        if (fillsText) {
          _loadStreets();
        } else {
          message = _typed
              ? 'Elle girdiğiniz adres korundu; yalnızca koordinat eklendi.'
              : 'Koordinat alındı, adresi elle yazın.';
        }
      }
    } catch (_) {
      message = 'Konum alınamadı. Lütfen tekrar deneyin.';
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
        if (message != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      }
    }
  }

  void _save() {
    final before = widget.initial;
    final movedAway = before?.neighborhood != _neighborhood.text.trim() ||
        before?.street != _street.text.trim();
    if (widget.coordinatesAreUncertain && !_coordinatesAreFresh && movedAway) {
      _clearCoordinates();
    }
    Navigator.of(context).pop(
      QuickAddress(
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    void refresh(String _) => setState(() => _typed = true);
    return Scaffold(
      appBar: AppBar(title: const Text('Adresi değiştir')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  ComposerLocationSection(
                    title: 'Olayın adresi',
                    isIstanbul: _isIstanbul,
                    isBusyLocation: _isLocating,
                    showOutsideDistrictWarning: false,
                    showOsmAttribution:
                        controller.profile.allowExternalGeocoding,
                    district: _district.text,
                    resolvedIstanbulDistrict:
                        resolveIstanbulDistrict(_district.text),
                    neighborhood: _neighborhood.text,
                    neighborhoods: _isIstanbul
                        ? controller.neighborhoodsForDistrict(_district.text)
                        : const [],
                    availableStreets: _streets,
                    prioritizedStreets: _isIstanbul
                        ? controller.recentStreetsFor(
                            district: _district.text,
                            neighborhood: _neighborhood.text,
                          )
                        : const [],
                    isLoadingStreets: _isLoadingStreets,
                    streetHelperText: streetMatchHint(_street.text, _streets),
                    latitude: _latitude,
                    longitude: _longitude,
                    locationSource: _source,
                    includeCoordinatesInText: _includeCoordinates,
                    cityController: _city,
                    districtController: _district,
                    neighborhoodController: _neighborhood,
                    streetController: _street,
                    doorController: _door,
                    extraAddressController: _extra,
                    onDetectGps: _useCurrentLocation,
                    onCityChanged: _changeCity,
                    onIstanbulDistrictChanged: _changeDistrict,
                    onFreeTextDistrictChanged: refresh,
                    onNeighborhoodChanged: (_) {
                      _typed = true;
                      _loadStreets();
                    },
                    onStreetChanged: refresh,
                    onDoorChanged: refresh,
                    onExtraAddressChanged: refresh,
                    onToggleIncludeCoordinates: (v) =>
                        setState(() => _includeCoordinates = v),
                    onClearCoordinates: () => setState(_clearCoordinates),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                children: [
                  if (!_isComplete)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('İl, ilçe ve mahalle gerekli.'),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isComplete && !_isLocating ? _save : null,
                      child: const Text('Adresi kaydet'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
