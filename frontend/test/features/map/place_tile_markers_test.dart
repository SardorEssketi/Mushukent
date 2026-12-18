// Place markers as tiles (option A, 2026-12-17): one place colour in both
// themes, a white ring and the category's white icon; the selected place is
// drawn above its neighbours.
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/map/application/map_places_cache.dart';
import 'package:mushukistan_frontend/features/map/presentation/screens/map_screen.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_floating_controls.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_marker_visual.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/themed_map_tiles.dart';

import '../../support/fakes.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The light tiles' land fill, and the same land under the dark theme's
/// filter ([ThemedMapTiles.darkMatrix]).
const _land = Color(0xFFF8F4F0);
Color _dimmed(Color c) {
  final m = ThemedMapTiles.darkMatrix;
  int channel(int row) => (m[row * 5] * c.r * 255 +
          m[row * 5 + 1] * c.g * 255 +
          m[row * 5 + 2] * c.b * 255)
      .round()
      .clamp(0, 255);
  return Color.fromARGB(255, channel(0), channel(1), channel(2));
}

const _places = {
  MapMarkerVisualKind.veterinary,
  MapMarkerVisualKind.veterinaryPharmacy,
  MapMarkerVisualKind.petShop,
  MapMarkerVisualKind.shelter,
};

Widget _box(Widget child, {ThemeData? theme, double size = 52}) => MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Scaffold(
        body: Center(child: SizedBox.square(dimension: size, child: child)),
      ),
    );

BoxDecoration _decoration(WidgetTester tester, Finder of) => tester
    .widget<Container>(
        find.descendant(of: of, matching: find.byType(Container)).first)
    .decoration! as BoxDecoration;

Future<Color> _pixel(WidgetTester tester, Finder boundary, Offset at) async {
  final render = tester.renderObject<RenderRepaintBoundary>(boundary);
  final bytes = (await tester.runAsync(() async {
    final image = await render.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    image.dispose();
    return (data!, width);
  }))!;
  final i = (at.dy.round() * bytes.$2 + at.dx.round()) * 4;
  final data = bytes.$1.buffer.asUint8List();
  return Color.fromARGB(data[i + 3], data[i], data[i + 1], data[i + 2]);
}

// The map screen with cached places, as in map_performance_test.dart.
class _Stored implements MapPlacesStorage {
  _Stored(this.encoded);
  String encoded;
  @override
  Future<String?> read(String key) async => encoded;
  @override
  Future<void> write(String key, String value) async => encoded = value;
}

Map<String, Object?> _place(String id, double longitude) => {
      'id': id,
      'name': 'Place $id',
      'category': 'pet_shop',
      'categories': ['pet_shop'],
      'location': {'latitude': 41.2995, 'longitude': longitude},
      'source': 'manual',
    };

Future<FakeApiClient> _pumpMap(
  WidgetTester tester,
  List<Map<String, Object?>> places,
) async {
  final client = FakeApiClient();
  const empty = {'items': <Object>[], 'next_cursor': null, 'limit': 100};
  client.setHandler('GET', 'cats', (_) => empty);
  client.setHandler('GET', 'lost-pets/map', (_) => empty);
  for (final place in places) {
    client.setHandler('GET', 'places/${place['id']}', (_) => place);
  }
  final controller = MapPlacesController(
    api: MushukistanApi(client: client),
    storage: _Stored(jsonEncode({
      'schema': 1,
      'fetched_at': DateTime.now().toUtc().toIso8601String(),
      'items': places,
    })),
    cacheKey: 'place-tile-test',
  );
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    mapPlacesControllerProvider.overrideWithValue(controller),
  ]);
  addTearDown(container.dispose);
  addTearDown(controller.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    // Street zoom (16): places are single markers there, never clustered.
    child: const MaterialApp(
      home: MapScreen(
        focusLocation: GeoPoint(latitude: 41.2995, longitude: 69.2401),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
  return client;
}

Set<RenderObject> _renderObjects(WidgetTester tester, Finder finder) => {
      for (final element in find
          .descendant(of: finder, matching: find.byWidgetPredicate((_) => true))
          .evaluate())
        if (element.renderObject != null) element.renderObject!,
    };

/// Which of [selected] and [p2] the map hits first at [selected]'s centre.
String? _topmost(WidgetTester tester, Finder selected, {required Finder p2}) {
  final map = tester.renderObject<RenderBox>(find.byType(FlutterMap));
  final result = BoxHitTestResult();
  map.hitTest(result, position: map.globalToLocal(tester.getCenter(selected)));
  final mine = _renderObjects(tester, selected);
  final theirs = _renderObjects(tester, p2);
  for (final entry in result.path) {
    if (mine.contains(entry.target)) return 'selected';
    if (theirs.contains(entry.target)) return 'p2';
  }
  return null;
}

void main() {
  test('the place colour is a token in both themes and passes contrast', () {
    for (final colors in [AppColors.light, AppColors.dark]) {
      // Icon and count on the tile.
      expect(
          _contrast(colors.onPlace, colors.place), greaterThanOrEqualTo(4.5));
    }
    expect(AppColors.light.place, AppPalette.place);
    expect(AppColors.dark.place, AppPalette.placeDark);
    // The tile against the land of the tiles it sits on (non-text 3:1).
    expect(_contrast(AppColors.light.place, _land), greaterThanOrEqualTo(3));
    expect(_contrast(AppColors.dark.place, _dimmed(_land)),
        greaterThanOrEqualTo(3));
    // No status, accent or cluster colour is reused for places.
    for (final other in [
      AppPalette.lost,
      AppPalette.help,
      AppPalette.home,
      AppPalette.accent,
      AppPalette.ink,
    ]) {
      expect(AppPalette.place, isNot(other));
    }
  });

  testWidgets(
      'a place marker is a 28 tile in the place colour, 40 with an ink ring '
      'when selected, in a 52 x 52 tap box with its name', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final colors = theme.brightness == Brightness.dark
          ? AppColors.dark
          : AppColors.light;
      for (final kind in _places) {
        for (final selected in [false, true]) {
          var taps = 0;
          await tester.pumpWidget(_box(
            MapMarkerVisual(
              kind: kind,
              label: 'Felix Zoo, pet shop',
              selected: selected,
              onTap: () => taps++,
            ),
            theme: theme,
          ));
          await tester.pumpAndSettle();
          final tile = find.byType(PlaceTile);
          expect(tile, findsOneWidget);
          expect(tester.getSize(tile),
              Size.square(selected ? PlaceTile.selectedSize : 28));
          final decoration = _decoration(tester, tile);
          expect(decoration.color, colors.place);
          expect((decoration.border! as Border).top.color, Colors.white);
          expect((decoration.border! as Border).top.width, 2);
          // Rounded square, not a circle like the cat pins.
          expect(decoration.shape, BoxShape.rectangle);
          expect(decoration.borderRadius, isNotNull);
          // Unblurred: the drop or the ink ring paints without a blur.
          expect(decoration.boxShadow!.every((s) => s.blurRadius == 0), isTrue);
          if (selected) {
            expect(decoration.boxShadow!.single.color, AppPalette.ink);
            expect(decoration.boxShadow!.single.spreadRadius, 2);
          }
          final icon = tester.widget<Icon>(
              find.descendant(of: tile, matching: find.byType(Icon)));
          expect(icon.icon, mapVisualIcon(kind));
          expect(icon.color, colors.onPlace);
          // The whole 52 box is the tap target, also at its corner.
          expect(tester.getSize(find.byType(MapMarkerVisual)),
              const Size.square(52));
          await tester.tapAt(tester.getTopLeft(find.byType(MapMarkerVisual)) +
              const Offset(2, 2));
          expect(taps, 1);
          final node = tester
              .getSemantics(find.byType(MapMarkerVisual))
              .getSemanticsData();
          expect(node.label, 'Felix Zoo, pet shop');
          expect(node.flagsCollection.isButton, isTrue);
          expect(node.flagsCollection.isSelected,
              selected ? Tristate.isTrue : Tristate.isFalse);
        }
      }
    }
    semantics.dispose();
  });

  testWidgets('a place cluster is a tile badge with the icon and the count',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final colors = theme.brightness == Brightness.dark
          ? AppColors.dark
          : AppColors.light;
      var taps = 0;
      await tester.pumpWidget(_box(
        MapClusterVisual(
          kind: MapMarkerVisualKind.veterinary,
          label: 'Vets',
          count: 12,
          onTap: () => taps++,
        ),
        theme: theme,
        size: 64,
      ));
      await tester.pumpAndSettle();
      final badge = find.byType(PlaceClusterTile);
      expect(badge, findsOneWidget);
      expect(tester.getSize(badge).height, PlaceClusterTile.height);
      final decoration = _decoration(tester, badge);
      expect(decoration.color, colors.place);
      expect((decoration.border! as Border).top.color, Colors.white);
      expect(find.descendant(of: badge, matching: find.text('12')),
          findsOneWidget);
      expect(
          find.descendant(
              of: badge,
              matching:
                  find.byIcon(mapVisualIcon(MapMarkerVisualKind.veterinary))),
          findsOneWidget);
      final count = tester.widget<Text>(find.text('12'));
      expect(count.style!.color, colors.onPlace);
      // 64 x 64 tap box and the category with the count as its name.
      expect(
          tester.getSize(find.byType(MapClusterVisual)), const Size.square(64));
      await tester.tapAt(tester.getTopLeft(find.byType(MapClusterVisual)) +
          const Offset(2, 2));
      expect(taps, 1);
      expect(find.bySemanticsLabel('Vets: 12'), findsOneWidget);
    }
    semantics.dispose();
  });

  testWidgets('the rendered tile: place fill, white ring, ink ring selected',
      (tester) async {
    for (final selected in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          backgroundColor: const Color(0xFFF8F4F0),
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('tile-boundary'),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: PlaceTile(icon: Icons.storefront, selected: selected),
              ),
            ),
          ),
        ),
      ));
      final boundary = find.byKey(const ValueKey('tile-boundary'));
      final side = selected ? PlaceTile.selectedSize : 28.0;
      final mid = 4 + side / 2;
      // Fill just inside the white ring, beside the icon.
      expect(await _pixel(tester, boundary, Offset(4 + 3.5, mid)),
          AppPalette.place);
      // The white ring.
      expect(await _pixel(tester, boundary, Offset(4 + 1, mid)), Colors.white);
      // Outside the tile: the ink ring when selected, else nothing.
      final outside = await _pixel(tester, boundary, Offset(4 - 1, mid));
      expect(outside, selected ? AppPalette.ink : isNot(AppPalette.ink));
    }
  });

  testWidgets('the selected place is drawn above its neighbours and named once',
      (tester) async {
    final semantics = tester.ensureSemantics();
    // Two shops 8 m apart: at street zoom their tiles overlap, and p2 is
    // drawn after p1.
    await _pumpMap(tester, [_place('p1', 69.2401), _place('p2', 69.2402)]);
    final placeLayer = find.byKey(const ValueKey('place-marker-layer'));
    final selectedLayer =
        find.byKey(const ValueKey('selected-place-marker-layer'));
    expect(tester.widget<MarkerLayer>(selectedLayer).markers, isEmpty);
    // Under its neighbour, p1 cannot be tapped at its own centre.
    final p1 = find.byKey(const ValueKey('marker:petShop:p1'));
    expect(p1.hitTestable(), findsNothing);

    // Select p1 from the map's own tap path: its marker callback.
    final p1Visual = tester.widget<MapMarkerVisual>(
        find.descendant(of: p1, matching: find.byType(MapMarkerVisual)));
    p1Visual.onTap();
    await tester.pumpAndSettle();
    final selected = find.byKey(const ValueKey('selected-marker:petShop:p1'));
    expect(selected, findsOneWidget);
    // The selected-place layer paints after the place layer...
    final layers = find.byType(MarkerLayer).evaluate().toList();
    expect(layers.indexOf(selectedLayer.evaluate().single),
        greaterThan(layers.indexOf(placeLayer.evaluate().single)));
    // ...so at its point the selected tile is hit before its neighbour (the
    // map itself is checked: the open place sheet's barrier covers it).
    expect(
        _topmost(tester, selected,
            p2: find.byKey(const ValueKey('marker:petShop:p2'))),
        'selected');
    expect(find.descendant(of: selected, matching: find.byType(PlaceTile)),
        findsOneWidget);
    expect(
        tester
            .widget<PlaceTile>(
                find.descendant(of: selected, matching: find.byType(PlaceTile)))
            .selected,
        isTrue);
    // The copy in the place layer draws nothing and takes no taps, so the
    // place has exactly one name for screen readers.
    expect(find.descendant(of: p1, matching: find.byType(MapMarkerVisual)),
        findsNothing);
    // (The open sheet hides the map from screen readers, so the tree is
    // checked: one Semantics names p1, and it is the selected one.)
    final named = find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics &&
            (widget.properties.label ?? '').startsWith('Place p1,')));
    expect(named, findsOneWidget);
    expect(tester.widget<Semantics>(named).properties.selected, isTrue);
    // The place sheet opened, with the marker's tile as its badge.
    expect(
        find.descendant(
            of: find.byType(BottomSheet), matching: find.byType(PlaceTile)),
        findsOneWidget);

    // Closing the sheet clears the selection: p1 is back in its layer.
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<MarkerLayer>(selectedLayer).markers, isEmpty);
    expect(find.descendant(of: p1, matching: find.byType(MapMarkerVisual)),
        findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Place p1,')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the Places pill and the layer sheet use the place tile',
      (tester) async {
    await _pumpMap(tester, [_place('p1', 69.2401)]);
    final pill = tester.widget<MapLayerPill>(
        find.byKey(const ValueKey('map-layer-pill:places')));
    expect(pill.dotColor, AppColors.light.place);
    expect(pill.squareDot, isTrue);

    await tester.tap(find.byKey(const ValueKey('map-layers-button')));
    await tester.pumpAndSettle();
    for (final (key, kind) in [
      ('vets', MapMarkerVisualKind.veterinary),
      ('vetPharmacies', MapMarkerVisualKind.veterinaryPharmacy),
      ('shops', MapMarkerVisualKind.petShop),
      ('shelters', MapMarkerVisualKind.shelter),
    ]) {
      final tile = find.descendant(
          of: find.byKey(ValueKey('layer:$key')),
          matching: find.byType(PlaceTile));
      expect(tile, findsOneWidget, reason: key);
      expect(tester.widget<PlaceTile>(tile).icon, mapVisualIcon(kind));
    }
    // Animal layers keep their plain icons.
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('layer:observations')),
            matching: find.byType(PlaceTile)),
        findsNothing);
  });
}
