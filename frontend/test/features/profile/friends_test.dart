import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/profile/application/friends.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/friends_screen.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/public_profile_screen.dart';

import '../../support/fakes.dart';

Map<String, Object?> _profile({
  String? status,
  int friendCount = 3,
  bool blocked = false,
}) =>
    {
      'id': 'other',
      'name': 'Aziza',
      'registered_at': '2026-07-01T10:00:00Z',
      'observation_count': 1,
      'total_likes_received': 2,
      'comment_count': 3,
      'allow_public_activity_view': false,
      'is_blocked_by_viewer': blocked,
      'friend_count': friendCount,
      if (status != null) 'friendship_status': status,
    };

Map<String, Object?> _state(String status, int count) =>
    {'status': status, 'friend_count': count};

/// Parks a request until the test lets it answer, so the optimistic state
/// can be seen first.
class _Gate {
  Completer<void> _completer = Completer<void>();
  bool closed = false;

  Future<void> pass() => closed ? _completer.future : Future.value();
  void close() {
    closed = true;
    _completer = Completer<void>();
  }

  void open() => _completer.complete();
}

void main() {
  group('friend data parsing', () {
    test('profile friend fields, with old servers defaulting', () {
      final profile = UserPublicData.fromJson(_profile(status: 'request_sent'));
      expect(profile.friendCount, 3);
      expect(profile.friendshipStatus, FriendshipStatus.requestSent);
      final guest = UserPublicData.fromJson({
        'id': 'u2',
        'registered_at': '2026-07-01T10:00:00Z',
      });
      expect(guest.friendCount, 0);
      expect(guest.friendshipStatus, isNull);
      expect(
        UserProfileData.fromJson({
          'id': 'me',
          'email': 'me@example.com',
          'registered_at': '2026-07-01T10:00:00Z',
          'friend_count': 7,
        }).friendCount,
        7,
      );
    });

    test('every status maps both ways', () {
      expect(FriendshipStatus.fromJson('none'), FriendshipStatus.none);
      expect(FriendshipStatus.fromJson('request_received'),
          FriendshipStatus.requestReceived);
      expect(FriendshipStatus.fromJson('friends'), FriendshipStatus.friends);
      expect(FriendshipStatus.fromJson('something_new'), isNull);
    });

    test('friend endpoints use the documented paths', () async {
      final client = FakeApiClient()
        ..setHandler('POST', 'users/u1/friend-request',
            (_) => _state('request_sent', 0))
        ..setHandler('DELETE', 'users/u1/friend-request', (_) => null)
        ..setHandler('POST', 'users/u1/friend-request/accept',
            (_) => _state('friends', 1))
        ..setHandler('POST', 'users/u1/friend-request/decline',
            (_) => _state('none', 0))
        ..setHandler('DELETE', 'users/u1/friend', (_) => null)
        ..setHandler(
            'GET',
            'users/me/friends',
            (_) => {
                  'items': [
                    {
                      'id': 'f1',
                      'name': 'Bob',
                      'avatar_url': null,
                      'friends_since': '2026-10-01T10:00:00Z',
                    }
                  ],
                  'next_cursor': 'c2',
                  'limit': 50,
                })
        ..setHandler(
            'GET',
            'users/me/friend-requests',
            (_) => {
                  'items': [
                    {
                      'id': 'r1',
                      'name': 'Carol',
                      'requested_at': '2026-10-01T10:00:00Z',
                    }
                  ],
                  'limit': 50,
                });
      final api = MushukistanApi(client: client);
      expect((await api.sendFriendRequest('u1')).status,
          FriendshipStatus.requestSent);
      await api.cancelFriendRequest('u1');
      expect((await api.acceptFriendRequest('u1')).friendCount, 1);
      expect((await api.declineFriendRequest('u1')).status,
          FriendshipStatus.none);
      await api.removeFriend('u1');
      final friends = await api.listFriends();
      expect(friends.items.single.name, 'Bob');
      expect(friends.nextCursor, 'c2');
      final requests = await api.listFriendRequests();
      expect(requests.items.single.id, 'r1');
      expect(client.calls.last.queryParameters?['direction'], 'incoming');
      expect(client.calls.every((call) => call.authenticated), isTrue);
    });
  });

  group('friend count wording', () {
    test('Russian, Uzbek and English plurals', () {
      final ru = AppStrings.forLanguage(AppLanguage.russian);
      expect(ru.friendCount(1), '1 друг');
      expect(ru.friendCount(3), '3 друга');
      expect(ru.friendCount(5), '5 друзей');
      expect(ru.friendCount(11), '11 друзей');
      expect(ru.friendCount(21), '21 друг');
      final uz = AppStrings.forLanguage(AppLanguage.uzbek);
      expect(uz.friendCount(2), '2 ta doʻst');
      final en = AppStrings.forLanguage(AppLanguage.english);
      expect(en.friendCount(1), '1 friend');
      expect(en.friendCount(0), '0 friends');
    });
  });

  group('public profile friend button', () {
    Future<(FakeApiClient, ProviderContainer)> mount(
      WidgetTester tester, {
      String? status,
      bool authenticated = true,
      bool blocked = false,
      String viewerId = '11111111-1111-4111-8111-111111111111',
      int friendCount = 3,
      _Gate? gate,
      Object? sendError,
    }) async {
      tester.view.physicalSize = const Size(390, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var current = _profile(
          status: status, friendCount: friendCount, blocked: blocked);
      final client = FakeApiClient()
        ..setHandler('GET', 'users/other', (_) => current);
      Future<Object?> answer(String status, int count) async {
        await gate?.pass();
        current = _profile(status: status, friendCount: count);
        return _state(status, count);
      }

      client
        ..setHandler('POST', 'users/other/friend-request', (_) async {
          await gate?.pass();
          if (sendError != null) throw sendError;
          return answer('request_sent', friendCount);
        })
        ..setHandler('DELETE', 'users/other/friend-request', (_) async {
          await answer('none', friendCount);
          return null;
        })
        ..setHandler('POST', 'users/other/friend-request/accept',
            (_) => answer('friends', friendCount + 1))
        ..setHandler('POST', 'users/other/friend-request/decline',
            (_) => answer('none', friendCount))
        ..setHandler('DELETE', 'users/other/friend', (_) async {
          await answer('none', friendCount - 1);
          return null;
        });
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository(
          restoreResult: authenticated
              ? SessionRestoreSuccess(AuthSession.restored(
                  accessToken: 'token', user: testUser(id: viewerId)))
              : const SessionRestoreMissing(),
        )),
        googleIdentityTokenProvider.overrideWithValue(
          FakeGoogleIdentityTokenProvider(),
        ),
      ]);
      await container.read(authControllerProvider.notifier).restoreSession();
      final router = GoRouter(initialLocation: '/users/other', routes: [
        GoRoute(
          path: '/users/:userId',
          builder: (_, state) =>
              PublicProfileScreen(userId: state.pathParameters['userId']!),
        ),
        GoRoute(
          path: '/auth-required',
          builder: (_, state) => Scaffold(
              body: Text('Sign in: ${state.uri.queryParameters['reason']}')),
        ),
      ]);
      addTearDown(container.dispose);
      addTearDown(router.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      return (client, container);
    }

    Finder button(String name) => find.byKey(ValueKey('friend-button-$name'));

    testWidgets('a guest sees the count and is asked to sign in',
        (tester) async {
      final (client, _) = await mount(tester, authenticated: false);
      expect(find.text('3 friends'), findsOneWidget);
      await tester.tap(button('add'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in: friend'), findsOneWidget);
      expect(client.calls.where((call) => call.method == 'POST'), isEmpty);
    });

    testWidgets('no button on the own profile or for a blocked user',
        (tester) async {
      await mount(tester, viewerId: 'other');
      expect(find.text('3 friends'), findsOneWidget);
      expect(find.byKey(const ValueKey('friend-button-add')), findsNothing);
    });

    testWidgets('no button while the viewer blocks them', (tester) async {
      await mount(tester, status: 'none', blocked: true);
      expect(button('add'), findsNothing);
      expect(button('friends'), findsNothing);
    });

    testWidgets('add: shows Request sent at once, then the server answer',
        (tester) async {
      final gate = _Gate()..close();
      final (client, container) =
          await mount(tester, status: 'none', gate: gate);
      final revision = container.read(friendshipRevisionProvider);
      await tester.tap(button('add'));
      await tester.pump();
      // Optimistic: the request is still in flight.
      expect(button('sent'), findsOneWidget);
      gate.open();
      await tester.pumpAndSettle();
      expect(button('sent'), findsOneWidget);
      expect(
          client.calls.where((call) =>
              call.method == 'POST' &&
              call.path == 'users/other/friend-request'),
          hasLength(1));
      expect(container.read(friendshipRevisionProvider), revision + 1);
    });

    testWidgets('add fails: rolls back and explains the limit',
        (tester) async {
      await mount(
        tester,
        status: 'none',
        sendError: const MushukistanApiException(
          kind: ApiFailureKind.server,
          code: 'FRIEND_REQUEST_RATE_LIMITED',
          message: 'Too many',
          statusCode: 429,
        ),
      );
      await tester.tap(button('add'));
      await tester.pumpAndSettle();
      expect(button('add'), findsOneWidget);
      expect(button('sent'), findsNothing);
      expect(
          find.text('You have sent a lot of friend requests. Try again later.'),
          findsOneWidget);
    });

    testWidgets('request sent: tap asks, then withdraws', (tester) async {
      final (client, _) = await mount(tester, status: 'request_sent');
      await tester.tap(button('sent'));
      await tester.pumpAndSettle();
      expect(find.text('Withdraw your friend request?'), findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(client.calls.where((call) => call.method == 'DELETE'), isEmpty);
      expect(button('sent'), findsOneWidget);

      await tester.tap(button('sent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw'));
      await tester.pumpAndSettle();
      expect(
          client.calls.where((call) =>
              call.method == 'DELETE' &&
              call.path == 'users/other/friend-request'),
          hasLength(1));
      expect(button('add'), findsOneWidget);
    });

    testWidgets('request received: accept makes friends and counts them',
        (tester) async {
      await mount(tester, status: 'request_received');
      expect(button('accept'), findsOneWidget);
      expect(button('decline'), findsOneWidget);
      await tester.tap(button('accept'));
      await tester.pumpAndSettle();
      expect(button('friends'), findsOneWidget);
      expect(find.text('4 friends'), findsOneWidget);
      expect(find.text('You are now friends'), findsOneWidget);
    });

    testWidgets('request received: decline goes back to Add friend',
        (tester) async {
      final (client, _) = await mount(tester, status: 'request_received');
      await tester.tap(button('decline'));
      await tester.pumpAndSettle();
      expect(button('add'), findsOneWidget);
      expect(find.text('Request declined'), findsOneWidget);
      expect(
          client.calls.where(
              (call) => call.path == 'users/other/friend-request/decline'),
          hasLength(1));
    });

    testWidgets('friends: tap asks, then removes and lowers the count',
        (tester) async {
      final (client, _) = await mount(tester, status: 'friends');
      await tester.tap(button('friends'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from friends?'), findsOneWidget);
      expect(find.text('We will not tell them.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(
          client.calls.where((call) =>
              call.method == 'DELETE' && call.path == 'users/other/friend'),
          hasLength(1));
      expect(button('add'), findsOneWidget);
      expect(find.text('2 friends'), findsOneWidget);
    });

    testWidgets('a failed removal puts the friendship back', (tester) async {
      final (client, _) = await mount(tester, status: 'friends');
      client.setHandler('DELETE', 'users/other/friend',
          (_) => throw StateError('offline'));
      await tester.tap(button('friends'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(button('friends'), findsOneWidget);
      expect(find.text('3 friends'), findsOneWidget);
      expect(find.text('Could not save. Try again.'), findsOneWidget);
    });
  });

  group('FriendsScreen', () {
    Future<FakeApiClient> mount(
      WidgetTester tester, {
      List<Map<String, Object?>> friends = const [],
      List<Map<String, Object?>> requests = const [],
    }) async {
      var currentFriends = [...friends];
      var currentRequests = [...requests];
      final client = FakeApiClient()
        ..setHandler('GET', 'users/me/friends',
            (_) => {'items': currentFriends, 'limit': 50})
        ..setHandler('GET', 'users/me/friend-requests',
            (_) => {'items': currentRequests, 'limit': 50})
        ..setHandler('POST', 'users/r1/friend-request/accept', (_) {
          currentRequests = [];
          currentFriends = [
            {
              'id': 'r1',
              'name': 'Carol',
              'friends_since': '2026-10-02T10:00:00Z',
            },
            ...currentFriends,
          ];
          return _state('friends', 1);
        })
        ..setHandler('DELETE', 'users/f1/friend', (_) {
          currentFriends =
              currentFriends.where((item) => item['id'] != 'f1').toList();
          return null;
        });
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FriendsScreen()),
      ));
      await tester.pumpAndSettle();
      return client;
    }

    testWidgets('empty: says how to add a friend', (tester) async {
      await mount(tester);
      expect(find.text('Friend requests'), findsNothing);
      expect(find.text('No friends yet. You can add a friend from their profile.'),
          findsOneWidget);
    });

    testWidgets('accepting a request moves the person to the friends',
        (tester) async {
      final client = await mount(tester, requests: [
        {
          'id': 'r1',
          'name': 'Carol',
          'requested_at': '2026-10-01T10:00:00Z',
        }
      ]);
      expect(find.text('Friend requests'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('friend-request-accept-r1')));
      await tester.pumpAndSettle();
      expect(client.calls.any((call) => call.method == 'POST'), isTrue);
      expect(find.text('Friend requests'), findsNothing);
      expect(find.byKey(const ValueKey('friend-r1')), findsOneWidget);
    });

    testWidgets('removing a friend asks first', (tester) async {
      final client = await mount(tester, friends: [
        {
          'id': 'f1',
          'name': 'Bob',
          'friends_since': '2026-10-01T10:00:00Z',
        }
      ]);
      expect(find.text('Bob'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('friend-remove-f1')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(client.calls.where((call) => call.method == 'DELETE'),
          hasLength(1));
      expect(find.text('Bob'), findsNothing);
      expect(find.text('Removed from friends'), findsOneWidget);
    });
  });
}
