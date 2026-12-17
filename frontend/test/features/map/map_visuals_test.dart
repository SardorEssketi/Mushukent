import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_floating_controls.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_marker_visual.dart';

void main() {
  test('each Map category uses a distinct symbol', () {
    final icons = MapMarkerVisualKind.values.map(mapVisualIcon).toSet();
    expect(icons, hasLength(MapMarkerVisualKind.values.length));
  });

  testWidgets(
      'publications are ear pins and places are tiles inside a 52 pixel wide '
      'target', (tester) async {
    const places = {
      MapMarkerVisualKind.veterinary,
      MapMarkerVisualKind.veterinaryPharmacy,
      MapMarkerVisualKind.petShop,
      MapMarkerVisualKind.shelter,
    };
    for (final kind in MapMarkerVisualKind.values) {
      for (final selected in [false, true]) {
        var taps = 0;
        final place = places.contains(kind);
        // A publication box is taller: the ears rise into it.
        final box = Size(
            52, place ? 52 : MapMarkerVisual.publicationBoxHeight);
        await tester.pumpWidget(MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: box,
              child: MapMarkerVisual(
                kind: kind,
                label: kind.name,
                selected: selected,
                onTap: () => taps++,
              ),
            ),
          ),
        ));
        final graphic = find.byKey(const ValueKey('map-marker-graphic'));
        expect(find.byType(place ? PlaceTile : PhotoPin), findsOneWidget);
        expect(
          tester.getSize(graphic).width,
          place ? (selected ? 40 : 28) : (selected ? 64 : 44),
        );
        // Without a photo the pin shows the kind's icon; a place always
        // shows its category's icon.
        expect(find.byIcon(mapVisualIcon(kind)), findsOneWidget);
        // The whole box is the tap target, whatever the graphic.
        expect(tester.getSize(find.byType(MapMarkerVisual)), box);
        await tester.tapAt(
            tester.getTopLeft(find.byType(MapMarkerVisual)) +
                const Offset(3, 3));
        expect(taps, 1);
        expect(find.byTooltip(kind.name), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('a selected pin stands on its stem at the marked place',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox.square(
          dimension: 52,
          child: MapMarkerVisual(
            kind: MapMarkerVisualKind.lostPets,
            label: 'Lost pets',
            selected: true,
            onTap: () {},
          ),
        ),
      ),
    ));
    final box = tester.getRect(find.byType(MapMarkerVisual));
    final pin = tester.getRect(find.byType(PhotoPin));
    expect(pin.bottomCenter.dx, closeTo(box.center.dx, 0.01));
    expect(pin.bottom, closeTo(box.center.dy, 0.01));
    expect(pin.height, closeTo(PhotoPin.selectedReach, 0.01));
  });

  testWidgets('cluster shows its count; the category is in its name',
      (tester) async {
    for (final kind in MapMarkerVisualKind.values) {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 64,
            height: MapMarkerVisual.publicationBoxHeight,
            child: MapClusterVisual(
              kind: kind,
              label: 'Vets',
              count: 12,
              onTap: () {},
            ),
          ),
        ),
      ));
      final graphic = find.byKey(const ValueKey('map-cluster-graphic'));
      expect(graphic, findsOneWidget);
      expect(find.descendant(of: graphic, matching: find.text('12')),
          findsOneWidget);
      expect(find.byTooltip('Vets: 12'), findsOneWidget);
      // Publications cluster into the ink ear pin; places into a tile badge
      // with the category's icon, lower than the ink head.
      final publication = kind.index < 3;
      expect(find.byType(ClusterPin),
          publication ? findsOneWidget : findsNothing);
      expect(find.byType(PlaceClusterTile),
          publication ? findsNothing : findsOneWidget);
      if (publication) {
        expect(tester.getSize(graphic).width, 44);
      } else {
        expect(tester.getSize(graphic).height, PlaceClusterTile.height);
        expect(find.descendant(
                of: graphic, matching: find.byIcon(mapVisualIcon(kind))),
            findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('filtered layers are visible without a wide toolbar',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: MapLayersControl(
          label: 'Filters',
          selectedCount: 4,
          totalCount: 6,
          loading: false,
          onPressed: () {},
        ),
      ),
    ));
    expect(find.text('4'), findsOneWidget);
    expect(find.byTooltip('Filters · 4/6'), findsOneWidget);
    expect(tester.getSize(find.byType(MapLayersControl)).width, 48);
  });

  testWidgets('location glyph remains present in light and dark themes',
      (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.brown, brightness: brightness)),
        home: Center(
          child: MapLocationControl(
            label: 'Center on user',
            active: brightness == Brightness.dark,
            busy: false,
            onPressed: () {},
          ),
        ),
      ));
      expect(find.byTooltip('Center on user'), findsOneWidget);
      // Outline until the map knows where the user is, filled after.
      expect(
          find.descendant(
              of: find.byType(MapLocationControl),
              matching: find.byIcon(brightness == Brightness.dark
                  ? Icons.near_me
                  : Icons.near_me_outlined)),
          findsOneWidget);
      expect(tester.getSize(find.byType(MapLocationControl)).width, 48);
    }
  });
}
