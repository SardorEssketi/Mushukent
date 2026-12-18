import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/location/location_failure_dialog.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/validation/phone_numbers.dart';
import '../../../../core/widgets/app_components.dart' show PhotoPin, PlaceTile;
import '../../../../core/widgets/marker_detail_actions.dart';
import '../../../../core/widgets/osm_attribution.dart';
import '../../../posts/application/post_view_recorder.dart';
import '../../application/map_marker_selection.dart';
import '../../application/map_places_cache.dart';
import '../../application/map_tiles.dart';
import '../../application/map_viewport.dart';
import '../../../../core/widgets/busy_retry_action.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../widgets/map_clustered_marker_layer.dart';
import '../widgets/map_floating_controls.dart';
import '../widgets/map_marker_visual.dart';
import '../widgets/map_post_preview.dart';
import '../widgets/map_sheet_height_reporter.dart';
import '../widgets/place_category_display.dart';
import '../widgets/themed_map_tiles.dart';

/// This stays null until the user explicitly asks to use device location.
/// Tashkent remains a map viewport and query fallback, never a user location.
final _mapSearchLocationProvider = StateProvider<GeoPoint?>((ref) => null);

enum _MapLayer {
  observations(Icons.pets_outlined, null),
  needsHelp(Icons.warning_amber_outlined, null),
  lostPets(Icons.search_outlined, null),
  // Places: the marker's own icons (see [mapVisualIcon]).
  vets(Icons.medical_services, 'veterinary'),
  vetPharmacies(Icons.local_pharmacy, 'veterinary_pharmacy'),
  shops(Icons.storefront, 'pet_shop'),
  shelters(Icons.home, 'shelter');

  const _MapLayer(this.icon, this.placeCategory);

  final IconData icon;
  final String? placeCategory;
}

final _mapLayersProvider = StateProvider<Set<_MapLayer>>(
  (ref) => {
    _MapLayer.observations,
    _MapLayer.needsHelp,
    _MapLayer.lostPets,
    _MapLayer.vets,
    _MapLayer.vetPharmacies,
    _MapLayer.shops,
    _MapLayer.shelters,
  },
);

/// Height of the row of layer pills at the top of the map (their tap target).
const _layerPillsHeight = 48.0;

/// Width of the fade at the end of the row of layer pills.
const _layerPillsFade = 24.0;

/// How far the top scrim fades out below the layer pills.
const _topScrimFade = 20.0;

/// Height of a bottom sheet's drag handle (Material 3).
const _sheetDragHandleHeight = 48.0;

/// The camera centre that shows [point] in the middle of the part of the map
/// below [topOverlay] (the floating layer pills) at [zoom].
@visibleForTesting
LatLng cameraCenterBelowOverlay(LatLng point, double zoom, double topOverlay) {
  const crs = Epsg3857();
  final pixel = crs.latLngToOffset(point, zoom);
  return crs.offsetToLatLng(pixel - Offset(0, topOverlay / 2), zoom);
}

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({
    super.key,
    this.focusLocation,
    this.focusLostPetId,
    this.focusNeedsHelp = false,
  });

  @visibleForTesting
  static int debugBuildCount = 0;

  final GeoPoint? focusLocation;
  final String? focusLostPetId;

  /// Rings [focusLocation] as the place a Cat needs help post was reported.
  final bool focusNeedsHelp;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with TickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final TileLayer _tileLayer = buildMapTileLayer();
  AnimationController? _centerAnimationController;
  late final ViewportRequestScheduler _viewportScheduler;
  MapCamera? _currentCamera;
  ApiPage<CatSummary>? _catPage;
  List<PlaceSummary> _places = const [];
  ApiPage<LostPetMapData>? _lostPetPage;
  late final MapPlacesController _placesController;
  final _catResponses = ViewportResponseCache<ApiPage<CatSummary>>();
  final _lostPetResponses = ViewportResponseCache<ApiPage<LostPetMapData>>();
  final _mapError = ValueNotifier<Object?>(null);
  final _refreshingMap = ValueNotifier<bool>(false);
  final _markerSelection = MapMarkerSelection();
  final ViewportRequestGuard _viewportRequestGuard = ViewportRequestGuard();
  bool _mapReady = false;
  bool _forceNextDynamicRefresh = false;
  bool _requestingLocation = false;
  List<MapMarkerGroup>? _cachedPlaceGroups;

  /// The selected-place layer's marker for each place key, built with
  /// [_cachedPlaceGroups].
  Map<String, Marker> _selectedPlaceMarkers = const {};
  List<PlaceSummary>? _cachedPlaceSource;
  String? _cachedPlaceFilter;
  AppStrings? _cachedPlaceStrings;
  int _selectionPruneGeneration = 0;

  @override
  void initState() {
    super.initState();
    _viewportScheduler = ViewportRequestScheduler(
      onScheduled: _viewportRequestGuard.invalidate,
      onSettled: (query) => unawaited(_loadViewport(query)),
    );
    _placesController = ref.read(mapPlacesControllerProvider);
    _places = _placesController.places;
    _placesController.addListener(_onPlacesChanged);
    unawaited(_openPlaces());
  }

  Future<void> _openPlaces() async {
    try {
      await _placesController.open();
    } catch (error) {
      if (mounted) _mapError.value = error;
    }
  }

  void _onPlacesChanged() {
    if (!mounted || identical(_places, _placesController.places)) return;
    setState(() => _places = _placesController.places);
  }

  String _dynamicFilterKey(Set<_MapLayer> layers) {
    return (_MapLayer.values
            .take(3)
            .where(layers.contains)
            .map((layer) => layer.name)
            .toList(growable: false))
        .join(',');
  }

  String? _catKind(Set<_MapLayer> layers) {
    final showObservations = layers.contains(_MapLayer.observations);
    final showNeedsHelp = layers.contains(_MapLayer.needsHelp);
    if (showObservations == showNeedsHelp) {
      return null;
    }
    return showNeedsHelp ? 'needs_help' : 'observation';
  }

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The Map tab keeps its state, so a new deep link to a location must move
    // the existing camera; the initial camera only applies on first build.
    final focus = mapSupportedLocation(widget.focusLocation);
    final previous = mapSupportedLocation(oldWidget.focusLocation);
    if (focus != null &&
        _mapReady &&
        (focus.latitude != previous?.latitude ||
            focus.longitude != previous?.longitude)) {
      _centerBelowPills(
        _clampToTashkent(LatLng(focus.latitude, focus.longitude)),
        16,
      );
    }
  }

  void _onMapReady() {
    if (_mapReady || !mounted) {
      return;
    }
    _mapReady = true;
    _onCameraChanged(_mapController.camera, true, force: true);
  }

  void _onCameraChanged(
    MapCamera camera,
    bool hasGesture, {
    bool force = false,
  }) {
    if (!_mapReady && !force) {
      return;
    }
    _currentCamera = camera;
    if (force) _forceNextDynamicRefresh = true;
    final query = MapViewportQuery.fromCamera(
      camera,
      allowedBounds: tashkentMapBounds,
    );
    _viewportScheduler.schedule(
      query,
      filterKey: _dynamicFilterKey(ref.read(_mapLayersProvider)),
      force: force,
    );
  }

  Future<void> _loadViewport(MapViewportQuery query) async {
    if (!mounted) {
      return;
    }
    final requestGeneration = _viewportRequestGuard.begin();
    final mutationRevision = ref.read(postMutationRevisionProvider);
    final force = _forceNextDynamicRefresh;
    _forceNextDynamicRefresh = false;
    final layers = ref.read(_mapLayersProvider);
    final showCats = layers.contains(_MapLayer.observations) ||
        layers.contains(_MapLayer.needsHelp);
    final showLostPets = layers.contains(_MapLayer.lostPets);
    if (!showCats && !showLostPets) return;
    final catKind = _catKind(layers);
    final api = ref.read(mushukistanApiProvider);

    _refreshingMap.value = true;
    _mapError.value = null;

    try {
      final catsFuture = showCats
          ? _catResponses.get(
              '${query.bbox}|${catKind ?? 'all'}',
              () => api.listCats(
                filter: 'recently_added',
                bbox: query.bbox,
                limit: 100,
                kind: catKind,
              ),
              force: force,
            )
          : Future<ApiPage<CatSummary>?>.value(null);
      final lostPetsFuture = showLostPets
          ? _lostPetResponses.get(
              query.bbox,
              () => api.listMapLostPets(bbox: query.bbox, limit: 100),
              force: force,
            )
          : Future<ApiPage<LostPetMapData>?>.value(null);
      final results = await Future.wait<Object?>([
        catsFuture,
        lostPetsFuture,
      ]);
      if (!mounted || !_viewportRequestGuard.isCurrent(requestGeneration)) {
        return;
      }
      final cats = results[0] as ApiPage<CatSummary>?;
      final lostPets = results[1] as ApiPage<LostPetMapData>?;
      if (lostPets != null &&
          mutationRevision == ref.read(postMutationRevisionProvider)) {
        final serverIds = lostPets.items.map((pet) => pet.id).toSet();
        final overrides = ref.read(lostPetMutationOverridesProvider);
        if (overrides.keys.any(serverIds.contains)) {
          ref.read(lostPetMutationOverridesProvider.notifier).state = {
            for (final entry in overrides.entries)
              if (!serverIds.contains(entry.key)) entry.key: entry.value,
          };
        }
        final locallyResolved = ref.read(resolvedLostPetIdsProvider);
        if (locallyResolved.any(serverIds.contains)) {
          ref.read(resolvedLostPetIdsProvider.notifier).state =
              locallyResolved.difference(serverIds);
        }
      }
      if ((cats != null && !identical(cats, _catPage)) ||
          (lostPets != null && !identical(lostPets, _lostPetPage))) {
        setState(() {
          _catPage = cats ?? _catPage;
          _lostPetPage = lostPets ?? _lostPetPage;
        });
      }
    } catch (error) {
      if (mounted && _viewportRequestGuard.isCurrent(requestGeneration)) {
        _mapError.value = error;
      }
    } finally {
      if (mounted && _viewportRequestGuard.isCurrent(requestGeneration)) {
        _refreshingMap.value = false;
      }
    }
  }

  void _centerOnLocation(
    LatLng targetCenter,
    double targetZoom, {
    double targetRotation = 0,
    Duration duration = const Duration(milliseconds: 500),
  }) {
    if (duration == Duration.zero) {
      // Reduced motion: the map jumps.
      _centerAnimationController?.dispose();
      _centerAnimationController = null;
      _mapController.moveAndRotate(targetCenter, targetZoom, targetRotation);
      return;
    }
    final camera = _mapController.camera;
    final latTween = Tween<double>(
      begin: camera.center.latitude,
      end: targetCenter.latitude,
    );
    final lonTween = Tween<double>(
      begin: camera.center.longitude,
      end: targetCenter.longitude,
    );
    final zoomTween = Tween<double>(
      begin: camera.zoom,
      end: targetZoom,
    );
    final rotationStart = camera.rotation;
    final rotationDelta =
        _shortestRotationDelta(rotationStart, targetRotation);

    _centerAnimationController?.dispose();
    final controller = AnimationController(
      duration: duration,
      vsync: this,
    );
    _centerAnimationController = controller;
    final animation = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );

    controller.addListener(() {
      final progress = animation.value;
      _mapController.moveAndRotate(
        LatLng(
          latTween.evaluate(animation),
          lonTween.evaluate(animation),
        ),
        zoomTween.evaluate(animation),
        rotationStart + rotationDelta * progress,
      );
    });
    controller.addStatusListener((status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      if (status == AnimationStatus.completed && mounted) {
        // Normalize shortest-path rotations such as 350° -> 360° to 0°.
        _mapController.moveAndRotate(targetCenter, targetZoom, targetRotation);
      }
      if (identical(_centerAnimationController, controller)) {
        _centerAnimationController = null;
      }
      controller.dispose();
    });
    controller.forward();
  }

  void _centerOnUser(GeoPoint location) {
    final targetCenter = _clampToTashkent(
      LatLng(location.latitude, location.longitude),
    );
    _centerBelowPills(targetCenter, 15.5);
  }

  /// Height of the chrome floating over the top of the map: the status bar,
  /// the margin and the row of layer pills.
  double _topOverlayHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + AppSpacing.md + _layerPillsHeight;

  /// Moves the map so that [point] stands in the middle of the free part of
  /// the map, under the layer pills, rather than in the middle of the screen.
  void _centerBelowPills(LatLng point, double zoom) => _centerOnLocation(
        cameraCenterBelowOverlay(point, zoom, _topOverlayHeight(context)),
        zoom,
      );

  void _setLayers(Set<_MapLayer> layers) {
    final previous = ref.read(_mapLayersProvider);
    ref.read(_mapLayersProvider.notifier).state = layers;
    if (_currentCamera != null &&
        _dynamicFilterKey(previous) != _dynamicFilterKey(layers)) {
      _onCameraChanged(_currentCamera!, false, force: true);
    }
  }

  Future<void> _openLayerFilterSheet(AppStrings strings) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: AppWidths.compact),
      builder: (sheetContext) {
        return Consumer(builder: (context, sheetRef, _) {
          final selected = sheetRef.watch(_mapLayersProvider);
          final colors = Theme.of(context).colorScheme;
          return SafeArea(
            child: ConstrainedBox(
              key: const ValueKey('map-layer-sheet'),
              constraints: BoxConstraints(
                maxWidth: AppWidths.compact,
                maxHeight: MediaQuery.sizeOf(context).height * 0.8,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screen, 0, AppSpacing.screen, AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: Text(strings.filters,
                                style: Theme.of(context).textTheme.titleLarge)),
                        TextButton(
                          onPressed: () => _setLayers(
                            selected.length == _MapLayer.values.length
                                ? <_MapLayer>{}
                                : _MapLayer.values.toSet(),
                          ),
                          child: Text(selected.length == _MapLayer.values.length
                              ? strings.mapHideAll
                              : strings.mapShowAll),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (final group in [
                      (strings.mapAnimals, _MapLayer.values.take(3)),
                      (strings.mapPlaces, _MapLayer.values.skip(3)),
                    ]) ...[
                      Text(group.$1,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: colors.onSurfaceVariant)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final layer in group.$2)
                          FilterChip(
                            key: ValueKey('layer:${layer.name}'),
                            // Places show the marker's tile, so the sheet
                            // is also the map's legend.
                            avatar: layer.placeCategory != null
                                ? PlaceTile(
                                    icon: layer.icon, size: 18, ring: 0)
                                : Icon(layer.icon,
                                    size: 18,
                                    color: selected.contains(layer)
                                        ? colors.onPrimary
                                        : colors.onSurface),
                            label: Text(_layerLabel(layer, strings)),
                            selected: selected.contains(layer),
                            onSelected: (value) {
                              final next = {...selected};
                              value ? next.add(layer) : next.remove(layer);
                              _setLayers(next);
                            },
                          ),
                      ]),
                      const SizedBox(height: 16),
                    ],
                    const Divider(),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_refreshMap());
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        label: Text(strings.refresh),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
  }

  Future<void> _refreshMap() async {
    if (_refreshingMap.value) {
      return;
    }
    _mapError.value = null;
    unawaited(_placesController.refresh().catchError((Object error) {
      if (mounted) _mapError.value = error;
    }));
    final camera = _currentCamera;
    if (camera != null) {
      _onCameraChanged(camera, false, force: true);
    }
  }

  Future<void> _requestAndCenterOnUser() async {
    if (_requestingLocation) return;
    final known = ref.read(_mapSearchLocationProvider);
    if (known != null) {
      if (_isInsideTashkent(known)) {
        _centerOnUser(known);
      } else {
        _centerBelowPills(
          LatLng(LocationService.fallbackLocation.latitude,
              LocationService.fallbackLocation.longitude),
          13.6,
        );
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ref.read(appStringsProvider).locationOutsideMap)));
      }
      return;
    }
    setState(() => _requestingLocation = true);
    final service = ref.read(locationServiceProvider);
    final result = await service.locate();
    if (!mounted) {
      return;
    }
    setState(() => _requestingLocation = false);
    final location = result.point;
    if (location == null) {
      // QA P5: "could not determine" read like a GPS fault after a refused permission, and a
      // second refusal did nothing at all.
      await explainLocationFailure(
        context,
        strings: ref.read(appStringsProvider),
        failure: result.failure!,
        service: service,
      );
      return;
    }
    ref.read(_mapSearchLocationProvider.notifier).state = location;
    if (_isInsideTashkent(location)) {
      _centerOnUser(location);
    } else {
      _centerBelowPills(
        LatLng(
          LocationService.fallbackLocation.latitude,
          LocationService.fallbackLocation.longitude,
        ),
        13.6,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(ref.read(appStringsProvider).locationOutsideMap)),
      );
    }
  }

  Future<void> _openLatestCatPost(CatSummary cat) async {
    try {
      final page = await ref.read(mushukistanApiProvider).listCatPosts(
            cat.id,
            limit: 1,
            sort: 'latest',
            // Signed-in users send their token so marker taps count against their own
            // rate-limit bucket, not the per-IP anonymous one (load audit FIX-7).
            includeViewerContext: true,
          );
      if (!mounted) {
        return;
      }
      if (page.items.isEmpty) {
        final strings = ref.read(appStringsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.noPublicPostFoundForCat)),
        );
        return;
      }
      context.push('/posts/${page.items.first.id}');
    } catch (error) {
      if (!mounted) {
        return;
      }
      final strings = ref.read(appStringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.couldNotOpenPost(error))),
      );
    }
  }

  void _zoomIntoCluster(LatLng point) {
    final camera = _currentCamera;
    if (!_mapReady || camera == null) {
      return;
    }
    _centerBelowPills(point, math.min(camera.zoom + 2, 16));
  }

  /// Selects the marker at [point] and opens its preview. [openSheet] reports the preview's
  /// height, and the map then moves so that the marker is not under it.
  void _selectMarker(
    String key,
    LatLng point,
    Future<void> Function(ValueChanged<double> onSheetHeight) openSheet, {
    bool place = false,
  }) {
    _markerSelection.select(key);
    unawaited(openSheet(
      (height) => _revealMarker(key, point, height, place: place),
    ).whenComplete(() {
      if (mounted) {
        _markerSelection.clearIfSelected(key);
      }
    }));
  }

  /// Moves the map just enough for the selected marker at [point] to stand in the free part
  /// of the map: under the layer pills and above its preview, which is [sheetHeight] tall.
  /// A marker that is already there does not move.
  void _revealMarker(
    String key,
    LatLng point,
    double sheetHeight, {
    required bool place,
  }) {
    if (!mounted || !_mapReady || !_markerSelection.isSelected(key)) return;
    final camera = _mapController.camera;
    final size = camera.nonRotatedSize;
    const gap = AppSpacing.md;
    // How far the selected graphic reaches from its point: a photo pin stands on the point
    // with its stem, a place is a dot around it.
    final above = place ? PlaceTile.selectedReach : PhotoPin.selectedReach;
    final below = place ? PlaceTile.selectedReach : 0.0;
    final side = math.min(PhotoPin.selectedSize / 2 + gap, size.width / 2);
    final top = MediaQuery.paddingOf(context).top +
        AppSpacing.md +
        _layerPillsHeight +
        gap +
        above;
    final bottom = size.height - sheetHeight - gap - below;
    final current = camera.latLngToScreenOffset(point);
    final target = Offset(
      current.dx.clamp(side, size.width - side),
      // Too little room for both (a short window): rather over the preview's
      // edge than under the preview.
      bottom >= top
          ? current.dy.clamp(top, bottom)
          : math.max(bottom, top - _layerPillsHeight - gap),
    );
    final shift = target - current;
    if (shift.distance < 1) return;
    _centerOnLocation(
      // The point that has to come to the middle for the marker to move by [shift].
      camera.screenOffsetToLatLng(size.center(Offset.zero) - shift),
      camera.zoom,
      targetRotation: camera.rotation,
      duration: AppMotion.of(context, const Duration(milliseconds: 300)),
    );
  }

  List<MapMarkerGroup> _placeGroups(
      BuildContext context, Set<_MapLayer> layers, AppStrings strings) {
    final filter = _MapLayer.values
        .where((layer) => layers.contains(layer) && layer.placeCategory != null)
        .map((layer) => layer.name)
        .join(',');
    if (_cachedPlaceGroups != null &&
        identical(_cachedPlaceSource, _places) &&
        _cachedPlaceFilter == filter &&
        identical(_cachedPlaceStrings, strings)) {
      return _cachedPlaceGroups!;
    }
    final byCategory = <String, List<MapMarkerSpec>>{};
    final selectedMarkers = <String, Marker>{};
    for (final place in _places) {
      if (!_isPlaceCategoryVisible(layers, place.category)) continue;
      final key = 'place:${place.id}';
      final point = LatLng(place.location.latitude, place.location.longitude);
      final kind = _placeClusterKind(place.category);
      final label = mapPlaceMarkerLabel(place.name, place.category, strings);
      void onTap() => _selectMarker(
          key,
          point,
          place: true,
          (onSheetHeight) => _showPlaceSheet(
                context,
                place,
                strings,
                ref.read(mushukistanApiProvider),
                onSheetHeight: onSheetHeight,
              ));
      byCategory.putIfAbsent(place.category, () => []).add(MapMarkerSpec(
            id: place.id,
            point: point,
            // Selected, the place is drawn by the selected-place layer above
            // every other pin; here it leaves an empty box that takes no taps
            // and has no semantics, so the place is named and tapped once.
            child: ValueListenableBuilder<bool>(
              valueListenable: _markerSelection.listenableFor(key),
              builder: (context, selected, _) => selected
                  ? const SizedBox.shrink()
                  : MapMarkerVisual(kind: kind, label: label, onTap: onTap),
            ),
          ));
      selectedMarkers[key] = Marker(
        key: ValueKey<String>('selected-marker:${kind.name}:${place.id}'),
        point: point,
        width: 52,
        height: 52,
        child: MapMarkerVisual(
          kind: kind,
          label: label,
          selected: true,
          onTap: onTap,
        ),
      );
    }
    _selectedPlaceMarkers = selectedMarkers;
    _cachedPlaceSource = _places;
    _cachedPlaceFilter = filter;
    _cachedPlaceStrings = strings;
    return _cachedPlaceGroups = [
      for (final entry in byCategory.entries)
        MapMarkerGroup(
          specs: entry.value,
          kind: _placeClusterKind(entry.key),
          label: _placeCategoryLabel(entry.key, strings),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      MapScreen.debugBuildCount++;
      return true;
    }());
    // Back after a long time away: reload the markers of the area on screen, through the same
    // forced viewport load a camera move uses. The map itself does not move.
    listenForStaleResume(ref, () {
      final camera = _currentCamera;
      if (camera != null && _mapReady) {
        _onCameraChanged(camera, false, force: true);
      }
    });
    final selectedLayers = ref.watch(_mapLayersProvider);
    final resolvedLostPetIds = ref.watch(resolvedLostPetIdsProvider);
    final deletedLostPetIds = ref.watch(deletedLostPetIdsProvider);
    final lostPetOverrides = ref.watch(lostPetMutationOverridesProvider);
    final strings = ref.watch(appStringsProvider);
    ref.listen<int>(postMutationRevisionProvider, (previous, next) {
      if (previous != next && _mapReady) {
        _onCameraChanged(_mapController.camera, false, force: true);
      }
    });
    final selectedLocation = ref.watch(_mapSearchLocationProvider);
    final showObservations = selectedLayers.contains(_MapLayer.observations);
    final showNeedsHelp = selectedLayers.contains(_MapLayer.needsHelp);
    // An unsupported deep-link location is ignored rather than clamped to the
    // boundary, so no ring or street-level view ever marks the wrong place.
    final focusLocation = mapSupportedLocation(widget.focusLocation);
    final mapLocation =
        selectedLocation != null && _isInsideTashkent(selectedLocation)
            ? selectedLocation
            : null;
    final center = _clampToTashkent(
      focusLocation != null
          ? LatLng(focusLocation.latitude, focusLocation.longitude)
          : mapLocation != null
              ? LatLng(mapLocation.latitude, mapLocation.longitude)
              : LatLng(
                  LocationService.fallbackLocation.latitude,
                  LocationService.fallbackLocation.longitude,
                ),
    );
    final initialZoom = focusLocation == null ? 13.6 : 16.0;
    final fixedMarkers = <Marker>[
      if (mapLocation != null)
        Marker(
          point: _clampToTashkent(
            LatLng(mapLocation.latitude, mapLocation.longitude),
          ),
          width: 40,
          height: 40,
          child: const _CurrentLocationMarker(),
        ),
      if (focusLocation != null &&
          selectedLayers.contains(_MapLayer.lostPets) &&
          widget.focusLostPetId != null &&
          !resolvedLostPetIds.contains(widget.focusLostPetId) &&
          !deletedLostPetIds.contains(widget.focusLostPetId) &&
          !(lostPetOverrides[widget.focusLostPetId]?.isResolved ?? false) &&
          (_lostPetPage?.items.any((pet) => pet.id == widget.focusLostPetId) ??
              false))
        Marker(
          point: center,
          width: 52,
          height: 52,
          child: IgnorePointer(
            child: _FocusRingMarker(
              key: const ValueKey('focus-lost-pet-marker'),
              color: AppColors.of(context).lost.solid,
            ),
          ),
        ),
      if (focusLocation != null && widget.focusNeedsHelp)
        Marker(
          point: center,
          width: 52,
          height: 52,
          child: IgnorePointer(
            child: _FocusRingMarker(
              key: const ValueKey('focus-needs-help-marker'),
              color: AppColors.of(context).help.solid,
            ),
          ),
        ),
    ];
    final normalCatSpecs = <MapMarkerSpec>[];
    final needsHelpSpecs = <MapMarkerSpec>[];
    for (final cat in _catPage?.items ?? const <CatSummary>[]) {
      final location = cat.canonicalLocation;
      if (location == null) {
        continue;
      }
      final needsHelp = mapMarkerKindForPostKind(cat.latestPostKind) ==
          MapMarkerKind.needsHelp;
      if (needsHelp && !showNeedsHelp || !needsHelp && !showObservations) {
        continue;
      }
      final key = 'cat:${cat.id}';
      final spec = MapMarkerSpec(
        id: cat.id,
        point: LatLng(location.latitude, location.longitude),
        height: MapMarkerVisual.publicationBoxHeight,
        child: ValueListenableBuilder<bool>(
          valueListenable: _markerSelection.listenableFor(key),
          builder: (context, selected, _) => MapMarkerVisual(
            kind: needsHelp
                ? MapMarkerVisualKind.needsHelp
                : MapMarkerVisualKind.observations,
            label: needsHelp ? strings.needsHelp : strings.cats,
            selected: selected,
            photoUrl: cat.previewThumbUrl ?? cat.coverPhotoUrl,
            onTap: () => _selectMarker(
                key,
                LatLng(location.latitude, location.longitude),
                (onSheetHeight) => _showCatSheet(
                      context,
                      cat,
                      strings,
                      ref.read(mushukistanApiProvider),
                      onSheetHeight: onSheetHeight,
                      onOpenPost: (postId) => postId == null
                          ? unawaited(_openLatestCatPost(cat))
                          : context.push('/posts/$postId'),
                    )),
          ),
        ),
      );
      (needsHelp ? needsHelpSpecs : normalCatSpecs).add(spec);
    }

    final lostPetSpecs = <MapMarkerSpec>[];
    if (selectedLayers.contains(_MapLayer.lostPets)) {
      for (final lostPet in _lostPetPage?.items ?? const <LostPetMapData>[]) {
        if (resolvedLostPetIds.contains(lostPet.id) ||
            deletedLostPetIds.contains(lostPet.id)) {
          continue;
        }
        final override = lostPetOverrides[lostPet.id];
        final visiblePet = override == null || override.lastSeenLocation == null
            ? lostPet
            : LostPetMapData(
                id: override.id,
                petName: override.petName,
                lastSeenLocation: override.lastSeenLocation!,
                createdAt: lostPet.createdAt,
                isResolved: override.isResolved,
                thumbUrl: override.thumbUrl ?? lostPet.thumbUrl,
              );
        if (visiblePet.isResolved) continue;
        lostPetSpecs.add(
          MapMarkerSpec(
            id: visiblePet.id,
            height: MapMarkerVisual.publicationBoxHeight,
            point: LatLng(
              visiblePet.lastSeenLocation.latitude,
              visiblePet.lastSeenLocation.longitude,
            ),
            child: ValueListenableBuilder<bool>(
              valueListenable:
                  _markerSelection.listenableFor('pet:${visiblePet.id}'),
              builder: (context, selected, _) => MapMarkerVisual(
                kind: MapMarkerVisualKind.lostPets,
                label: strings.lostPets,
                selected: selected,
                photoUrl: visiblePet.thumbUrl,
                onTap: () => _selectMarker(
                    'pet:${visiblePet.id}',
                    LatLng(
                      visiblePet.lastSeenLocation.latitude,
                      visiblePet.lastSeenLocation.longitude,
                    ),
                    (onSheetHeight) => _showLostPetSheet(
                          context,
                          visiblePet,
                          strings,
                          ref.read(mushukistanApiProvider),
                          onSheetHeight: onSheetHeight,
                        )),
              ),
            ),
          ),
        );
      }
    }

    final dynamicGroups = <MapMarkerGroup>[
      MapMarkerGroup(
          specs: normalCatSpecs,
          kind: MapMarkerVisualKind.observations,
          label: strings.cats),
      MapMarkerGroup(
          specs: needsHelpSpecs,
          kind: MapMarkerVisualKind.needsHelp,
          label: strings.needsHelp),
      MapMarkerGroup(
          specs: lostPetSpecs,
          kind: MapMarkerVisualKind.lostPets,
          label: strings.lostPets),
    ];
    final placeGroups = _placeGroups(context, selectedLayers, strings);
    final activeSelectionKeys = <String>{
      for (final spec in normalCatSpecs) 'cat:${spec.id}',
      for (final spec in needsHelpSpecs) 'cat:${spec.id}',
      for (final spec in lostPetSpecs) 'pet:${spec.id}',
      for (final group in placeGroups)
        for (final spec in group.specs) 'place:${spec.id}',
    };
    final pruneGeneration = ++_selectionPruneGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pruneGeneration == _selectionPruneGeneration) {
        _markerSelection.retainKeys(activeSelectionKeys);
      }
    });

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              // The focus (or the city) opens in the middle of the free part
              // of the map, so nothing it shows starts under the pills.
              initialCenter: cameraCenterBelowOverlay(
                center,
                initialZoom,
                _topOverlayHeight(context),
              ),
              initialZoom: initialZoom,
              cameraConstraint:
                  CameraConstraint.contain(bounds: tashkentMapBounds),
              minZoom: 12.5,
              maxZoom: 18,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onMapReady: _onMapReady,
              onPositionChanged: _onCameraChanged,
            ),
            children: [
              // Dimmed in the dark theme; the pins above are not filtered.
              ThemedMapTiles(tiles: _tileLayer),
              MarkerLayer(
                key: const ValueKey('fixed-marker-layer'),
                markers: fixedMarkers,
              ),
              MapClusteredMarkerLayer(
                key: const ValueKey('dynamic-cluster-layer'),
                layerKey: 'dynamic-marker-layer',
                groups: dynamicGroups,
                onClusterTap: _zoomIntoCluster,
                revision: (
                  _catPage,
                  _lostPetPage,
                  _dynamicFilterKey(selectedLayers),
                  resolvedLostPetIds,
                  deletedLostPetIds,
                  lostPetOverrides,
                  strings,
                ),
              ),
              MapClusteredMarkerLayer(
                key: const ValueKey('place-cluster-layer'),
                layerKey: 'place-marker-layer',
                groups: placeGroups,
                onClusterTap: _zoomIntoCluster,
              ),
              // The selected place above its neighbours and the cats: at most
              // one marker, rebuilt only when the selection changes.
              ValueListenableBuilder<String?>(
                valueListenable: _markerSelection.selectedKey,
                builder: (context, key, _) {
                  final marker = _selectedPlaceMarkers[key];
                  return MarkerLayer(
                    key: const ValueKey('selected-place-marker-layer'),
                    markers: [if (marker != null) marker],
                  );
                },
              ),
              const OsmAttribution(),
            ],
          ),
          // QA P18: the status bar text sat on the map with no background.
          // The same scrim runs on under the layer pills and fades out below
          // them, so a pin that slides under the pills reads as under a bar,
          // not as one of the pills.
          Positioned(
            key: const ValueKey('map-status-bar-scrim'),
            top: 0,
            left: 0,
            right: 0,
            height: _topScrimHeight(context),
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: _topScrimGradient(context),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: AppSpacing.screen,
            top: AppSpacing.md,
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  Expanded(
                    // The row fades out before the round button while there are
                    // more pills, so a pill cut by the edge reads as "scroll for
                    // more"; the last pill scrolls clear of the fade. Taps are not
                    // affected.
                    child: EdgeFade(
                      key: const ValueKey('map-layer-pills-fade'),
                      width: _layerPillsFade,
                      child: SingleChildScrollView(
                      key: const ValueKey('map-layer-pills'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(
                        left: AppSpacing.screen,
                        right: _layerPillsFade,
                      ),
                      child: Row(
                        children: [
                          for (final layer in _MapLayer.values.take(3)) ...[
                            MapLayerPill(
                              key: ValueKey('map-layer-pill:${layer.name}'),
                              label: _layerLabel(layer, strings),
                              selected: selectedLayers.contains(layer),
                              dotColor: _layerDotColor(layer, context),
                              icon: layer == _MapLayer.observations
                                  ? Icons.pets
                                  : null,
                              onChanged: (value) => _setLayers(value
                                  ? {...selectedLayers, layer}
                                  : selectedLayers.difference({layer})),
                            ),
                            const SizedBox(width: 6),
                          ],
                          // One switch for every kind of place; the filter
                          // sheet still switches them one by one.
                          MapLayerPill(
                            key: const ValueKey('map-layer-pill:places'),
                            label: strings.mapPlaces,
                            selected: selectedLayers
                                .any((layer) => layer.placeCategory != null),
                            dotColor: AppColors.of(context).place,
                            squareDot: true,
                            onChanged: (value) {
                              final places = _MapLayer.values
                                  .where((layer) => layer.placeCategory != null)
                                  .toSet();
                              _setLayers(value
                                  ? selectedLayers.union(places)
                                  : selectedLayers.difference(places));
                            },
                          ),
                        ],
                      ),
                    ),
                    ),
                  ),
                  // A clear gap: the fading pill never meets the round button.
                  const SizedBox(width: AppSpacing.md),
                  ValueListenableBuilder<bool>(
                    valueListenable: _refreshingMap,
                    builder: (context, refreshing, _) => MapLayersControl(
                      key: const ValueKey('map-layers-button'),
                      label: strings.filters,
                      selectedCount: selectedLayers.length,
                      totalCount: _MapLayer.values.length,
                      loading: refreshing,
                      onPressed: () => _openLayerFilterSheet(strings),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<Object?>(
            valueListenable: _mapError,
            builder: (context, error, _) => error == null
                ? const SizedBox.shrink()
                : Positioned(
                    left: AppSpacing.screen,
                    right: AppSpacing.screen,
                    top: 68,
                    child: SafeArea(
                      bottom: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(maxWidth: AppWidths.compact),
                          child: _MapLoadError(
                            error: error,
                            message: strings.loadFailed(error),
                            retryLabel: strings.retry,
                            busyLabel: strings.busyRetryingIn,
                            onRetry: _refreshMap,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          Positioned(
            right: AppSpacing.screen,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: MapLocationControl(
                label: strings.centerOnUser,
                active: mapLocation != null,
                busy: _requestingLocation,
                onPressed: _requestAndCenterOnUser,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The status bar, the layer pills and a fade below them.
  static double _topScrimHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top +
      AppSpacing.md +
      _layerPillsHeight +
      _topScrimFade;

  static LinearGradient _topScrimGradient(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final height = _topScrimHeight(context);
    final statusBar = MediaQuery.paddingOf(context).top;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        surface.withValues(alpha: 0.85),
        surface.withValues(alpha: 0.85),
        surface.withValues(alpha: 0.6),
        surface.withValues(alpha: 0),
      ],
      stops: [
        0,
        statusBar / height,
        (statusBar + AppSpacing.md + _layerPillsHeight / 2) / height,
        1,
      ],
    );
  }

  @override
  void dispose() {
    _viewportScheduler.dispose();
    _placesController.removeListener(_onPlacesChanged);
    _markerSelection.dispose();
    _mapError.dispose();
    _refreshingMap.dispose();
    _centerAnimationController?.dispose();
    _mapController.dispose();
    super.dispose();
  }
}

bool _isPlaceCategoryVisible(Set<_MapLayer> layers, String category) {
  final selected =
      layers.map((layer) => layer.placeCategory).whereType<String>().toSet();
  return isMapPlaceCategoryVisible(selected, category);
}

bool _placeSupportsRoute(String category) {
  return mapPlaceSupportsRoute(category);
}

MapMarkerVisualKind _placeClusterKind(String category) {
  return mapPlaceMarkerKind(category);
}

Future<void> _launchPlaceUri(Uri? uri) async {
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Uri? _webUri(String value) {
  final trimmed = value.trim();
  final parsed = Uri.tryParse(
      trimmed.startsWith('http://') || trimmed.startsWith('https://')
          ? trimmed
          : 'https://$trimmed');
  if (parsed == null ||
      (parsed.scheme != 'http' && parsed.scheme != 'https') ||
      parsed.host.isEmpty) {
    return null;
  }
  return parsed;
}

Uri? _telegramUri(String value) {
  final trimmed = value.trim();
  if (trimmed.startsWith('@')) {
    final username = trimmed.substring(1);
    if (!RegExp(r'^[a-zA-Z0-9_]{5,32}$').hasMatch(username)) return null;
    return Uri.https('t.me', '/$username');
  }
  return _webUri(trimmed);
}

/// The card of a cat marker: a preview of the cat's newest public post.
///
/// The marker knows the cat's name, cover photo and last-seen date, so those
/// show at once; the post's text, author and counts appear when it has loaded.
/// [onOpenPost] receives the loaded post's id, or null if it is not known yet.
Future<void> _showCatSheet(
  BuildContext context,
  CatSummary cat,
  AppStrings strings,
  MushukistanApi api, {
  required void Function(String? postId) onOpenPost,
  required ValueChanged<double> onSheetHeight,
}) {
  final markerKind = mapMarkerKindForPostKind(cat.latestPostKind);
  final needsHelp = markerKind == MapMarkerKind.needsHelp;
  final name = cat.name?.trim();
  final named = name != null && name.isNotEmpty;
  final latestPost = api
      .listCatPosts(
        cat.id,
        limit: 1,
        sort: 'latest',
        includeViewerContext: true, // own rate-limit bucket (FIX-7)
      )
      .then<PostSummary?>(
        (page) => page.items.isEmpty ? null : page.items.first,
        onError: (Object _) => null,
      );
  return showModalBottomSheet<void>(
    context: context,
    // A card floating over the map, which stays in view behind it.
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: AppWidths.compact),
    builder: (sheetContext) {
      final dates = MaterialLocalizations.of(sheetContext);
      return FutureBuilder<PostSummary?>(
        future: latestPost,
        builder: (sheetContext, snapshot) {
          final post = snapshot.data;
          final seenAt = cat.lastSeenAt ?? post?.createdAt;
          return _MarkerPostSheet(
            onHeight: onSheetHeight,
            child: MapPostPreview(
              data: MapPostPreviewData(
                title: named
                    ? name
                    : needsHelp
                        ? strings.needsHelp
                        : strings.catObservation,
                // Without a name the title already says what kind of post it is.
                statusLabel: named && needsHelp ? strings.needsHelp : null,
                status: needsHelp ? AppStatus.help : null,
                dateLine: seenAt == null
                    ? null
                    : '${strings.lastSeen}: '
                        '${dates.formatShortDate(seenAt.toLocal())}',
                // The post's own photo once it is known; the cat's cover
                // photo until then, or if the post cannot be loaded.
                photoUrl: post?.thumbUrl ??
                    post?.photoUrl ??
                    cat.previewThumbUrl ??
                    cat.coverPhotoUrl,
                description: post?.description,
                authorName: post?.author?.name,
                likeCount: post?.likeCount,
                commentCount: post?.commentCount,
                viewCount: post == null
                    ? null
                    : _LiveViews(
                        collection: PostViewCollection.observation,
                        id: post.id,
                        loaded: post.viewCount,
                      ),
              ),
              fallbackIcon: mapMarkerIconForKind(markerKind),
              openLabel: strings.openPost,
              likesLabel: strings.likes,
              commentsLabel: strings.comments,
              viewsLabel: strings.views,
              onOpen: () {
                Navigator.of(sheetContext).pop();
                onOpenPost(post?.id);
              },
            ),
          );
        },
      );
    },
  );
}

/// A post's view count, kept current with views recorded in this session,
/// the way Feed cards and post pages show it.
class _LiveViews extends ConsumerWidget {
  const _LiveViews({
    required this.collection,
    required this.id,
    required this.loaded,
  });

  final String collection;
  final String id;
  final int loaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Text('${liveViewCount(ref, collection, id, loaded)}');
}

/// Padding and growth animation shared by the marker post cards.
class _MarkerPostSheet extends StatelessWidget {
  const _MarkerPostSheet({required this.child, required this.onHeight});

  final Widget child;

  /// The height the card takes from the bottom of the map, margins included.
  final ValueChanged<double> onHeight;

  @override
  Widget build(BuildContext context) {
    return MapSheetHeightReporter(
      onHeight: onHeight,
      child: SafeArea(
        child: SingleChildScrollView(
          // Room for the card's shadow inside the scroll view's clip.
          padding: const EdgeInsets.all(AppSpacing.md),
          // The card grows a little when the post's text and counts arrive.
          child: AnimatedSize(
            duration: AppMotion.of(context, const Duration(milliseconds: 180)),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: child,
          ),
        ),
      ),
    );
  }
}

Future<void> _showPlaceSheet(
  BuildContext context,
  PlaceSummary place,
  AppStrings strings,
  MushukistanApi api, {
  required ValueChanged<double> onSheetHeight,
}) {
  final markerPlace = place;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: AppWidths.compact),
    builder: (sheetContext) {
      return MapSheetHeightReporter(
        // The sheet's drag handle sits above this content.
        onHeight: (height) => onSheetHeight(height + _sheetDragHandleHeight),
        child: FutureBuilder<PlaceSummary>(
        future: api.getPlace(markerPlace.id),
        initialData: markerPlace,
        builder: (sheetContext, snapshot) {
          final place = snapshot.data ?? markerPlace;
          final publicPhone = publicPhoneUri(place.phone) != null
              ? place.phone
              : publicPhoneUri(place.phone2) != null
                  ? place.phone2
                  : null;
          final theme = Theme.of(sheetContext);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screen, 0, AppSpacing.screen, AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _PlaceBadge(category: place.category),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            place.name,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final category in place.categories)
                          _PlaceCategoryChip(
                            label: _placeCategoryLabel(category, strings),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    MarkerDetailActions(
                      strings: strings,
                      destination: place.location,
                      publicPhone: publicPhone,
                      showRoute: _placeSupportsRoute(place.category),
                    ),
                    if (place.address != null) ...[
                      const SizedBox(height: 12),
                      _PlaceDetailRow(
                        icon: Icons.place_outlined,
                        text: place.address!,
                      ),
                    ],
                    if (place.openingHours != null) ...[
                      const SizedBox(height: 8),
                      _PlaceDetailRow(
                        icon: Icons.schedule_outlined,
                        text: place.openingHours!,
                      ),
                    ],
                    if (place.daysOff != null) ...[
                      const SizedBox(height: 8),
                      _PlaceDetailRow(
                        icon: Icons.event_busy_outlined,
                        text: place.daysOff!,
                      ),
                    ],
                    if (place.phone != null ||
                        place.phone2 != null ||
                        place.website != null ||
                        place.instagram != null ||
                        place.telegram != null ||
                        place.description != null) ...[
                      const SizedBox(height: 8),
                      ExpansionTile(
                        title: Text(strings.mapMoreDetails),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: EdgeInsets.zero,
                        children: [
                          if (place.phone != null &&
                              publicPhoneUri(place.phone) != null) ...[
                            _PlaceDetailRow(
                              icon: Icons.phone_outlined,
                              text: place.phone!,
                              onTap: () => unawaited(launchPublicPhone(
                                  sheetContext,
                                  phone: place.phone!,
                                  strings: strings)),
                            ),
                          ],
                          if (place.phone2 != null &&
                              publicPhoneUri(place.phone2) != null) ...[
                            _PlaceDetailRow(
                              icon: Icons.phone_outlined,
                              text: place.phone2!,
                              onTap: () => unawaited(launchPublicPhone(
                                  sheetContext,
                                  phone: place.phone2!,
                                  strings: strings)),
                            ),
                          ],
                          if (place.website != null) ...[
                            const SizedBox(height: 8),
                            _PlaceDetailRow(
                              icon: Icons.language_outlined,
                              text: place.website!,
                              onTap: () => unawaited(
                                _launchPlaceUri(_webUri(place.website!)),
                              ),
                            ),
                          ],
                          if (place.instagram != null) ...[
                            const SizedBox(height: 8),
                            _PlaceDetailRow(
                              icon: Icons.camera_alt_outlined,
                              text: place.instagram!,
                              onTap: () => unawaited(
                                _launchPlaceUri(_webUri(place.instagram!)),
                              ),
                            ),
                          ],
                          if (place.telegram != null) ...[
                            const SizedBox(height: 8),
                            _PlaceDetailRow(
                              icon: Icons.send_outlined,
                              text: place.telegram!,
                              onTap: () => unawaited(
                                _launchPlaceUri(_telegramUri(place.telegram!)),
                              ),
                            ),
                          ],
                          if (place.description != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              place.description!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: AppColors.of(sheetContext).bodyText,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      place.source == 'osm'
                          ? strings.sourceOpenStreetMap
                          : strings.sourceMushukistan,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        ),
      );
    },
  );
}

/// The card of a Lost Pet marker: a preview of that post. The marker knows
/// the pet's name and date; photo, text, author and counts load with the post.
Future<void> _showLostPetSheet(
  BuildContext context,
  LostPetMapData lostPet,
  AppStrings strings,
  MushukistanApi api, {
  required ValueChanged<double> onSheetHeight,
}) {
  final details = api
      .getLostPet(lostPet.id)
      .then<LostPetData?>((post) => post, onError: (Object _) => null);
  return showModalBottomSheet<void>(
    context: context,
    // A card floating over the map, which stays in view behind it.
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: AppWidths.compact),
    builder: (sheetContext) {
      final dates = MaterialLocalizations.of(sheetContext);
      return FutureBuilder<LostPetData?>(
        future: details,
        builder: (sheetContext, snapshot) {
          final post = snapshot.data;
          return _MarkerPostSheet(
            onHeight: onSheetHeight,
            child: MapPostPreview(
              data: MapPostPreviewData(
                title: post?.petName ?? lostPet.petName,
                statusLabel: strings.lostPet,
                status: AppStatus.lost,
                dateLine: '${strings.mapPostedOn} '
                    '${dates.formatShortDate(lostPet.createdAt.toLocal())}',
                photoUrl: post?.thumbUrl ?? post?.photoUrl,
                description: post?.additionalInfo,
                authorName: post?.author?.name,
                commentCount: post?.commentCount,
                viewCount: post == null
                    ? null
                    : _LiveViews(
                        collection: PostViewCollection.lostPet,
                        id: post.id,
                        loaded: post.viewCount,
                      ),
              ),
              fallbackIcon: Icons.search_rounded,
              openLabel: strings.openPost,
              likesLabel: strings.likes,
              commentsLabel: strings.comments,
              viewsLabel: strings.views,
              onOpen: () {
                Navigator.of(sheetContext).pop();
                context.push('/lost-pets/${lostPet.id}');
              },
            ),
          );
        },
      );
    },
  );
}

LatLng _clampToTashkent(LatLng point) {
  final latitude = point.latitude.clamp(
    tashkentMapBounds.south,
    tashkentMapBounds.north,
  );
  final longitude = point.longitude.clamp(
    tashkentMapBounds.west,
    tashkentMapBounds.east,
  );
  return LatLng(latitude, longitude);
}

double _shortestRotationDelta(double current, double target) {
  var delta = (target - current) % 360;
  if (delta > 180) {
    delta -= 360;
  } else if (delta < -180) {
    delta += 360;
  }
  return delta;
}

bool _isInsideTashkent(GeoPoint point) =>
    isInsideTashkentMap(point.latitude, point.longitude);

class _CurrentLocationMarker extends StatelessWidget {
  const _CurrentLocationMarker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            shape: BoxShape.circle,
          ),
          child: const SizedBox(width: 14, height: 14),
        ),
      ),
    );
  }
}

/// Soft ring around a deep-linked location (Lost Pet or Cat needs help).
class _FocusRingMarker extends StatelessWidget {
  const _FocusRingMarker({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 47,
        height: 47,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}

String _layerLabel(_MapLayer layer, AppStrings strings) {
  return switch (layer) {
    _MapLayer.observations => strings.cats,
    _MapLayer.needsHelp => strings.needsHelp,
    _MapLayer.lostPets => strings.lostPets,
    _MapLayer.vets => strings.vets,
    _MapLayer.vetPharmacies => strings.vetPharmacies,
    _MapLayer.shops => strings.shops,
    _MapLayer.shelters => strings.shelters,
  };
}

/// The status dot of a layer switch; ordinary cats have none.
Color? _layerDotColor(_MapLayer layer, BuildContext context) {
  final colors = AppColors.of(context);
  return switch (layer) {
    _MapLayer.needsHelp => colors.help.solid,
    _MapLayer.lostPets => colors.lost.solid,
    _MapLayer.observations => null,
    _ => colors.place,
  };
}

String _placeCategoryLabel(String category, AppStrings strings) {
  return mapPlaceCategoryLabel(category, strings);
}

class _PlaceBadge extends StatelessWidget {
  const _PlaceBadge({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) {
    // The marker's tile, so the sheet reads as that marker's card.
    return PlaceTile(
      icon: mapVisualIcon(_placeClusterKind(category)),
      size: 40,
    );
  }
}

class _PlaceCategoryChip extends StatelessWidget {
  const _PlaceCategoryChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurface,
              ),
        ),
      ),
    );
  }
}

class _PlaceDetailRow extends StatelessWidget {
  const _PlaceDetailRow({
    required this.icon,
    required this.text,
    this.onTap,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
    if (onTap == null) {
      return row;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.photo),
      child: row,
    );
  }
}

class _MapLoadError extends StatelessWidget {
  const _MapLoadError({
    required this.error,
    required this.message,
    required this.retryLabel,
    required this.busyLabel,
    required this.onRetry,
  });

  final Object? error;
  final String message;
  final String retryLabel;
  final String Function(int seconds) busyLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: AppColors.of(context).floatingShadow,
      ),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Padding(
          padding:
              const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.sm),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded,
                  size: 20, color: theme.colorScheme.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurface)),
              ),
              // Busy (429/503): counts down and retries by itself (load audit FIX-7).
              BusyRetryAction(
                error: error,
                onRetry: onRetry,
                retryLabel: retryLabel,
                busyLabel: busyLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
