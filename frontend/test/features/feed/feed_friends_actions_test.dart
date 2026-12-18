import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/share/content_share.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/application/feed_intro.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';

import '../../support/fakes.dart';

/// The Friends feed shows the same cards as the other feeds, so the like
/// buttons (ADR-0032) and the share menu work there too.

const _tashkent = {'latitude': 41.3111, 'longitude': 69.2797};

Map<String, Object?> _post(String id) => {
      'item_type': 'observation',
      'id': id,
      'kind': 'observation',
      'cat': {'id': 'cat-$id', 'name': 'Cat $id', 'status': 'healthy'},
      'author': {'id': 'friend-1', 'name': 'Friend'},
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'description': 'A calm cat.',
      'created_at': '2026-12-01T10:00:00Z',
      'like_count': 3,
      'comment_count': 0,
      'view_count': 10,
      'is_liked_by_me': false,
      'is_saved_by_me': false,
    };

Map<String, Object?> _lost(String id) => {
      'item_type': 'lost_pet',
      'id': id,
      'pet_name': 'Lost Milo',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'last_seen_location': _tashkent,
      'is_resolved': false,
      'comment_count': 0,
      'like_count': 1,
      'is_liked_by_me': false,
      'created_at': '2026-12-01T09:00:00Z',
    };

Map<String, Object?> _adoption(String id) => {
      'item_type': 'adoption',
      'id': id,
      'pet_name': 'Rehome Luna',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'comment_count': 0,
      'like_count': 0,
      'is_liked_by_me': false,
      'created_at': '2026-12-01T08:00:00Z',
    };

class _DismissedIntro implements FeedIntroStorage {
  @override
  Future<bool> isDismissed() async => true;

  @override
  Future<void> dismiss() async {}
}

void main() {
  testWidgets('Friends feed cards keep the like buttons and the share menu',
      (tester) async {
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final shared = <String>[];
    final client = FakeApiClient()
      ..setHandler(
        'GET',
        'feed',
        (call) => {
          'items': call.queryParameters?['filter'] == 'friends'
              ? [_post('one'), _lost('lost'), _adoption('adopt')]
              : <Object?>[],
          'next_cursor': null,
          'limit': 30,
        },
      )
      ..setHandler('POST', 'posts/one/likes',
          (_) => {'liked': true, 'like_count': 4})
      ..setHandler('POST', 'lost-pets/lost/likes',
          (_) => {'liked': true, 'like_count': 2});
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
        appLanguageProvider.overrideWith((ref) => AppLanguage.english),
        feedIntroStorageProvider.overrideWithValue(_DismissedIntro()),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository(
          restoreResult: SessionRestoreSuccess(AuthSession.restored(
            accessToken: 'test-token',
            user: testUser(),
          )),
        )),
        googleIdentityTokenProvider
            .overrideWithValue(FakeGoogleIdentityTokenProvider()),
        systemShareProvider
            .overrideWithValue((text, origin) async => shared.add(text)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const FeedScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Friends'));
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    expect(
      client.calls
          .where((c) => c.path == 'feed')
          .map((c) => c.queryParameters?['filter']),
      contains('friends'),
    );

    // One like button and one share button per card.
    expect(find.byTooltip('Like'), findsNWidgets(3));
    for (final key in [
      'feed-share:post:one',
      'feed-share:lost_pet:lost',
      'feed-share:adoption_post:adopt',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }

    // Likes reach the right endpoint for a cat post and a lost-pet post.
    await tester.tap(find.byTooltip('Like').first);
    await tester.pumpAndSettle();
    expect(
      client.calls
          .where((c) => c.method == 'POST' && c.path == 'posts/one/likes'),
      hasLength(1),
    );
    await tester.tap(find.byTooltip('Like').first);
    await tester.pumpAndSettle();
    expect(
      client.calls
          .where((c) => c.method == 'POST' && c.path == 'lost-pets/lost/likes'),
      hasLength(1),
    );

    // The share menu opens from a friend's card and shares the public link.
    await tester.tap(find.byKey(const ValueKey('feed-share:post:one')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-sheet:system')));
    await tester.pumpAndSettle();
    expect(shared.single, contains('/posts/one?src=share'));
    expect(find.byType(FeedScreen), findsOneWidget);
  });
}
