import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/themed_map_tiles.dart';

const _tiles = SizedBox(key: ValueKey('tiles'), width: 100, height: 100);

Future<void> _pump(WidgetTester tester, ThemeData theme) =>
    tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(
        body: Stack(children: [
          ThemedMapTiles(tiles: _tiles),
          // A pin layer above the tiles.
          SizedBox(key: ValueKey('pins'), width: 10, height: 10),
        ]),
      ),
    ));

void main() {
  testWidgets('light tiles are not filtered', (tester) async {
    await _pump(tester, AppTheme.light);
    expect(find.byType(ColorFiltered), findsNothing);
    expect(find.byKey(const ValueKey('tiles')), findsOneWidget);
  });

  testWidgets('dark tiles are dimmed; the layers above are not',
      (tester) async {
    await _pump(tester, AppTheme.dark);
    final filter = find.byKey(const ValueKey('map-tiles-dark-filter'));
    expect(filter, findsOneWidget);
    expect(
        find.descendant(
            of: filter, matching: find.byKey(const ValueKey('tiles'))),
        findsOneWidget);
    expect(
        find.descendant(
            of: filter, matching: find.byKey(const ValueKey('pins'))),
        findsNothing);
  });

  test('the dark filter dims by about 30 % and desaturates a little', () {
    final m = ThemedMapTiles.darkMatrix;
    List<double> apply(List<double> rgb) => [
          for (var row = 0; row < 3; row++)
            m[row * 5] * rgb[0] +
                m[row * 5 + 1] * rgb[1] +
                m[row * 5 + 2] * rgb[2],
        ];
    // White and grey stay neutral, at 70 % brightness.
    for (final channel in apply([1, 1, 1])) {
      expect(channel, closeTo(0.7, 1e-9));
    }
    // A pure red keeps most of its colour but moves a little towards grey.
    final red = apply([1, 0, 0]);
    expect(red[0], greaterThan(0.55));
    expect(red[1], allOf(greaterThan(0), lessThan(0.1)));
    // Alpha is untouched.
    expect(m.sublist(15), [0, 0, 0, 1, 0]);
  });
}
