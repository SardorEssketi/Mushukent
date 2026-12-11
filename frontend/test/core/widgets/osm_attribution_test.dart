import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/widgets/osm_attribution.dart';

Widget _map(Widget attribution) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 400,
        height: 400,
        child: FlutterMap(
          options: const MapOptions(),
          children: [attribution],
        ),
      ),
    ),
  );
}

void main() {
  // flutter_test_config.dart collapses the credit for screen tests; test the
  // real five-second display here.
  setUp(() => debugOsmAttributionInitialDisplay = null);
  tearDown(() => debugOsmAttributionInitialDisplay = Duration.zero);

  testWidgets(
      'the credit is visible without interaction, then collapses '
      'to the info button after five seconds', (tester) async {
    await tester.pumpWidget(_map(const OsmAttribution()));
    await tester.pump();

    final credit = find.textContaining('OpenStreetMap contributors');
    expect(credit.hitTestable(), findsOneWidget);
    expect(find.textContaining('©').hitTestable(), findsWidgets);

    await tester.pump(osmAttributionInitialDisplay);
    await tester.pumpAndSettle();
    // Faded out and no longer tappable; the (i) button reopens it.
    expect(credit.hitTestable(), findsNothing);
    await tester.tap(find.byType(IconButton).hitTestable().first);
    await tester.pumpAndSettle();
    expect(credit.hitTestable(), findsOneWidget);
  });

  testWidgets('the info button is named in the app language', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: const [Locale('en'), Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 400,
          child: FlutterMap(
            options: const MapOptions(),
            children: const [OsmAttribution()],
          ),
        ),
      ),
    ));
    await tester.pump(osmAttributionInitialDisplay);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Источники карты'), findsOneWidget);
    expect(find.byTooltip('Attributions'), findsNothing);
  });

  testWidgets('the compact credit stays visible and small on embedded maps',
      (tester) async {
    // QA P18: the popup covered a third of the Lost Pet picker map.
    final opened = <Uri>[];
    await tester.pumpWidget(_map(OsmAttribution(
      compact: true,
      openUri: (uri) async => opened.add(uri),
    )));
    await tester.pump(osmAttributionInitialDisplay * 2);
    final credit = find.text('© OpenMapTiles © OpenStreetMap');
    expect(credit.hitTestable(), findsOneWidget);
    expect(tester.getSize(credit).height, lessThan(20));
    await tester.tap(credit);
    expect(opened, [osmCopyrightUri]);
  });

  testWidgets('the credit links to the OpenStreetMap licence page', (
    tester,
  ) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _map(OsmAttribution(openUri: (uri) async => opened.add(uri))),
    );
    await tester.pump();

    await tester.tap(find.textContaining('OpenStreetMap contributors'));
    await tester.pump();
    expect(opened, [Uri.parse('https://www.openstreetmap.org/copyright')]);

    await tester.pump(osmAttributionInitialDisplay);
    await tester.pumpAndSettle();
  });

  testWidgets('the OpenMapTiles credit is shown and links to openmaptiles.org',
      (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _map(OsmAttribution(openUri: (uri) async => opened.add(uri))),
    );
    await tester.pump();

    final credit = find.textContaining('OpenMapTiles');
    expect(credit.hitTestable(), findsOneWidget);
    await tester.tap(credit);
    await tester.pump();
    expect(opened, [Uri.parse('https://openmaptiles.org/')]);

    await tester.pump(osmAttributionInitialDisplay);
    await tester.pumpAndSettle();
  });

  testWidgets('the credit sits bottom left, clear of the controls on the right',
      (tester) async {
    await tester.pumpWidget(_map(const OsmAttribution()));
    await tester.pump();

    final widget = tester.widget<RichAttributionWidget>(
      find.byType(RichAttributionWidget),
    );
    expect(widget.alignment, AttributionAlignment.bottomLeft);
    await tester.pump(osmAttributionInitialDisplay);
    await tester.pumpAndSettle();
    final button =
        tester.getCenter(find.byType(IconButton).hitTestable().first);
    expect(button.dx, lessThan(200),
        reason: 'the (i) button is on the left half');
  });

  test('every map uses the shared tile layer and shows the credits', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    final ownTileLayer = dartFiles
        .where((file) => RegExp(r'(?<![A-Za-z_])TileLayer\(')
            .hasMatch(file.readAsStringSync()))
        .map((file) => file.path.replaceAll(r'\', '/'))
        .toList();
    expect(ownTileLayer, ['lib/features/map/application/map_tiles.dart'],
        reason: 'maps must use buildMapTileLayer(), not their own TileLayer');

    final withTiles = dartFiles
        .where(
            (file) => file.readAsStringSync().contains('buildMapTileLayer()'))
        .toList();
    expect(withTiles, hasLength(3));
    for (final file in withTiles) {
      expect(
        file.readAsStringSync().contains('OsmAttribution('),
        isTrue,
        reason: '${file.path} draws tiles without OsmAttribution',
      );
    }
  });
}
