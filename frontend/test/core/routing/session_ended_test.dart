import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/location/location_service.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/onboarding/authenticated_onboarding_store.dart';
import 'package:mushukistan_frontend/core/routing/app_router.dart';
import 'package:mushukistan_frontend/core/storage/token_store.dart';
import 'package:mushukistan_frontend/core/storage/token_store_provider.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/application/feed_intro.dart';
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
const _expired = 'Your session expired. Please sign in again.';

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

FakeApiClient _client() {
  return FakeApiClient()
    ..setHandler(
        'GET',
        'feed',
        (_) => {
              'items': [_observation('p1')],
              'next_cursor': null,
              'limit': 30,
            })
    ..setHandler('GET', 'posts/p1', (_) => _observation('p1'))
    ..setHandler('GET', 'posts/p1/comments',
        (_) => {'items': <Object?>[], 'next_cursor': null, 'limit': 20})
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
    ..setHandler('GET', 'leaderboards/most_active', (_) => <Object?>[])
    ..setHandler('DELETE', 'users/me', (_) => null);
}

Future<(ProviderContainer, GoRouter, GuardedAuthTokenStore)> _app(
  WidgetTester tester, {
  required SessionRestoreResult restore,
  FakeAuthRepository? repository,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = GuardedAuthTokenStore(InMemoryAuthTokenStore());
  repository ??= FakeAuthRepository(
    restoreResult: restore,
    loginResult: AuthSession.restored(accessToken: 'token', user: testUser()),
  );
  final container = ProviderContainer(overrides: [
    tokenStoreProvider.overrideWithValue(store),
    authRepositoryProvider.overrideWithValue(repository),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    apiClientProvider.overrideWithValue(_client()),
    nearbyAlertsAndroidProvider.overrideWithValue(false),
    devicePushAccessProvider.overrideWithValue(_NoDevicePush()),
    feedIntroStorageProvider.overrideWithValue(_DismissedIntro()),
    authenticatedOnboardingStoreProvider.overrideWithValue(
      InMemoryAuthenticatedOnboardingStore(seenUserIds: {_userId}),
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
  return (container, container.read(appRouterProvider), store);
}

final _signedIn = SessionRestoreSuccess(
  AuthSession.restored(accessToken: 'access', user: testUser()),
);

/// What the API client does when the server refuses the refresh: it deletes the credentials.
Future<void> _serverEndsSession(
    WidgetTester tester, GuardedAuthTokenStore store) async {
  await store.deleteIfRevision(store.revision);
  await tester.pumpAndSettle();
}

String _visible(GoRouter router) => visibleRouteUri(router).path;

/// E2E-03, APP-09: the session ends while the app is in use.
void main() {
  testWidgets(
      'a reply in progress survives: Login says why, and signing in returns '
      'to the post with the text', (tester) async {
    final (container, router, store) = await _app(tester, restore: _signedIn);
    router.push('/posts/p1');
    await tester.pumpAndSettle();
    final composer = find.byType(TextField).last;
    await tester.ensureVisible(composer);
    await tester.enterText(composer, 'She is mine, thank you!');
    await tester.pump();

    await _serverEndsSession(tester, store);

    expect(_visible(router), '/login');
    expect(find.text(_expired), findsOneWidget);
    expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller
            ?.text,
        'user@example.com',
        reason: 'the address is filled in');

    await tester.enterText(find.byType(TextFormField).last, 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pumpAndSettle();

    expect(container.read(authControllerProvider).isAuthenticated, isTrue);
    expect(_visible(router), '/posts/p1');
    expect(find.text('She is mine, thank you!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'on a page a guest cannot open, Login replaces it and signing in opens '
      'it again', (tester) async {
    final (_, router, store) = await _app(tester, restore: _signedIn);
    router.go('/profile/settings');
    await tester.pumpAndSettle();

    await _serverEndsSession(tester, store);
    expect(_visible(router), '/login');
    expect(find.text(_expired), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).last, 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pumpAndSettle();
    expect(_visible(router), '/profile/settings');
  });

  testWidgets('signing out in the app still opens the Feed, with no message',
      (tester) async {
    final (container, router, _) = await _app(tester, restore: _signedIn);
    router.push('/posts/p1');
    await tester.pumpAndSettle();

    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();

    expect(_visible(router), '/feed');
    expect(find.text(_expired), findsNothing);
  });

  testWidgets(
      'a session refused at start-up: a guest Feed that says why and offers '
      'Login', (tester) async {
    final (_, router, _) = await _app(tester,
        restore: const SessionRestoreInvalid(message: 'expired'));

    expect(_visible(router), '/feed');
    expect(find.text(_expired), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, 'Login'));
    await tester.pumpAndSettle();
    expect(_visible(router), '/login');
  });

  // E2E-20: the account is gone, the session with it; the Feed says so.
  testWidgets('deleting the account ends on the Feed with "Account deleted."',
      (tester) async {
    // Signing out waits for the server, as on a phone: the page is gone by then.
    final logout = Completer<void>();
    final repository = FakeAuthRepository(restoreResult: _signedIn)
      ..logoutCompleter = logout;
    final (container, router, _) =
        await _app(tester, restore: _signedIn, repository: repository);
    router.go('/profile/settings/about-account');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Account deletion'), 200,
        scrollable: find.byType(Scrollable).last);
    // Fully on screen: the plain-language summary above it made the page longer.
    await tester.ensureVisible(find.text('Account deletion'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account deletion'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();
    logout.complete();
    await tester.pumpAndSettle();

    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
    expect(_visible(router), '/feed');
    expect(find.text('Account deleted.'), findsOneWidget);
    expect(find.text(_expired), findsNothing);
  });
}
