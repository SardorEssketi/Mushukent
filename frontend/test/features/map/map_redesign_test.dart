// Redesign B: the layer pills over the map and the floating preview card.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/map/presentation/screens/map_screen.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_floating_controls.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_post_preview.dart';

import '../../support/fakes.dart';

const _empty = {'items': <Object>[], 'next_cursor': null, 'limit': 100};

const _lostPets = {
  'items': [
    {
      'id': 'pet-1',
      'pet_name': 'Mittens',
      'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
      'is_resolved': false,
      'created_at': '2026-09-28T09:00:00Z',
    }
  ],
  'next_cursor': null,
  'limit': 100,
};

const _lostPet = {
  'id': 'pet-1',
  'pet_name': 'Mittens the very long named cat of Chilanzar',
  'author': {'id': 'u2', 'name': 'Timur'},
  'additional_info': 'White paws, blue collar, answers to her name and is '
      'afraid of loud noises. Last seen near the bakery.',
  'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
  'created_at': '2026-09-28T09:00:00Z',
  'is_resolved': false,
  'comment_count': 3,
  'view_count': 12,
};

FakeApiClient _client() => FakeApiClient()
  ..setHandler('GET', 'cats', (_) => _empty)
  ..setHandler('GET', 'places', (_) => _empty)
  ..setHandler('GET', 'lost-pets/map', (_) => _lostPets)
  ..setHandler('GET', 'lost-pets/pet-1', (_) => _lostPet);

Future<void> _pump(
  WidgetTester tester, {
  AppLanguage language = AppLanguage.english,
  ThemeData? theme,
  double textScale = 1,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mushukistanApiProvider
          .overrideWithValue(MushukistanApi(client: _client())),
      appLanguageProvider.overrideWith((ref) => language),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const MapScreen(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

MapLayerPill _pill(WidgetTester tester, String name) =>
    tester.widget<MapLayerPill>(find.byKey(ValueKey('map-layer-pill:$name')));

void main() {
  testWidgets('layer pills switch the same layers as the filter sheet',
      (tester) async {
    await _pump(tester);
    final marker = find.byKey(const ValueKey('marker:lostPets:pet-1'));
    expect(marker, findsOneWidget);
    for (final name in ['observations', 'needsHelp', 'lostPets', 'places']) {
      expect(_pill(tester, name).selected, isTrue, reason: name);
    }

    await tester.tap(find.byKey(const ValueKey('map-layer-pill:lostPets')));
    await tester.pump();
    expect(marker, findsNothing);
    expect(_pill(tester, 'lostPets').selected, isFalse);
    expect(find.byTooltip('Filters · 6/7'), findsOneWidget);

    // One pill hides and shows every kind of place.
    await tester.tap(find.byKey(const ValueKey('map-layer-pill:places')));
    await tester.pump();
    expect(_pill(tester, 'places').selected, isFalse);
    expect(find.byTooltip('Filters · 2/7'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('map-layer-pill:places')));
    await tester.pump();
    expect(find.byTooltip('Filters · 6/7'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('map-layer-pill:lostPets')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(marker, findsOneWidget);
    expect(find.byTooltip('Filters · 7/7'), findsOneWidget);

    // The sheet shows the same state.
    await tester.tap(find.byKey(const ValueKey('map-layers-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('layer:vets')));
    await tester.pump();
    expect(_pill(tester, 'places').selected, isTrue,
        reason: 'other places are still shown');
  });

  testWidgets(
      'the top scrim runs under the layer pills and lets taps through',
      (tester) async {
    await _pump(tester);
    final scrim = find.byKey(const ValueKey('map-status-bar-scrim'));
    final pills = find.byKey(const ValueKey('map-layer-pills'));
    // A pin that slides under the pills sits under the scrim, not beside them.
    expect(tester.getRect(scrim).top, 0);
    expect(tester.getRect(scrim).bottom,
        greaterThan(tester.getRect(pills).bottom));
    expect(
        find.descendant(of: scrim, matching: find.byType(IgnorePointer)),
        findsOneWidget);
    final gradient = (tester
            .widget<DecoratedBox>(
                find.descendant(of: scrim, matching: find.byType(DecoratedBox)))
            .decoration as BoxDecoration)
        .gradient! as LinearGradient;
    expect(gradient.colors.last.a, 0);
  });

  testWidgets('a layer pill has a 48 pixel target and says its state',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final pill = find.byKey(const ValueKey('map-layer-pill:needsHelp'));
    expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));
    final data = tester.getSemantics(pill).getSemanticsData();
    expect(data.label, 'Cat needs help');
    expect(data.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets(
      'the overlay and the preview card fit a 360 dp phone in every language',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    for (final language in AppLanguage.values) {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final scale in [1.0, 1.3]) {
          await _pump(tester,
              language: language, theme: theme, textScale: scale);
          expect(tester.takeException(), isNull,
              reason: '${language.code} overlay at $scale');
          await tester.tap(find.byKey(const ValueKey('marker:lostPets:pet-1')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: '${language.code} preview at $scale');
          final card = tester.getRect(find.byType(MapPostPreview));
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(360));
          expect(card.bottom, lessThanOrEqualTo(720));
          expect(card.height, greaterThanOrEqualTo(132));
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
          expect(find.byType(MapPostPreview), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });
}
