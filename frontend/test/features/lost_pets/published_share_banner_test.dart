import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/navigation/new_publication.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/share/content_share.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_detail_screen.dart';

import '../../support/fakes.dart';

const _owner = '11111111-1111-4111-8111-111111111111';

Map<String, Object?> _pet({String authorId = _owner}) => {
      'id': 'pet-1',
      'pet_name': 'Mittens',
      'author': {'id': authorId, 'name': 'Owner'},
      'contact_available': false,
      'photo_url': 'https://example.com/pet.jpg',
      'photo_urls': ['https://example.com/pet.jpg'],
      'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
      'created_at': '2026-09-28T09:00:00Z',
      'is_resolved': false,
      'comment_count': 0,
    };

/// PLAN_BATCH3B §6: the owner's first visit after publishing shows a share banner, once.
void main() {
  Future<(ProviderContainer, List<String>)> pump(WidgetTester tester,
      {required String? justPublished, String authorId = _owner}) async {
    final shared = <String>[];
    final client = FakeApiClient()
      ..setHandler('GET', 'lost-pets/pet-1', (_) => _pet(authorId: authorId))
      ..setHandler('GET', 'lost-pets/pet-1/comments',
          (_) => {'items': <Object>[], 'next_cursor': null, 'limit': 20});
    final container = ProviderContainer(overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(AuthSession.restored(
            accessToken: 'token', user: testUser(id: _owner))),
      )),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      systemShareProvider
          .overrideWithValue((text, origin) async => shared.add(text)),
    ]);
    addTearDown(container.dispose);
    container.read(justPublishedProvider.notifier).state = justPublished;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: LostPetDetailScreen(lostPetId: 'pet-1')),
    ));
    await tester.pumpAndSettle();
    return (container, shared);
  }

  const banner = 'Share the link so more people see it.';

  testWidgets('the owner sees the banner once and can share from it',
      (tester) async {
    final (container, shared) = await pump(tester, justPublished: 'pet-1');
    expect(find.text(banner), findsOneWidget);
    // Consumed: a later visit to the page shows no banner.
    expect(container.read(justPublishedProvider), isNull);

    // The serious-mode status band under the photo pushes it down the page.
    await tester
        .ensureVisible(find.byKey(const ValueKey('published-share-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('published-share-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-sheet:system')));
    await tester.pumpAndSettle();
    expect(shared.single, startsWith('Mittens is lost. Help find them: '));
    expect(shared.single, endsWith('/lost-pets/pet-1?src=share'));

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text(banner), findsNothing);
  });

  testWidgets('no banner on an ordinary visit', (tester) async {
    await pump(tester, justPublished: null);
    expect(find.text(banner), findsNothing);
    // The app-bar share icon is there for any open listing.
    expect(find.byTooltip('Share'), findsOneWidget);
  });

  testWidgets('no banner for someone else\'s listing', (tester) async {
    await pump(tester, justPublished: 'pet-1', authorId: 'someone-else');
    expect(find.text(banner), findsNothing);
  });
}
