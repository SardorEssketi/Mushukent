// Photo pins: the map takes the pin picture from the cat's latest visible
// post (preview_thumb_url) and from the lost-pet announcement (thumb_url).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/map/presentation/screens/map_screen.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_marker_visual.dart';

import '../../support/fakes.dart';

const _empty = {'items': <Object>[], 'next_cursor': null, 'limit': 100};

Map<String, Object?> _cats({String? previewThumbUrl, String? coverPhotoUrl}) =>
    {
      'items': [
        {
          'id': 'cat-1',
          'status': 'unknown',
          'total_observations': 1,
          'canonical_location': {'latitude': 41.3, 'longitude': 69.25},
          'latest_post_kind': 'observation',
          'cover_photo_url': coverPhotoUrl,
          if (previewThumbUrl != null) 'preview_thumb_url': previewThumbUrl,
        },
      ],
      'next_cursor': null,
      'limit': 100,
    };

Map<String, Object?> _lostPets({String? thumbUrl}) => {
  'items': [
    {
      'id': 'pet-1',
      'pet_name': 'Mittens',
      'last_seen_location': {'latitude': 41.301, 'longitude': 69.251},
      'is_resolved': false,
      'created_at': '2026-12-10T09:00:00Z',
      if (thumbUrl != null) 'thumb_url': thumbUrl,
    },
  ],
  'next_cursor': null,
  'limit': 100,
};

Future<void> _pump(
  WidgetTester tester, {
  required Map<String, Object?> cats,
  required Map<String, Object?> lostPets,
}) async {
  final client = FakeApiClient()
    ..setHandler('GET', 'cats', (_) => cats)
    ..setHandler('GET', 'places', (_) => _empty)
    ..setHandler('GET', 'lost-pets/map', (_) => lostPets);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        mushukistanApiProvider.overrideWithValue(
          MushukistanApi(client: client),
        ),
        appLanguageProvider.overrideWith((ref) => AppLanguage.english),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const MapScreen()),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

MapMarkerVisual _marker(WidgetTester tester, MapMarkerVisualKind kind) => tester
    .widgetList<MapMarkerVisual>(find.byType(MapMarkerVisual))
    .firstWhere((marker) => marker.kind == kind);

void main() {
  group('map pin photo fields', () {
    test('CatSummary reads preview_thumb_url and tolerates its absence', () {
      final withThumb = CatSummary.fromJson(<String, Object?>{
        'id': 'cat-1',
        'status': 'unknown',
        'total_observations': 2,
        'preview_thumb_url': 'https://cdn.example/thumb.jpg',
      });
      expect(withThumb.previewThumbUrl, 'https://cdn.example/thumb.jpg');

      final legacy = CatSummary.fromJson(<String, Object?>{
        'id': 'cat-2',
        'status': 'unknown',
        'total_observations': 0,
      });
      expect(legacy.previewThumbUrl, isNull);
    });

    test('LostPetMapData reads thumb_url and tolerates its absence', () {
      final base = <String, Object?>{
        'id': 'pet-1',
        'pet_name': 'Mittens',
        'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
        'created_at': '2026-12-10T09:00:00Z',
      };
      expect(LostPetMapData.fromJson(base).thumbUrl, isNull);
      expect(
        LostPetMapData.fromJson({
          ...base,
          'thumb_url': 'https://cdn.example/p.jpg',
        }).thumbUrl,
        'https://cdn.example/p.jpg',
      );
    });
  });

  testWidgets('cat and lost-pet pins get the thumbnails from the map data', (
    tester,
  ) async {
    await _pump(
      tester,
      cats: _cats(previewThumbUrl: 'https://cdn.example/cat-thumb.jpg'),
      lostPets: _lostPets(thumbUrl: 'https://cdn.example/pet-thumb.jpg'),
    );

    expect(
      _marker(tester, MapMarkerVisualKind.observations).photoUrl,
      'https://cdn.example/cat-thumb.jpg',
    );
    expect(
      _marker(tester, MapMarkerVisualKind.lostPets).photoUrl,
      'https://cdn.example/pet-thumb.jpg',
    );
  });

  testWidgets('a cat pin falls back to the cover photo, then to the icon', (
    tester,
  ) async {
    await _pump(
      tester,
      cats: _cats(coverPhotoUrl: 'https://cdn.example/cover.jpg'),
      lostPets: _lostPets(),
    );
    expect(
      _marker(tester, MapMarkerVisualKind.observations).photoUrl,
      'https://cdn.example/cover.jpg',
    );
    expect(_marker(tester, MapMarkerVisualKind.lostPets).photoUrl, isNull);
  });
}
