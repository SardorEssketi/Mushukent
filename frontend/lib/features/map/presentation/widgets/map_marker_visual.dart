import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';

enum MapMarkerVisualKind {
  observations,
  needsHelp,
  lostPets,
  veterinary,
  veterinaryPharmacy,
  petShop,
  shelter,
}

bool _isPlace(MapMarkerVisualKind kind) => switch (kind) {
      MapMarkerVisualKind.veterinary ||
      MapMarkerVisualKind.veterinaryPharmacy ||
      MapMarkerVisualKind.petShop ||
      MapMarkerVisualKind.shelter =>
        true,
      _ => false,
    };

/// The status colour of a publication marker; ordinary cats and places have
/// none.
AppStatus? mapVisualStatus(MapMarkerVisualKind kind) => switch (kind) {
      MapMarkerVisualKind.needsHelp => AppStatus.help,
      MapMarkerVisualKind.lostPets => AppStatus.lost,
      _ => null,
    };

IconData mapVisualIcon(MapMarkerVisualKind kind) => switch (kind) {
      MapMarkerVisualKind.observations => Icons.pets_outlined,
      MapMarkerVisualKind.needsHelp => Icons.warning_amber_rounded,
      MapMarkerVisualKind.lostPets => Icons.search_rounded,
      MapMarkerVisualKind.veterinary => Icons.medical_services_outlined,
      MapMarkerVisualKind.veterinaryPharmacy => Icons.local_pharmacy_outlined,
      MapMarkerVisualKind.petShop => Icons.storefront_outlined,
      MapMarkerVisualKind.shelter => Icons.home_outlined,
    };

/// One marker. A publication is a round photo pin (the photo the marker
/// already carries, or the kind's icon); a place is a quiet grey dot. The tap
/// target is the whole marker box, whatever the size of the graphic.
class MapMarkerVisual extends StatelessWidget {
  const MapMarkerVisual({
    super.key,
    required this.kind,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.photoUrl,
  });

  final MapMarkerVisualKind kind;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// Photo of a publication pin, when the marker data has one.
  final String? photoUrl;

  Widget _photo(BuildContext context) {
    final placeholder = Center(
      child: Icon(
        mapVisualIcon(kind),
        size: selected ? 28 : 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    final url = photoUrl?.trim();
    if (url == null || url.isEmpty) return placeholder;
    // Decoded for the pin, not at full size.
    final side = selected ? PhotoPin.selectedSize : PhotoPin.size;
    return AppRemoteImage(
      url,
      width: side,
      height: side,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget graphic;
    if (_isPlace(kind)) {
      graphic = PlaceDot(
        key: const ValueKey('map-marker-graphic'),
        selected: selected,
        icon: mapVisualIcon(kind),
      );
    } else {
      final pin = PhotoPin(
        key: const ValueKey('map-marker-graphic'),
        photo: _photo(context),
        status: mapVisualStatus(kind),
        selected: selected,
      );
      // The selected pin is larger than the marker box and stands on its
      // stem, whose tip marks the place.
      graphic = selected
          ? SizedBox.shrink(
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                alignment: Alignment.bottomCenter,
                child: pin,
              ),
            )
          : pin;
    }
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(child: graphic),
        ),
      ),
    );
  }
}

/// Several markers of one kind. Publications are a black circle with a white
/// count, with a status dot for lost pets and cats that need help; places are
/// a larger grey dot with the count, so they stay behind the cats.
class MapClusterVisual extends StatelessWidget {
  const MapClusterVisual({
    super.key,
    required this.kind,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final MapMarkerVisualKind kind;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final status = mapVisualStatus(kind);
    final Widget graphic;
    if (_isPlace(kind)) {
      graphic = Container(
        key: const ValueKey('map-cluster-graphic'),
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: ShapeDecoration(
          color: colors.placeDot,
          shape: const StadiumBorder(
            side: BorderSide(color: Colors.white, width: 2),
          ),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            '$count',
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1,
              color: AppPalette.ink,
            ),
          ),
        ),
      );
    } else {
      graphic = Stack(
        key: const ValueKey('map-cluster-graphic'),
        clipBehavior: Clip.none,
        children: [
          ClusterPin(label: '$count'),
          if (status != null)
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: colors.tone(status).solid,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: '$label: $count',
      // The visible count is already in the label.
      excludeSemantics: true,
      child: Tooltip(
        message: '$label: $count',
        excludeFromSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(child: graphic),
        ),
      ),
    );
  }
}

/// The marker of the point chosen in a form's location map: the selected pin
/// of [kind] with the kind's icon, standing on its stem. The tip of the stem
/// is exactly on [point].
Marker mapChosenPointMarker(LatLng point, MapMarkerVisualKind kind) {
  return Marker(
    point: point,
    width: PhotoPin.selectedSize,
    height: PhotoPin.selectedSize + PhotoPin.stemHeight,
    // The box sits above the point, so its bottom centre (the tip) is on it.
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      child: Builder(
        builder: (context) => PhotoPin(
          key: const ValueKey('chosen-point-pin'),
          status: mapVisualStatus(kind),
          selected: true,
          photo: Center(
            child: Icon(
              mapVisualIcon(kind),
              size: 28,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    ),
  );
}
