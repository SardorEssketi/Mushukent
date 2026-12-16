// Polish pass: the selected marker stays in the free part of the map (under
// the layer pills, above its preview), and the row of pills fades out before
// the round filter button.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/map/presentation/screens/map_screen.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_floating_controls.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_post_preview.dart';

import '../../support/fakes.dart';

const _empty = {'items': <Object>[], 'next_cursor': null, 'limit': 100};

/// A cat a little under the row of layer pills of a 390 x 780 map: its small
/// pin is free, the selected pin (64 px on a stem) would reach under the pills.
const _cats = {
  'items': [
    {
      'id': 'cat-1',
      'name': 'Apelsinka',
      'status': 'active',
      'total_observations': 1,
      'canonical_location': {'latitude': 41.3242, 'longitude': 69.2401},
      'last_seen_at': '2026-11-07T09:00:00Z',
      'latest_post_kind': 'observation',
    }
  ],
  'next_cursor': null,
  'limit': 100,
};

/// The lowest place of a selected photo pin's point under the pills: the top
/// margin, the pills, a gap, and the pin with its ears and stem.
final _freeTop = 12.0 + 48 + 12 + PhotoPin.selectedReach;

const _marker = ValueKey('marker:observations:cat-1');

Future<void> _pumpMap(WidgetTester tester, {bool reduceMotion = false}) async {
  tester.view.physicalSize = const Size(390, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = FakeApiClient()
    ..setHandler('GET', 'cats', (_) => _cats)
    ..setHandler('GET', 'places', (_) => _empty)
    ..setHandler('GET', 'lost-pets/map', (_) => _empty);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: const MapScreen(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

void main() {
  testWidgets('a marker selected under the layer pills moves into the free map',
      (tester) async {
    await _pumpMap(tester);
    final before = tester.getCenter(find.byKey(_marker));
    // Free to tap, but too high for the selected pin.
    expect(before.dy, greaterThan(60));
    expect(before.dy, lessThan(_freeTop));

    await tester.tap(find.byKey(_marker));
    await tester.pump();
    await tester.pump();
    // The map glides; it has not arrived yet.
    expect(tester.getCenter(find.byKey(_marker)).dy, lessThan(_freeTop - 1));
    await tester.pumpAndSettle();

    final after = tester.getCenter(find.byKey(_marker));
    // Moved down just enough, and not sideways.
    expect(after.dy, closeTo(_freeTop, 1.5));
    expect(after.dx, closeTo(before.dx, 1.5));
    // The preview is open under it.
    expect(tester.getTopLeft(find.byType(MapPostPreview)).dy,
        greaterThan(after.dy));
  });

  testWidgets('with reduced motion the map jumps there', (tester) async {
    await _pumpMap(tester, reduceMotion: true);
    await tester.tap(find.byKey(_marker));
    await tester.pump();
    await tester.pump();
    expect(tester.getCenter(find.byKey(_marker)).dy, closeTo(_freeTop, 1.5));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(_marker)).dy, closeTo(_freeTop, 1.5));
  });

  testWidgets('a marker that is already in the free map does not move it',
      (tester) async {
    await _pumpMap(tester);
    // Bring the marker to the middle of the free part first.
    await tester.dragFrom(const Offset(195, 400), const Offset(0, 150));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    final before = tester.getCenter(find.byKey(_marker));
    expect(before.dy, greaterThan(_freeTop));

    await tester.tap(find.byKey(_marker));
    await tester.pumpAndSettle();
    expect(find.byType(MapPostPreview), findsOneWidget);
    final after = tester.getCenter(find.byKey(_marker));
    expect((after - before).distance, lessThan(1));
  });

  testWidgets(
      'the row of layer pills fades out and its last pill scrolls clear',
      (tester) async {
    await _pumpMap(tester);
    final row = find.byKey(const ValueKey('map-layer-pills'));
    expect(
      find.ancestor(
          of: row,
          matching: find.byKey(const ValueKey('map-layer-pills-fade'))),
      findsOneWidget,
    );
    // A gap separates the row from the round button.
    expect(
      tester.getRect(find.byKey(const ValueKey('map-layers-button'))).left -
          tester.getRect(row).right,
      greaterThanOrEqualTo(8),
    );

    final places = find.byKey(const ValueKey('map-layer-pill:places'));
    await tester.drag(row, const Offset(-600, 0));
    await tester.pumpAndSettle();
    // The fade covers the last 24 px of the row; the pill ends before it.
    expect(tester.getRect(places).right,
        lessThanOrEqualTo(tester.getRect(row).right - 24 + 0.5));

    // Still a working switch.
    expect(tester.widget<MapLayerPill>(places).selected, isTrue);
    await tester.tap(places);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<MapLayerPill>(places).selected, isFalse);
  });
}
