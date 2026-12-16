import 'package:flutter/material.dart';

/// The basemap of a map in the app's theme: the raster [tiles] as they are in
/// the light theme; in the dark theme dimmed by about 30 % and slightly
/// desaturated, so the bright tile set does not glare, while roads and labels
/// stay readable. Only the tiles are filtered: pins, rings and overlays are
/// separate layers above and keep their colours.
///
/// The tile set has Russian labels in every app language; that is a property
/// of the tiles, not of this filter.
class ThemedMapTiles extends StatelessWidget {
  const ThemedMapTiles({super.key, required this.tiles});

  final Widget tiles;

  /// Share of the tiles' brightness kept in the dark theme.
  static const darkBrightness = 0.7;

  /// Share of the tiles' saturation kept in the dark theme.
  static const darkSaturation = 0.8;

  /// The dark theme's colour matrix (RGBA, 4 x 5): desaturate, then scale
  /// brightness.
  static final List<double> darkMatrix =
      _matrix(brightness: darkBrightness, saturation: darkSaturation);

  static final ColorFilter darkFilter = ColorFilter.matrix(darkMatrix);

  static List<double> _matrix({
    required double brightness,
    required double saturation,
  }) {
    // Rec. 709 luminance weights.
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final r = lr * (1 - saturation);
    final g = lg * (1 - saturation);
    final b = lb * (1 - saturation);
    final s = saturation;
    final k = brightness;
    return <double>[
      (r + s) * k, g * k, b * k, 0, 0, //
      r * k, (g + s) * k, b * k, 0, 0, //
      r * k, g * k, (b + s) * k, 0, 0, //
      0, 0, 0, 1, 0, //
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).brightness != Brightness.dark) return tiles;
    return ColorFiltered(
      key: const ValueKey('map-tiles-dark-filter'),
      colorFilter: darkFilter,
      child: tiles,
    );
  }
}
