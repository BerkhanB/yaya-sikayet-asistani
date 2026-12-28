import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../domain/services/service_interfaces.dart';

/// Map with a pin that stays in the middle: the user moves the map under it.
/// Shows OpenStreetMap, so it is built only after the user allowed that.
class AddressMap extends StatefulWidget {
  /// Replaced in tests, which have no network.
  @visibleForTesting
  static TileProvider? debugTileProvider;

  static const double streetZoom = 17;

  final MapController controller;
  final LatLng center;
  final double zoom;

  /// False while the address has no point yet; the pin is then only a tool.
  final bool hasPoint;
  final bool isBusy;
  final FocusNode searchFocus;

  /// The user started to move the map; [onMoved] follows once it rests.
  final VoidCallback onMoving;

  /// The user moved the map and stopped here.
  final ValueChanged<LatLng> onMoved;
  final VoidCallback onLocate;
  final Future<List<ResolvedAddress>> Function(String query) onSearch;
  final ValueChanged<ResolvedAddress> onPlaceChosen;

  const AddressMap({
    super.key,
    required this.controller,
    required this.center,
    required this.zoom,
    required this.hasPoint,
    required this.isBusy,
    required this.searchFocus,
    required this.onMoving,
    required this.onMoved,
    required this.onLocate,
    required this.onSearch,
    required this.onPlaceChosen,
  });

  @override
  State<AddressMap> createState() => _AddressMapState();
}

class _AddressMapState extends State<AddressMap> {
  /// The address is looked up only once the map rests this long.
  static const _restTime = Duration(milliseconds: 700);

  final _tiles = AddressMap.debugTileProvider ??
      NetworkTileProvider(silenceExceptions: true);
  final _search = TextEditingController();
  Timer? _rest;
  bool _isMoving = false;
  bool _isSearching = false;

  /// Null when no search was made; empty when nothing was found.
  List<ResolvedAddress>? _results;

  @override
  void dispose() {
    _rest?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _moved(MapCamera camera, bool byUser) {
    if (!byUser) return;
    if (!_isMoving) {
      setState(() => _isMoving = true);
      widget.onMoving();
    }
    _rest?.cancel();
    _rest = Timer(_restTime, () {
      if (!mounted) return;
      setState(() => _isMoving = false);
      widget.onMoved(widget.controller.camera.center);
    });
  }

  void _zoomBy(double step) {
    final camera = widget.controller.camera;
    widget.controller.move(camera.center, camera.zoom + step);
  }

  Future<void> _submitSearch(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _isSearching = true);
    final results = await widget.onSearch(query);
    if (!mounted) return;
    setState(() {
      _isSearching = false;
      _results = results;
    });
  }

  void _clearSearch() => setState(() {
        _search.clear();
        _results = null;
      });

  void _choose(ResolvedAddress place) {
    _clearSearch();
    widget.onPlaceChosen(place);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final results = _results;
    return Stack(
      children: [
        FlutterMap(
          mapController: widget.controller,
          options: MapOptions(
            initialCenter: widget.center,
            initialZoom: widget.zoom,
            minZoom: 5,
            maxZoom: 19,
            backgroundColor: colors.surfaceContainerHigh,
            interactionOptions: const InteractionOptions(
              // After a fast swipe the library always moves on by a whole map
              // height; the map has to stop where the finger lets go.
              flags: InteractiveFlag.all &
                  ~InteractiveFlag.rotate &
                  ~InteractiveFlag.flingAnimation,
            ),
            onPositionChanged: _moved,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'tr.yaya.sikayet.sikayet_uygulamasi',
              tileProvider: _tiles,
              tileBuilder: isDark ? darkModeTileBuilder : null,
            ),
          ],
        ),
        // The tip of the pin, not its middle, marks the place.
        IgnorePointer(
          child: Align(
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 180),
                offset: Offset(0, _isMoving ? -0.25 : 0),
                child: Icon(
                  widget.hasPoint || _isMoving
                      ? Icons.location_on
                      : Icons.location_on_outlined,
                  size: 48,
                  color: colors.primary,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 4,
          bottom: 4,
          child: ColoredBox(
            color: colors.surface.withValues(alpha: 0.85),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '© OpenStreetMap katkıda bulunanlar',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
        ),
        Positioned(
          right: AppSpacing.gap,
          bottom: AppSpacing.gap,
          child: Column(
            children: [
              IconButton.filledTonal(
                tooltip: 'Yakınlaştır',
                onPressed: () => _zoomBy(1),
                icon: const Icon(Icons.add),
              ),
              IconButton.filledTonal(
                tooltip: 'Uzaklaştır',
                onPressed: () => _zoomBy(-1),
                icon: const Icon(Icons.remove),
              ),
              IconButton.filled(
                tooltip: 'Konumumu bul',
                onPressed: widget.isBusy ? null : widget.onLocate,
                icon: const Icon(Icons.my_location),
              ),
            ],
          ),
        ),
        if (widget.isBusy || _isSearching)
          const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(minHeight: 3),
          ),
        Positioned(
          top: AppSpacing.gap,
          left: AppSpacing.gap,
          right: AppSpacing.gap,
          bottom: AppSpacing.gap,
          child: Column(
            children: [
              Material(
                elevation: 2,
                borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
                child: TextField(
                  controller: _search,
                  focusNode: widget.searchFocus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Cadde, mahalle veya yer ara',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: results == null
                        ? null
                        : IconButton(
                            tooltip: 'Aramayı temizle',
                            icon: const Icon(Icons.close),
                            onPressed: _clearSearch,
                          ),
                  ),
                  onSubmitted: _submitSearch,
                ),
              ),
              if (results != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Material(
                      elevation: 2,
                      clipBehavior: Clip.antiAlias,
                      borderRadius:
                          BorderRadius.circular(AppSpacing.controlRadius),
                      child: ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: [
                          if (results.isEmpty)
                            const ListTile(
                              title: Text('Yer bulunamadı. Haritayı kaydırın.'),
                            ),
                          for (final place in results)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.place_outlined),
                              title: Text(
                                place.displayAddress,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _choose(place),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
