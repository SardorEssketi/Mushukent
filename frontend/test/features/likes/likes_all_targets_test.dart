// Likes on lost-pet and adoption posts, Forum topics, comments and Forum replies: the same
// optimistic heart as cat posts, with rollback, "already liked" as success, the sign-in gate for
// guests and one shared state per item.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/application/pending_like.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';
import 'package:mushukistan_frontend/features/forum/presentation/screens/forum_screen.dart';
import 'package:mushukistan_frontend/features/forum/presentation/screens/forum_topic_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/screens/post_detail_screen.dart';

import '../../support/fakes.dart';

const _offline = MushukistanApiException(
  kind: ApiFailureKind.network,
  code: 'NETWORK_ERROR',
  message: 'Offline',
);

Map<String, Object?> _page(List<Object?> items) =>
    {'items': items, 'next_cursor': null, 'limit': 30};

Map<String, Object?> _lost(String id, {int likes = 2, bool liked = false}) => {
      'item_type': 'lost_pet',
      'id': id,
      'pet_name': 'Lost Milo',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'last_seen_location': {'latitude': 41.3, 'longitude': 69.2},
      'is_resolved': false,
      'comment_count': 5,
      'like_count': likes,
      'is_liked_by_me': liked,
      'created_at': '2026-09-01T10:00:00Z',
    };

Map<String, Object?> _adoption(String id) => {
      'item_type': 'adoption',
      'id': id,
      'pet_name': 'Rehome Luna',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'is_resolved': false,
      'comment_count': 0,
      'like_count': 7,
      'is_liked_by_me': false,
      'created_at': '2026-09-01T10:00:00Z',
    };

Map<String, Object?> _topic(String id, {int likes = 1}) => {
      'id': id,
      'category': 'health',
      'title': 'My cat sneezes',
      'preview': 'Since Monday',
      'body': 'Since Monday, twice a day.',
      'author': {'id': 'author-1', 'name': 'Dilnoza'},
      'photo_count': 0,
      'photos': <Object?>[],
      'is_pinned': false,
      'reply_count': 1,
      'like_count': likes,
      'is_liked_by_me': false,
      'last_activity_at': '2026-12-02T11:00:00Z',
      'created_at': '2026-12-01T10:00:00Z',
    };

void _size(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ProviderContainer _container(FakeApiClient client, {bool signedIn = true}) {
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    authRepositoryProvider.overrideWithValue(FakeAuthRepository(
      restoreResult: signedIn
          ? SessionRestoreSuccess(AuthSession.restored(
              accessToken: 'token', user: testUser(id: 'viewer-1')))
          : const SessionRestoreMissing(),
    )),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    forumClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 2, 12)),
  ]);
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container,
  String initial,
) async {
  final router = GoRouter(initialLocation: initial, routes: [
    GoRoute(path: '/feed', builder: (_, __) => const FeedScreen()),
    GoRoute(path: '/forum', builder: (_, __) => const ForumScreen()),
    GoRoute(
      path: '/forum/topics/:id',
      builder: (_, state) =>
          ForumTopicDetailScreen(topicId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/posts/:id',
      builder: (_, state) =>
          PostDetailScreen(postId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/auth-required',
      builder: (_, state) => Scaffold(
          body: Text('Auth gate ${state.uri.queryParameters['reason']}')),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

int _calls(FakeApiClient client, String method, String path) => client.calls
    .where((call) => call.method == method && call.path == path)
    .length;

void main() {
  testWidgets('a lost-pet card likes at once and a failed unlike rolls back',
      (tester) async {
    _size(tester, 800, 1200);
    final pending = Completer<Object?>();
    final client = FakeApiClient()
      ..setHandler('GET', 'feed', (_) => _page([_lost('lost')]))
      ..setHandler('POST', 'lost-pets/lost/likes', (_) => pending.future)
      ..setHandler('DELETE', 'lost-pets/lost/likes', (_) => throw _offline);
    await _pump(tester, _container(client), '/feed');

    await tester.tap(find.byIcon(Icons.favorite_outline));
    await tester.pump();
    // Before the server answers.
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    // A second tap while the request runs does nothing.
    await tester.tap(find.byIcon(Icons.favorite));
    expect(_calls(client, 'POST', 'lost-pets/lost/likes'), 1);
    pending.complete({'liked': true, 'like_count': 3});
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pumpAndSettle();
    expect(_calls(client, 'DELETE', 'lost-pets/lost/likes'), 1);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"already liked" on an adoption card counts as liked',
      (tester) async {
    _size(tester, 800, 1200);
    final client = FakeApiClient()
      ..setHandler('GET', 'feed', (_) => _page([_adoption('adopt')]))
      ..setHandler(
          'POST',
          'adoption-posts/adopt/likes',
          (_) => throw const MushukistanApiException(
                kind: ApiFailureKind.conflict,
                code: 'ALREADY_LIKED',
                message: 'Already liked',
              ));
    await _pump(tester, _container(client), '/feed');

    await tester.tap(find.byIcon(Icons.favorite_outline));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a Forum topic in the list rolls back a failed like, then likes',
      (tester) async {
    _size(tester, 800, 1200);
    var fail = true;
    final client = FakeApiClient()
      ..setHandler(
          'GET',
          'forum/meta',
          (_) => {
                'categories': ['health'],
                'chat_url': null
              })
      ..setHandler('GET', 'forum/topics', (_) => _page([_topic('t1')]))
      ..setHandler('POST', 'forum/topics/t1/likes', (_) {
        if (fail) throw _offline;
        return {'liked': true, 'like_count': 2};
      });
    await _pump(tester, _container(client), '/forum');

    final like = find.bySemanticsLabel('Like, 1');
    expect(like, findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Like, 1'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    // Liking from the list does not open the topic.
    expect(find.byType(ForumTopicDetailScreen), findsNothing);

    fail = false;
    await tester.tap(find.bySemanticsLabel('Like, 1'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Unlike, 2'), findsOneWidget);
    expect(_calls(client, 'POST', 'forum/topics/t1/likes'), 2);
  });

  testWidgets('a topic page likes the topic and a reply', (tester) async {
    _size(tester, 800, 1400);
    final client = FakeApiClient()
      ..setHandler('GET', 'forum/topics/t1', (_) => _topic('t1', likes: 4))
      ..setHandler(
          'GET',
          'forum/topics/t1/comments',
          (_) => _page([
                {
                  'id': 'c1',
                  'forum_topic_id': 't1',
                  'content': 'Take her to the vet.',
                  'created_at': '2026-12-02T10:00:00Z',
                  'user': {'id': 'helper-1', 'name': 'Helper'},
                  'like_count': 0,
                  'is_liked_by_me': false,
                }
              ]))
      ..setHandler('POST', 'forum/topics/t1/likes',
          (_) => {'liked': true, 'like_count': 5})
      ..setHandler(
          'POST', 'comments/c1/likes', (_) => {'liked': true, 'like_count': 1});
    await _pump(tester, _container(client), '/forum/topics/t1');

    expect(find.bySemanticsLabel('Like, 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Like, 0'), findsOneWidget);
    // The topic's heart comes first, above the replies.
    await tester.tap(find.byIcon(Icons.favorite_outline).first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Unlike, 5'), findsOneWidget);

    await tester.ensureVisible(find.byIcon(Icons.favorite_outline));
    await tester.tap(find.byIcon(Icons.favorite_outline));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Unlike, 1'), findsOneWidget);
    expect(_calls(client, 'POST', 'comments/c1/likes'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guest liking a reply is sent to sign in and the like waits',
      (tester) async {
    _size(tester, 800, 1400);
    final client = FakeApiClient()
      ..setHandler('GET', 'forum/topics/t1', (_) => _topic('t1'))
      ..setHandler(
          'GET',
          'forum/topics/t1/comments',
          (_) => _page([
                {
                  'id': 'c1',
                  'forum_topic_id': 't1',
                  'content': 'Take her to the vet.',
                  'created_at': '2026-12-02T10:00:00Z',
                  'user': {'id': 'helper-1', 'name': 'Helper'},
                  'like_count': 3,
                }
              ]));
    final container = _container(client, signedIn: false);
    await _pump(tester, container, '/forum/topics/t1');

    expect(find.bySemanticsLabel('Like, 3'), findsOneWidget);
    // The reply's heart: the topic's comes first.
    await tester.ensureVisible(find.byIcon(Icons.favorite_outline).last);
    await tester.tap(find.byIcon(Icons.favorite_outline).last);
    await tester.pumpAndSettle();
    expect(find.text('Auth gate like'), findsOneWidget);
    final pending = container.read(pendingLikeProvider);
    expect(pending?.target, LikeTarget.comment);
    expect(pending?.postId, 'c1');
    expect(pending?.likeCount, 3);
    expect(client.calls.where((call) => call.method == 'POST'), isEmpty);
  });

  testWidgets('a post page likes at once and rolls back on failure',
      (tester) async {
    _size(tester, 390, 1600);
    final pending = Completer<Object?>();
    final client = FakeApiClient()
      ..setHandler(
          'GET',
          'posts/post-1',
          (_) => {
                'id': 'post-1',
                'cat': {'id': 'cat-1', 'status': 'unknown', 'name': 'Tom'},
                'author': {'id': 'owner-1', 'name': 'Amina'},
                'photo_url': 'https://example.com/cat.jpg',
                'photo_urls': ['https://example.com/cat.jpg'],
                'kind': 'observation',
                'created_at': '2026-10-01T00:00:00Z',
                'like_count': 3,
                'comment_count': 0,
                'is_liked_by_me': false,
              })
      ..setHandler('GET', 'posts/post-1/comments', (_) => _page([]))
      ..setHandler('POST', 'posts/post-1/views',
          (_) => {'view_count': 1, 'counted': true})
      ..setHandler('POST', 'posts/post-1/likes', (_) => pending.future);
    final container = _container(client);
    await _pump(tester, container, '/posts/post-1');

    await tester.tap(find.byIcon(Icons.favorite_outline_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(container.read(postLikeOverridesProvider)['post-1']?.likeCount, 4);

    pending.completeError(_offline);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_outline_rounded), findsOneWidget);
    expect(container.read(postLikeOverridesProvider)['post-1']?.liked, false);
    expect(container.read(postLikeOverridesProvider)['post-1']?.likeCount, 3);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
