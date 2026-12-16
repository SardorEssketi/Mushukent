import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/location/location_failure_dialog.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/osm_attribution.dart';
import '../../../map/application/map_tiles.dart';
import '../../../map/presentation/widgets/map_marker_visual.dart';
import '../../../map/presentation/widgets/themed_map_tiles.dart';
import '../../application/add_observation_controller.dart';

/// Opens the map picker over the current page and returns the chosen point, or null when the
/// user goes back. Used by post editing (UX-12), which keeps its own form state.
Future<GeoPoint?> pickLocationOnMap(
  BuildContext context, {
  GeoPoint? initial,
  bool needsHelp = false,
}) {
  return Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
    builder: (_) => AddObservationLocationScreen.forResult(
      initial: initial,
      needsHelp: needsHelp,
    ),
  ));
}

class AddObservationLocationScreen extends ConsumerStatefulWidget {
  const AddObservationLocationScreen({super.key})
      : returnsResult = false,
        initial = null,
        needsHelp = false;

  /// The picker for a form other than the new Cat post: it starts at [initial] and returns the
  /// chosen point with `Navigator.pop` instead of writing to the new-post draft.
  const AddObservationLocationScreen.forResult({
    super.key,
    this.initial,
    this.needsHelp = false,
  }) : returnsResult = true;

  final bool returnsResult;
  final GeoPoint? initial;

  /// With [returnsResult]: the post is a Cat needs help one, so the pin is amber. The new-post
  /// picker reads the kind from its draft instead.
  final bool needsHelp;

  @override
  ConsumerState<AddObservationLocationScreen> createState() =>
      _AddObservationLocationScreenState();
}

class _AddObservationLocationScreenState
    extends ConsumerState<AddObservationLocationScreen> {
  final MapController _mapController = MapController();
  late final TileLayer _tileLayer = buildMapTileLayer();
  LatLng? _selectedPoint;
  bool _resolvingCurrentLocation = false;

  @override
  void initState() {
    super.initState();
    final location = widget.returnsResult
        ? widget.initial
        : ref.read(addObservationControllerProvider).location;
    if (location != null) {
      _selectedPoint = LatLng(location.latitude, location.longitude);
    }
  }

  Future<void> _useCurrentLocation() async {
    if (_resolvingCurrentLocation) {
      return;
    }
    if (!await _confirmCurrentLocationUse() || !mounted) {
      return;
    }
    setState(() {
      _resolvingCurrentLocation = true;
    });
    try {
      final service = ref.read(locationServiceProvider);
      final result = await service.locate();
      final location = result.point;
      if (location == null) {
        // QA P5: this is the map picker already, so only the reason and the settings.
        if (mounted) {
          await explainLocationFailure(
            context,
            strings: ref.read(appStringsProvider),
            failure: result.failure!,
            service: service,
          );
        }
        return;
      }
      if (widget.returnsResult) {
        if (mounted) Navigator.of(context).pop(location);
        return;
      }
      ref.read(addObservationControllerProvider.notifier).setLocation(location);
      if (mounted) {
        _returnToForm();
      }
    } finally {
      if (mounted) {
        setState(() {
          _resolvingCurrentLocation = false;
        });
      }
    }
  }

  void _useSelectedLocation() {
    final selectedPoint = _selectedPoint;
    if (selectedPoint == null) {
      return;
    }
    final point = GeoPoint(
      latitude: selectedPoint.latitude,
      longitude: selectedPoint.longitude,
    );
    if (widget.returnsResult) {
      Navigator.of(context).pop(point);
      return;
    }
    ref.read(addObservationControllerProvider.notifier).setLocation(point);
    _returnToForm();
  }

  void _returnToForm() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/add/details');
    }
  }

  Future<bool> _confirmCurrentLocationUse() async {
    final strings = ref.read(appStringsProvider);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.useCurrentLocationTitle),
        content: Text(strings.useCurrentLocationMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.continueAction),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final needsHelp = widget.returnsResult
        ? widget.needsHelp
        : ref.watch(addObservationControllerProvider
            .select((state) => state.kind == 'needs_help'));
    return Scaffold(
      appBar: AppBar(
        // Opened by its address, Back leads to the form this step belongs to.
        leading: const AppBackButton(fallbackLocation: '/add/details'),
        title: Text(strings.chooseOnMap),
      ),
      body: AppContentWidth(
        maxWidth: AppWidths.readable,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.screen, AppSpacing.lg,
              AppSpacing.screen, AppSpacing.xl),
          children: [
            Text(strings.chooseOnMap,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.tapMapForLocation,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _LocationPickerMap(
              mapController: _mapController,
              tileLayer: _tileLayer,
              selectedPoint: _selectedPoint,
              pinKind: needsHelp
                  ? MapMarkerVisualKind.needsHelp
                  : MapMarkerVisualKind.observations,
              onTap: (point) {
                setState(() {
                  _selectedPoint = point;
                });
              },
              // The control floats over the map, paper white with the map shadow.
              overlay: _FloatingMapAction(
                label: strings.useMyCurrentLocation,
                busy: _resolvingCurrentLocation,
                onPressed:
                    _resolvingCurrentLocation ? null : _useCurrentLocation,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: _selectedPoint == null ? null : _useSelectedLocation,
              icon: const Icon(Icons.check_rounded),
              label: Text(strings.useThisLocation),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationPickerMap extends StatelessWidget {
  const _LocationPickerMap({
    required this.mapController,
    required this.tileLayer,
    required this.selectedPoint,
    required this.pinKind,
    required this.onTap,
    required this.overlay,
  });

  final MapController mapController;

  /// The floating control in the top corner of the map.
  final Widget overlay;

  /// Kept by the screen's state so taps (rebuilds) never reload the tiles.
  final TileLayer tileLayer;
  final LatLng? selectedPoint;

  /// The pin of the chosen point: a cat pin, or the amber needs-help one.
  final MapMarkerVisualKind pinKind;
  final ValueChanged<LatLng> onTap;

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[
      if (selectedPoint != null)
        mapChosenPointMarker(selectedPoint!, pinKind),
    ];

    return SizedBox(
      height: 360,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Stack(
          children: [
            FlutterMap(
              mapController: mapController,
              options: MapOptions(
                initialCenter: selectedPoint ?? const LatLng(41.3111, 69.2797),
                initialZoom: selectedPoint == null ? 13.5 : 15.5,
                cameraConstraint: CameraConstraint.contain(
                  bounds: mapPickerBounds,
                ),
                minZoom: 11,
                maxZoom: 18,
                onTap: (_, point) => onTap(point),
              ),
              children: [
                ThemedMapTiles(tiles: tileLayer),
                MarkerLayer(markers: markers),
                const OsmAttribution(),
              ],
            ),
            Positioned(
              top: AppSpacing.md,
              left: AppSpacing.md,
              right: AppSpacing.md,
              child: Align(alignment: Alignment.topRight, child: overlay),
            ),
          ],
        ),
      ),
    );
  }
}

/// A paper-white pill floating over the map ("Use my current location").
class _FloatingMapAction extends StatelessWidget {
  const _FloatingMapAction({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        boxShadow: AppColors.of(context).floatingShadow,
      ),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          enabled: onPressed != null,
          child: InkWell(
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSizes.touch),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: AppSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.my_location_outlined,
                            size: 20, color: scheme.onSurface),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge
                            ?.copyWith(color: scheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
