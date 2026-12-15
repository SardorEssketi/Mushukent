import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/location/location_service.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/onboarding/authenticated_onboarding_store.dart';
import 'package:mushukistan_frontend/core/routing/app_router.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/comments/application/pending_reply.dart';
import 'package:mushukistan_frontend/features/feed/application/feed_intro.dart';
import 'package:mushukistan_frontend/features/feed/application/pending_like.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';
import 'package:mushukistan_frontend/features/notifications/application/nearby_alerts.dart';
import 'package:mushukistan_frontend/features/notifications/application/notification_push.dart';

import '../../support/fakes.dart';

class _NoDevicePush extends DevicePushAccess {
  @override
  Future<DevicePushPermission> status() async => DevicePushPermission.web;
}

class _DismissedIntro implements FeedIntroStorage {
  @override
  Future<bool> isDismissed() async => true;
  @override
  Future<void> dismiss() async {}
}

const _userId = '11111111-1111-4111-8111-111111111111';

Map<String, Object?> _observation(String id) => {
      'item_type': 'observation',
      'id': id,
      'kind': 'observation',
      'cat': {'id': 'cat-$id', 'name': 'Cat $id', 'status': 'healthy'},
      'author': {'id': 'author-1', 'name': 'Amina'},
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'description': 'A calm cat near the bakery.',
      'created_at': '2026-09-01T10:00:00Z',
      'like_count': 3,
      'comment_count': 0,
      'is_liked_by_me': false,
    };

FakeApiClient _client({Object? likeError}) {
  return FakeApiClient()
    ..setHandler(
        'GET',
        'feed',
        (_) => {
              'items': [for (var i = 0; i < 30; i++) _observation('p$i')],
              'next_cursor': null,
              'limit': 30,
            })
    ..setHandler('POST', 'posts/p12/likes', (_) {
      if (likeError != null) throw likeError;
      return {'liked': true, 'like_count': 4};
    })
    ..setHandler(
        'GET',
        'users/me',
        (_) => {
              'id': _userId,
              'email': 'user@example.com',
              'name': 'Sardor',
              'registered_at': '2026-07-01T10:00:00.000Z',
              'observation_count': 0,
              'total_likes_received': 0,
              'comment_count': 0,
            })
    ..setHandler('GET', 'leaderboards/most_active', (_) => <Object?>[]);
}

Future<(ProviderContainer, GoRouter, FakeApiClient)> _guestOnFeed(
  WidgetTester tester, {
  Object? likeError,
  String? signInAs,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = _client(likeError: likeError);
  final repository = FakeAuthRepository(
    restoreResult: const SessionRestoreMissing(),
    loginResult: AuthSession.restored(
        accessToken: 'token', user: testUser(id: signInAs ?? _userId)),
  );
  final container = ProviderContainer(overrides: [
    authRepositoryProvider.overrideWithValue(repository),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    apiClientProvider.overrideWithValue(client),
    nearbyAlertsAndroidProvider.overrideWithValue(false),
    devicePushAccessProvider.overrideWithValue(_NoDevicePush()),
    feedIntroStorageProvider.overrideWithValue(_DismissedIntro()),
    authenticatedOnboardingStoreProvider.overrideWithValue(
      InMemoryAuthenticatedOnboardingStore(seenUserIds: {_userId, 'other'}),
    ),
    currentLocationProvider.overrideWith(
      (ref) async => const GeoPoint(latitude: 41.2995, longitude: 69.2401),
    ),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: Consumer(
      builder: (context, ref, _) =>
          MaterialApp.router(routerConfig: ref.watch(appRouterProvider)),
    ),
  ));
  await tester.pumpAndSettle();
  return (container, container.read(appRouterProvider), client);
}

Finder _card(String id) => find.ancestor(
    of: find.text('Cat $id'), matching: find.byType(FeedPostCard));

/// Scrolls the Feed to the post and brings its like, which sits under the photo and above the
/// title, into view.
Future<void> _scrollToLike(WidgetTester tester, String id) async {
  await tester.scrollUntilVisible(find.text('Cat $id'), 400,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.descendant(
      of: _card(id), matching: find.byIcon(Icons.favorite_outline)));
  await tester.pumpAndSettle();
}

Future<void> _signInThroughTheGate(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Login'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).first, 'user@example.com');
  await tester.enterText(find.byType(TextFormField).last, 'password1');
  await tester.tap(find.widgetWithText(FilledButton, 'Login'));
  await tester.pumpAndSettle();
}

/// PLAN_BATCH3B 0.4: a guest's like in the middle of the Feed is applied after signing in, and
/// the Feed is where it was.
void main() {
  testWidgets('a guest likes mid-feed, signs in, and is back at the same post',
      (tester) async {
    final (container, router, client) = await _guestOnFeed(tester);
    await _scrollToLike(tester, 'p12');
    final before = tester.getTopLeft(find.text('Cat p12')).dy;

    await tester.tap(find.descendant(
        of: _card('p12'), matching: find.byIcon(Icons.favorite_outline)));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to like'), findsOneWidget);

    await _signInThroughTheGate(tester);

    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
    expect(visibleRouteUri(router).path, '/feed');
    expect(find.text('Cat p12'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Cat p12')).dy, before);
    expect(
        find.descendant(
            of: _card('p12'), matching: find.byIcon(Icons.favorite)),
        findsOneWidget);
    expect(
        client.calls
            .where((c) => c.method == 'POST' && c.path.endsWith('likes')),
        hasLength(1));
    expect(find.text('Liked'), findsOneWidget);
    expect(container.read(pendingLikeProvider), isNull);
  });

  testWidgets('an already liked post counts as liked, with no error',
      (tester) async {
    await _guestOnFeed(tester,
        likeError: const MushukistanApiException(
            kind: ApiFailureKind.conflict,
            code: 'ALREADY_LIKED',
            message: 'Already liked'));
    await _scrollToLike(tester, 'p12');
    await tester.tap(find.descendant(
        of: _card('p12'), matching: find.byIcon(Icons.favorite_outline)));
    await tester.pumpAndSettle();
    await _signInThroughTheGate(tester);

    expect(
        find.descendant(
            of: _card('p12'), matching: find.byIcon(Icons.favorite)),
        findsOneWidget);
    expect(find.text('Liked'), findsOneWidget);
  });

  testWidgets('a signed-in like does not reload the Feed (APP-07)',
      (tester) async {
    final (container, _, client) = await _guestOnFeed(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Login'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextFormField).first, 'user@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pumpAndSettle();
    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
    await _scrollToLike(tester, 'p12');
    int feedLoads() =>
        client.calls.where((c) => c.method == 'GET' && c.path == 'feed').length;
    final loadsBefore = feedLoads();

    await tester.tap(find.descendant(
        of: _card('p12'), matching: find.byIcon(Icons.favorite_outline)));
    await tester.pumpAndSettle();

    expect(
        find.descendant(
            of: _card('p12'), matching: find.byIcon(Icons.favorite)),
        findsOneWidget);
    expect(find.descendant(of: _card('p12'), matching: find.text('4')),
        findsOneWidget);
    expect(feedLoads(), loadsBefore);
  });

  testWidgets('a like older than ten minutes is not applied', (tester) async {
    final (container, _, client) = await _guestOnFeed(tester);
    container.read(pendingLikeProvider.notifier).state = PendingLike(
        postId: 'p12',
        likeCount: 3,
        requestedAt: DateTime.now().subtract(const Duration(minutes: 11)));
    await tester.tap(find.widgetWithText(TextButton, 'Login'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextFormField).first, 'user@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pumpAndSettle();

    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
    expect(client.calls.where((c) => c.method == 'POST'), isEmpty);
    expect(find.text('Liked'), findsNothing);
  });

  testWidgets('a pending like is dropped when the account signs out',
      (tester) async {
    final (container, _, client) = await _guestOnFeed(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Login'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextFormField).first, 'user@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pumpAndSettle();
    container.read(pendingLikeProvider.notifier).state =
        PendingLike(postId: 'p12', likeCount: 3, requestedAt: DateTime.now());

    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(container.read(pendingLikeProvider), isNull);
    expect(client.calls.where((c) => c.method == 'POST'), isEmpty);
  });

  testWidgets('a guest replies to a comment, signs in, and the reply is ready',
      (tester) async {
    final (container, router, client) = await _guestOnFeed(tester);
    client
      ..setHandler(
          'GET',
          'posts/p1',
          (_) => {
                ..._observation('p1'),
                'photo_urls': ['invalid:'],
              })
      ..setHandler(
          'GET',
          'posts/p1/comments',
          (_) => {
                'items': [
                  {
                    'id': 'c1',
                    'post_id': 'p1',
                    'content': 'Is she yours?',
                    'created_at': '2026-12-02T10:00:00Z',
                    'user': {'id': 'helper-1', 'name': 'Helper'},
                  }
                ],
                'next_cursor': null,
                'limit': 20,
              });
    router.push('/posts/p1');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Reply'), 300,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to reply'), findsOneWidget);

    await _signInThroughTheGate(tester);

    expect(visibleRouteUri(router).path, '/posts/p1');
    expect(find.textContaining('Helper'), findsWidgets);
    expect(find.textContaining('Replying to Helper'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.focusNode?.hasFocus, isTrue);
    expect(client.calls.where((c) => c.method == 'POST'), isEmpty);
    expect(container.read(pendingReplyProvider), isNull);
  });
}
