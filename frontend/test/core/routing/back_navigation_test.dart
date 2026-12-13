import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/location/location_service.dart';
import 'package:mushukistan_frontend/core/navigation/settings_changes_guard.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/onboarding/authenticated_onboarding_store.dart';
import 'package:mushukistan_frontend/core/routing/app_router.dart';
import 'package:mushukistan_frontend/core/routing/auth_navigation.dart';
import 'package:mushukistan_frontend/core/theme/theme_controller.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/notifications/application/nearby_alerts.dart';
import 'package:mushukistan_frontend/features/notifications/application/notification_push.dart';
import 'package:mushukistan_frontend/features/notifications/data/notification_api.dart';

import '../../support/fakes.dart';

class _RotatingInstallIds extends InstallIdStore {
  int rotations = 0;
  @override
  Future<InstallId> read() async =>
      const InstallId('3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d', created: false);
  @override
  Future<void> rotate() async => rotations++;
}

class _NoDevicePush extends DevicePushAccess {
  @override
  Future<DevicePushPermission> status() async => DevicePushPermission.web;
}

const _userId = '11111111-1111-4111-8111-111111111111';

FakeApiClient _apiClient() {
  final client = FakeApiClient()
    ..setHandler(
        'GET',
        'feed',
        (_) => {
              'items': <Object?>[],
              'next_cursor': null,
              'limit': 30,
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
    ..setHandler(
        'GET',
        'forum/meta',
        (_) => {
              'categories': ['health'],
              'chat_url': null,
            })
    ..setHandler('GET', 'forum/topics',
        (_) => {'items': <Object?>[], 'next_cursor': null, 'limit': 20})
    ..setHandler('GET', 'leaderboards/most_active', (_) => <Object?>[]);
  return client;
}

ProviderContainer _container(AuthRepository repository,
    {bool autoReconnect = true,
    FakeApiClient? client,
    List<Override> overrides = const []}) {
  return ProviderContainer(overrides: [
    ...overrides,
    authRepositoryProvider.overrideWithValue(repository),
    // Without automatic re-checks no reconnect timer outlives a session-unavailable test.
    if (!autoReconnect)
      authControllerProvider.overrideWith(
        (ref) => AuthController(
          repository,
          FakeGoogleIdentityTokenProvider(),
          reconnectBackoff: const <Duration>[],
        ),
      ),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    apiClientProvider.overrideWithValue(client ?? _apiClient()),
    nearbyAlertsAndroidProvider.overrideWithValue(false),
    devicePushAccessProvider.overrideWithValue(_NoDevicePush()),
    authenticatedOnboardingStoreProvider.overrideWithValue(
      InMemoryAuthenticatedOnboardingStore(seenUserIds: {_userId}),
    ),
    currentLocationProvider.overrideWith(
      (ref) async => const GeoPoint(latitude: 41.2995, longitude: 69.2401),
    ),
  ]);
}

Future<GoRouter> _pumpApp(WidgetTester tester, ProviderContainer container,
    {Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: Consumer(
      builder: (context, ref, _) =>
          MaterialApp.router(routerConfig: ref.watch(appRouterProvider)),
    ),
  ));
  await tester.pump();
  return container.read(appRouterProvider);
}

String _path(GoRouter router) => router.routeInformationProvider.value.uri.path;

/// What the visible screen is, including pages opened with push.
String _visible(GoRouter router) => visibleRouteUri(router).path;

/// Records what the app tells Android: system exits (Back left to the system) and whether the
/// framework handles Back (what predictive Back uses to decide on the back-to-home animation).
class _AndroidBack {
  _AndroidBack(WidgetTester tester) {
    // Flutter only reports who handles Back to the engine while the app is in the foreground.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        frameworkHandlesBack = call.arguments as bool;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }

  int exits = 0;
  bool? frameworkHandlesBack;
}

/// One press of the Android system Back button.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<GoRouter> _signedInApp(WidgetTester tester) async {
  final container = _container(FakeAuthRepository(
    restoreResult: SessionRestoreSuccess(
      AuthSession.restored(accessToken: 'access', user: testUser()),
    ),
  ));
  addTearDown(container.dispose);
  final router = await _pumpApp(tester, container);
  await tester.pumpAndSettle();
  expect(_path(router), '/feed');
  return router;
}

const _exitHint = 'Press Back again to exit';

Future<GoRouter> _guestApp(WidgetTester tester) async {
  final container = _container(
    FakeAuthRepository(restoreResult: const SessionRestoreMissing()),
  );
  addTearDown(container.dispose);
  final router = await _pumpApp(tester, container);
  await tester.pumpAndSettle();
  expect(_path(router), '/feed');
  return router;
}

Future<void> _tapTab(WidgetTester tester, String label) async {
  final text = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  // Add is the square button without a text label; its name is the tooltip.
  await tester.tap(text.evaluate().isEmpty ? find.byTooltip(label) : text);
  await tester.pumpAndSettle();
}

/// Pages of the root navigator, from the bottom (the router's own view of the stack).
List<String> _stack(GoRouter router) => [
      for (final match in router.routerDelegate.currentConfiguration.matches)
        match.matchedLocation,
    ];

void main() {
  // This harness runs as a non-Android client (nearbyAlertsAndroidProvider is
  // false), like the web app.
  testWidgets('web: the notification settings route goes back to Settings',
      (tester) async {
    final router = await _signedInApp(tester);
    router.go('/profile/settings/notifications');
    await tester.pumpAndSettle();
    expect(_path(router), '/profile/settings');
  });

  testWidgets(
      'Forum has the old Leaderboard tab position; the Feed trophy opens the '
      'Leaderboard and Back returns to Feed', (tester) async {
    final android = _AndroidBack(tester);
    final router = await _signedInApp(tester);
    final labels = [
      // Add is a NavigationDestination subclass (the square button).
      for (final destination in tester.widgetList<NavigationDestination>(
          find.byWidgetPredicate((widget) => widget is NavigationDestination)))
        destination.label,
    ];
    expect(labels, ['Feed', 'Map', 'Add', 'Forum', 'Profile']);
    expect(find.byTooltip('Leaderboard'), findsOneWidget);

    await tester.tap(find.text('Forum'));
    await tester.pumpAndSettle();
    expect(_path(router), '/forum');

    await tester.tap(find.text('Feed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Leaderboard'));
    await tester.pumpAndSettle();
    expect(_visible(router), '/leaderboards');
    // A pushed page above the shell: no bottom navigation, a back button.
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    await _back(tester);
    expect(_visible(router), '/feed');
    expect(android.exits, 0);
  });

  group('main tabs', () {
    for (final tab in ['/map', '/add', '/forum', '/profile']) {
      testWidgets('Back on the $tab root returns to Feed, not out of the app',
          (tester) async {
        final android = _AndroidBack(tester);
        final router = await _signedInApp(tester);

        router.go(tab);
        await tester.pumpAndSettle();
        expect(_path(router), tab);

        await _back(tester);
        expect(_path(router), '/feed');
        expect(android.exits, 0);
        expect(find.text(_exitHint), findsNothing);
      });
    }
  });

  group('nested screens', () {
    testWidgets('Back inside a tab returns to its parent, then to Feed',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);

      router.go('/profile');
      await tester.pumpAndSettle();
      router.go('/profile/settings');
      await tester.pumpAndSettle();

      await _back(tester);
      expect(_path(router), '/profile');
      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
    });

    testWidgets('Back from a detail opened from the Feed returns to the Feed',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);

      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();
      expect(_visible(router), '/users/user-1');

      await _back(tester);
      expect(_visible(router), '/feed');
      expect(android.exits, 0);
      expect(find.text(_exitHint), findsNothing);
    });

    for (final settle in [false, true]) {
      testWidgets(
          'Settings reopened ${settle ? 'later' : 'in the next frame'} keeps '
          'its unsaved-changes guard', (tester) async {
        final container = _container(FakeAuthRepository(
          restoreResult: SessionRestoreSuccess(
            AuthSession.restored(accessToken: 'access', user: testUser()),
          ),
        ));
        addTearDown(container.dispose);
        final router = await _pumpApp(tester, container);
        await tester.pumpAndSettle();
        router.go('/profile/settings');
        await tester.pumpAndSettle();

        // The old Settings screen is disposed here; its deferred cleanup must not clear the
        // guard that the reopened screen registers.
        router.go('/profile');
        settle ? await tester.pumpAndSettle() : await tester.pump();
        router.go('/profile/settings');
        await tester.pumpAndSettle();
        expect(container.read(settingsDiscardChangesProvider), isNotNull);

        await tester
            .tap(find.widgetWithText(RadioListTile<AppThemeMode>, 'Dark'));
        await tester.pumpAndSettle();
        expect(container.read(settingsHasUnsavedChangesProvider), isTrue);
        await tester.tap(find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Feed'),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes'), findsOneWidget);
        await tester.tap(find.text('Discard changes'));
        await tester.pumpAndSettle();
        expect(_path(router), '/feed');
        expect(container.read(settingsHasUnsavedChangesProvider), isFalse);
      });
    }

    testWidgets('unsaved settings still ask before Back leaves them',
        (tester) async {
      final router = await _signedInApp(tester);
      router.go('/profile');
      await tester.pumpAndSettle();
      router.go('/profile/settings');
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(RadioListTile<AppThemeMode>, 'Dark'));
      await tester.pumpAndSettle();

      await _back(tester);
      expect(find.text('Keep editing'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(_path(router), '/profile/settings');

      await _back(tester);
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(_path(router), '/profile');
    });
  });

  group('guest and session pages', () {
    for (final tab in ['Add', 'Profile']) {
      testWidgets('guest: $tab, then Back, returns to the Feed',
          (tester) async {
        final android = _AndroidBack(tester);
        final router = await _guestApp(tester);

        await _tapTab(tester, tab);
        // The redirect replaced everything: the sign-in page is the only page.
        expect(_path(router), '/auth-required');
        expect(find.text('Account required'), findsOneWidget);
        expect(_stack(router), ['/auth-required']);

        await _back(tester);
        expect(_path(router), '/feed');
        expect(android.exits, 0);
        expect(_stack(router), hasLength(1),
            reason: 'one Feed, nothing stacked');
        expect(find.text(_exitHint), findsNothing);
        expect(tester.takeException(), isNull);

        // The Feed's own rule takes over again: hint first, then the system.
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.text(_exitHint), findsOneWidget);
        expect(android.exits, 0);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(android.exits, 1);
        await tester.pumpAndSettle();
      });
    }

    testWidgets('guest: back on the Feed, protected pages still need sign-in',
        (tester) async {
      final router = await _guestApp(tester);
      for (var round = 0; round < 3; round++) {
        await _tapTab(tester, 'Add');
        expect(_path(router), '/auth-required');
        await _back(tester);
        expect(_path(router), '/feed');
      }
      expect(_stack(router), hasLength(1), reason: 'no pages pile up');
      for (final path in ['/add/lost-pet', '/profile', '/notifications']) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(_path(router), '/auth-required', reason: path);
        await _back(tester);
        expect(_path(router), '/feed', reason: path);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('guest: sign-in opened from "Account required", then Back',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _guestApp(tester);
      await _tapTab(tester, 'Profile');
      await tester.tap(find.widgetWithText(FilledButton, 'Login'));
      await tester.pumpAndSettle();
      expect(_path(router), '/login');

      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
    });

    for (final (page, tab) in const [
      ('/forum/topics/topic-1', '/forum'),
      ('/posts/post-1', '/feed'),
    ]) {
      testWidgets(
          'REV-01: signing in from $page lands on it over $tab, and Back '
          'returns to $tab', (tester) async {
        final android = _AndroidBack(tester);
        final container = _container(FakeAuthRepository(
          restoreResult: const SessionRestoreMissing(),
          loginResult:
              AuthSession.restored(accessToken: 'access', user: testUser()),
        ));
        addTearDown(container.dispose);
        final router = await _pumpApp(tester, container);
        await tester.pumpAndSettle();
        // Opened from its own tab, as in the app.
        router.go(tab);
        await tester.pumpAndSettle();
        unawaited(router.push(page));
        await tester.pumpAndSettle();
        // What Reply or Like does for a guest on that page.
        unawaited(router.push(authenticationRequiredLocation(Uri.parse(page))));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Login'));
        await tester.pumpAndSettle();
        // PLAN_BATCH3B 0.4: Login replaces the gate over the page; the page stays underneath.
        expect(_visible(router), '/login');
        expect(_path(router), tab);

        await container.read(authControllerProvider.notifier).login(
            const AuthCredentials(email: 'user@example.com', password: 'pw'));
        await tester.pumpAndSettle();
        expect(_visible(router), page);
        expect(find.byType(NavigationBar), findsNothing,
            reason: 'the page is pushed over the tab shell');

        await _back(tester);
        expect(_visible(router), tab);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(android.exits, 0);
      });
    }

    testWidgets('a real page underneath: Back goes to it, not to the Feed',
        (tester) async {
      final router = await _guestApp(tester);
      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();
      unawaited(router.push('/auth-required?redirect=%2Fusers%2Fuser-1'));
      await tester.pumpAndSettle();
      expect(_visible(router), '/auth-required');

      await _back(tester);
      expect(_visible(router), '/users/user-1');
      await _back(tester);
      expect(_visible(router), '/feed');

      // The Feed's Login button pushes the sign-in page: Back pops to the same Feed.
      await tester.tap(find.widgetWithText(TextButton, 'Login'));
      await tester.pumpAndSettle();
      expect(_visible(router), '/login');
      await _back(tester);
      expect(_visible(router), '/feed');
      expect(_stack(router), hasLength(1));
    });

    // APP-03: switching between Login and Register over a page keeps the page underneath, and
    // Back right after the switch (no transition window) returns to it in one piece.
    testWidgets('Login and Register switch over a page; Back returns to it',
        (tester) async {
      final router = await _guestApp(tester);
      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();
      unawaited(router.push('/login?redirect=%2Fusers%2Fuser-1'));
      await tester.pump();

      final register = find.text('Create an account');
      await tester.ensureVisible(register);
      await tester.tap(register);
      await tester.pump();
      expect(_visible(router), '/register');
      expect(find.byType(BackButton), findsOneWidget);

      final login = find.text('Already have an account?');
      await tester.ensureVisible(login);
      await tester.tap(login);
      await tester.pump();
      expect(_visible(router), '/login');
      expect(_stack(router), ['/feed', '/users/user-1', '/login']);

      await _back(tester);
      expect(_visible(router), '/users/user-1');
      await _back(tester);
      expect(_visible(router), '/feed');
      expect(tester.takeException(), isNull);
    });

    // UX-19: Register and Login opened by their address have a back arrow to the Feed.
    for (final route in ['/register', '/login']) {
      testWidgets('$route opened by its address: the back arrow opens the Feed',
          (tester) async {
        final router = await _guestApp(tester);
        router.go(route);
        await tester.pumpAndSettle();
        expect(_stack(router), [route]);

        await tester.tap(find.byType(BackButtonIcon));
        await tester.pumpAndSettle();
        expect(_path(router), '/feed');
      });
    }

    // APP-09: "check your email" is the only page; Back opens the Feed instead of closing the app.
    testWidgets('Back on "check your email" opens the Feed', (tester) async {
      final android = _AndroidBack(tester);
      final router = await _guestApp(tester);
      router.go('/verify-email');
      await tester.pumpAndSettle();
      expect(_stack(router), ['/verify-email']);

      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
    });

    testWidgets(
        'server unreachable: the reconnect page keeps Retry, Back opens the Feed',
        (tester) async {
      final android = _AndroidBack(tester);
      final container = _container(
        FakeAuthRepository(
          restoreResult: const SessionRestoreFailure(
            message: 'Network request failed.',
            retryable: true,
          ),
        ),
        autoReconnect: false,
      );
      addTearDown(container.dispose);
      final router = await _pumpApp(tester, container);
      await tester.pumpAndSettle();
      expect(
          container.read(authControllerProvider).hasUnconfirmedSession, isTrue);

      await _tapTab(tester, 'Profile');
      expect(_path(router), '/session-unavailable');
      expect(find.text('Retry'), findsWidgets);
      expect(_stack(router), ['/session-unavailable']);

      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
      // Still not signed in as far as the server knows: the profile stays out of reach.
      router.go('/profile');
      await tester.pumpAndSettle();
      expect(_path(router), '/session-unavailable');
      expect(container.read(authControllerProvider).isAuthenticated, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('Feed root', () {
    testWidgets('a second Back within 2 seconds leaves the app to the system',
        (tester) async {
      final android = _AndroidBack(tester);
      await _signedInApp(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 0);
      expect(find.text(_exitHint), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1500));
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('after 2 seconds the next Back asks again', (tester) async {
      final android = _AndroidBack(tester);
      await _signedInApp(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pumpAndSettle();
      expect(find.text(_exitHint), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 0);
      expect(find.text(_exitHint), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('opening another screen cancels a pending exit',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();
      await _back(tester);
      expect(_visible(router), '/feed');

      // Still within 2 seconds of the first press, but the exit was cancelled.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 0);
      expect(find.text(_exitHint), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('switching tabs cancels a pending exit', (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      router.go('/map');
      await tester.pump();
      await _back(tester);
      expect(_path(router), '/feed');

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(android.exits, 0);
      await tester.pumpAndSettle();
    });

    testWidgets('predictive Back: the system is told in advance who handles it',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);
      // Feed, nothing pending: the app shows the hint, so the framework handles Back.
      expect(android.frameworkHandlesBack, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pump();
      // Exit armed: Back belongs to the system (back-to-home animation).
      expect(android.frameworkHandlesBack, isFalse);

      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pumpAndSettle();
      expect(android.frameworkHandlesBack, isTrue);

      router.go('/map');
      await tester.pumpAndSettle();
      expect(android.frameworkHandlesBack, isTrue);
    });
  });

  group('notifications', () {
    testWidgets('warm start: opens on top of the current screen, Back returns',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);
      router.go('/map');
      await tester.pumpAndSettle();

      openNotificationDestination(router, '/users/user-1');
      await tester.pumpAndSettle();
      expect(_visible(router), '/users/user-1');

      await _back(tester);
      expect(_visible(router), '/map');
      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
    });

    testWidgets('the same destination is not opened twice', (tester) async {
      final router = await _signedInApp(tester);

      openNotificationDestination(router, '/users/user-1');
      await tester.pumpAndSettle();
      openNotificationDestination(router, '/users/user-1');
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches
            .where((match) => match.matchedLocation == '/users/user-1'),
        hasLength(1),
      );

      await _back(tester);
      expect(_visible(router), '/feed');
    });

    testWidgets('cold start: the destination opens over the Feed after restore',
        (tester) async {
      final android = _AndroidBack(tester);
      final restore = Completer<SessionRestoreResult>();
      final container =
          _container(FakeAuthRepository()..restoreCompleter = restore);
      addTearDown(container.dispose);
      final router = await _pumpApp(tester, container);
      // The push handler holds the open until the session check answers.
      restore.complete(SessionRestoreSuccess(
        AuthSession.restored(accessToken: 'access', user: testUser()),
      ));
      await tester.pumpAndSettle();

      openNotificationDestination(router, '/posts/post-1?comments=1');
      await tester.pumpAndSettle();
      expect(_visible(router), '/posts/post-1');

      await _back(tester);
      expect(_visible(router), '/feed');
      expect(android.exits, 0);
      expect(find.text(_exitHint), findsNothing);
    });

    testWidgets('on a sign-in page the redirects keep deciding',
        (tester) async {
      final container = _container(
        FakeAuthRepository(restoreResult: const SessionRestoreMissing()),
      );
      addTearDown(container.dispose);
      final router = await _pumpApp(tester, container);
      await tester.pumpAndSettle();
      router.go('/login');
      await tester.pumpAndSettle();

      openNotificationDestination(router, '/notifications');
      await tester.pumpAndSettle();
      // A guest is sent to sign in for the protected destination, not stacked on /login.
      expect(_path(router), '/auth-required');
    });
  });

  group('view on map', () {
    testWidgets('keeps the location and Back from the map goes to Feed',
        (tester) async {
      final android = _AndroidBack(tester);
      final router = await _signedInApp(tester);
      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();

      // What the detail screens' "View on map" chip does.
      router.go('/map?lat=41.3&lon=69.2&lostPetId=lost-1');
      await tester.pumpAndSettle();
      final uri = router.routeInformationProvider.value.uri;
      expect(uri.path, '/map');
      expect(uri.queryParameters,
          {'lat': '41.3', 'lon': '69.2', 'lostPetId': 'lost-1'});

      await _back(tester);
      expect(_path(router), '/feed');
      expect(android.exits, 0);
    });
  });

  group('auth restoration during protected shell navigation', () {
    // Before the fix every timing below failed with "Duplicate GlobalKey detected in widget
    // tree" (StatefulNavigationShellState): the redirect's animated page kept the replaced shell
    // route mounted while the restored session re-added the shell.
    for (final size in const [Size(390, 844), Size(800, 1000)]) {
      for (final wait in const [
        Duration.zero,
        Duration(milliseconds: 16),
        Duration(milliseconds: 50),
      ]) {
        testWidgets(
            'no Duplicate GlobalKey at ${size.width.toInt()}px, '
            'answer after ${wait.inMilliseconds} ms', (tester) async {
          final restore = Completer<SessionRestoreResult>();
          final repo = FakeAuthRepository()..restoreCompleter = restore;
          final container = _container(repo);
          addTearDown(container.dispose);
          final router = await _pumpApp(tester, container, size: size);
          await tester.pump(const Duration(milliseconds: 50));

          router.go('/add/lost-pet');
          await tester.pump();
          await tester.pump(wait);
          expect(_path(router), '/auth-required');

          // Restoration answers while the redirect's page is still being shown in.
          restore.complete(SessionRestoreSuccess(
            AuthSession.restored(accessToken: 'access', user: testUser()),
          ));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(_path(router), '/add/lost-pet');
        });
      }
    }
  });

  testWidgets('REV-07: signing out starts a new anonymous analytics identity',
      (tester) async {
    final installIds = _RotatingInstallIds();
    final container = _container(
      FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession.restored(accessToken: 'access', user: testUser()),
        ),
      ),
      overrides: [
        appAnalyticsProvider.overrideWithValue(AppAnalytics(
          installIds: installIds,
          sender: (_, __) async {},
        )),
      ],
    );
    addTearDown(container.dispose);
    await _pumpApp(tester, container);
    await tester.pumpAndSettle();
    expect(installIds.rotations, 0,
        reason: 'restoring a session is not a change');

    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(installIds.rotations, 1);
  });

  testWidgets(
      'APP-06: an account change reloads the forum list and forgets the unread '
      'count of the previous account', (tester) async {
    final client = _apiClient()
      ..setHandler('GET', 'notifications/unread-count', (_) => {'count': 3});
    final container = _container(
      FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession.restored(accessToken: 'access', user: testUser()),
        ),
      ),
      client: client,
    );
    addTearDown(container.dispose);
    await _pumpApp(tester, container);
    await tester.pumpAndSettle();
    await _tapTab(tester, 'Forum');
    int count(String path) =>
        client.calls.where((call) => call.path == path).length;
    final topicLoads = count('forum/topics');
    await container.read(unreadNotificationCountProvider.future);
    final unreadLoads = count('notifications/unread-count');

    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();
    await container.read(unreadNotificationCountProvider.future);

    expect(count('forum/topics'), greaterThan(topicLoads));
    expect(count('notifications/unread-count'), unreadLoads + 1);
  });
  // E2E-04: a page opened by its address (a shared link, a bookmark, a refresh) is the only page;
  // its back arrow and system Back lead to the tab it belongs to instead of out of the app.
  group('pages opened by their address', () {
    for (final (route, tab) in [
      ('/forum/topics/topic-1', '/forum'),
      ('/users/user-1', '/feed'),
      ('/leaderboards', '/feed'),
      ('/notifications', '/feed'),
    ]) {
      testWidgets('$route: the back arrow opens $tab', (tester) async {
        final router = await _signedInApp(tester);
        router.go(route);
        await tester.pumpAndSettle();
        expect(_stack(router), [route]);

        await tester.tap(find.byType(BackButtonIcon));
        await tester.pumpAndSettle();
        expect(_path(router), tab);
        expect(find.byType(NavigationBar), findsOneWidget);
      });

      testWidgets('$route: system Back opens $tab', (tester) async {
        final android = _AndroidBack(tester);
        final router = await _signedInApp(tester);
        router.go(route);
        await tester.pumpAndSettle();

        await _back(tester);
        expect(_path(router), tab);
        expect(android.exits, 0);
      });
    }

    testWidgets('opened over a tab, the back arrow pops as before',
        (tester) async {
      final router = await _signedInApp(tester);
      unawaited(router.push('/users/user-1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButtonIcon));
      await tester.pumpAndSettle();
      expect(_visible(router), '/feed');
      expect(_stack(router), ['/feed']);
    });
  });
  // QA W2 / E2E-13: an unknown address explains itself and leads back to the Feed.
  for (final signedIn in [false, true]) {
    testWidgets(
        'unknown address (${signedIn ? 'signed in' : 'guest'}) offers the Feed',
        (tester) async {
      final router =
          signedIn ? await _signedInApp(tester) : await _guestApp(tester);
      router.go('/no-such-page');
      await tester.pumpAndSettle();
      expect(find.text('Page not found'), findsOneWidget);
      expect(find.text('This page is not available.'), findsNothing);

      await tester.tap(find.text('Open the Feed'));
      await tester.pumpAndSettle();
      expect(_path(router), '/feed');
    });
  }
  // E2E-13: an unknown address under a signed-in area, opened while the stored session is still
  // being checked, never says "Account required" and ends on "Page not found".
  testWidgets('signed in: an unknown Profile address opened at start-up',
      (tester) async {
    final repository = FakeAuthRepository()
      ..restoreCompleter = Completer<SessionRestoreResult>();
    final container = _container(repository);
    addTearDown(container.dispose);
    final router = await _pumpApp(tester, container);
    router.go('/profile/settings/about');
    await tester.pump();
    await tester.pump();
    expect(find.text('Account required'), findsNothing);
    expect(find.text('Restoring session...'), findsOneWidget);

    repository.restoreCompleter!.complete(SessionRestoreSuccess(
      AuthSession.restored(accessToken: 'access', user: testUser()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Page not found'), findsOneWidget);
    expect(find.text('Account required'), findsNothing);
  });
  // QA W4: the adoption guide is readable without an account, also at its old address.
  for (final route in ['/adoption-guide', '/profile/adoption-help']) {
    testWidgets('guest can read the adoption guide at $route', (tester) async {
      final router = await _guestApp(tester);
      router.go(route);
      await tester.pumpAndSettle();
      expect(_path(router), '/adoption-guide');
      expect(find.text('Cat adoption help'), findsOneWidget);

      await tester.tap(find.byType(BackButtonIcon));
      await tester.pumpAndSettle();
      expect(_path(router), '/feed');
    });
  }
  // QA: guests have no Settings page; the Feed header lets them pick a language, listed by its own name.
  testWidgets('guest picks the interface language in the Feed header',
      (tester) async {
    final container = _container(
      FakeAuthRepository(restoreResult: const SessionRestoreMissing()),
    );
    addTearDown(container.dispose);
    await _pumpApp(tester, container);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('guest-language')));
    await tester.pumpAndSettle();
    expect(find.text('Русский'), findsOneWidget);
    expect(find.text('Oʻzbekcha'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);

    await tester.tap(find.text('Oʻzbekcha'));
    await tester.pumpAndSettle();
    expect(container.read(appLanguageProvider), AppLanguage.uzbek);
  });
}
