part 'tashkent_districts_data.dart';

/// A Tashkent city district with its OpenStreetMap boundary, for naming a picked point offline
/// (QA P15: the form showed "41.31811, 69.28987"). No request leaves the device.
class TashkentDistrict {
  const TashkentDistrict({
    required this.osmRelation,
    required this.uz,
    required this.ru,
    required this.en,
    required this.rings,
  });

  /// The OSM relation the boundary was taken from.
  final int osmRelation;
  final String uz;
  final String ru;
  final String en;

  /// Outer rings, each as latitude, longitude, latitude, longitude, ...
  final List<List<double>> rings;

  bool contains(double latitude, double longitude) {
    for (final ring in rings) {
      if (_inRing(ring, latitude, longitude)) return true;
    }
    return false;
  }

  static bool _inRing(List<double> ring, double lat, double lon) {
    var inside = false;
    final count = ring.length ~/ 2;
    for (var i = 0, j = count - 1; i < count; j = i++) {
      final yi = ring[2 * i], xi = ring[2 * i + 1];
      final yj = ring[2 * j], xj = ring[2 * j + 1];
      if ((yi > lat) != (yj > lat) &&
          lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }
}

/// The district containing the point, or null outside the city's districts.
TashkentDistrict? tashkentDistrictAt(double latitude, double longitude) {
  for (final district in _districts) {
    if (district.contains(latitude, longitude)) return district;
  }
  return null;
}
