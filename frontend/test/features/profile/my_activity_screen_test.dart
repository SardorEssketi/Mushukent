import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/my_activity_screen.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/profile_screen.dart';

import '../../support/fakes.dart';

const _empty = {'items': <Object?>[], 'next_cursor': null, 'limit': 50};

Map<String, Object?> _post(String id, String kind) => {
      'id': id,
      'kind': kind,
      'cat': {'id': 'cat-$id', 'status': 'unknown', 'name': 'Cat $id'},
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'description': 'Post $id',
      'location': null,
      'created_at': '2026-11-01T00:00:00Z',
      'like_count': 0,
      'comment_count': 0,
      'author': {'id': testUser().id, 'name': 'Sardor'},
    };

Map<String, Object?> _lostPet() => {
      'id': 'pet-1',
      'pet_name': 'Mittens',
      'author': {'id': testUser().id, 'name': 'Sardor'},
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
      'created_at': '2026-09-28T09:00:00Z',
      'is_resolved': false,
      'comment_count': 0,
    };

Map<String, Object?> _topic() => {
      'id': 'topic-1',
      'category': 'health',
      'title': 'My cat sneezes',
      'preview': 'Since Monday.',
      'author': {'id': testUser().id, 'name': 'Sardor'},
      'photo_count': 0,
      'is_pinned': false,
      'reply_count': 2,
      'last_activity_at': '2026-11-02T00:00:00Z',
      'created_at': '2026-11-01T00:00:00Z',
    };

class _Backend {
  final client = FakeApiClient();

  /// GET paths in the order they were requested.
  List<String> get loads => [
        for (final call in client.calls)
          if (call.method == 'GET') _label(call)
      ];

  static String _label(ApiCall call) => call.path.endsWith('/posts')
      ? 'posts:${call.queryParameters?['kind']}'
      : call.path;
}

Future<(_Backend, GoRouter)> _mount(WidgetTester tester,
    {String initialLocation = '/profile/activity',
    bool openFirstWithItems = false,
    bool withPosts = true,
    bool withLostPet = false,
    bool withTopic = false}) async {
  tester.view.physicalSize = const Size(800, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final backend = _Backend();
  backend.client
    ..setHandler('GET', 'users/${testUser().id}/posts', (call) {
      final kind = call.queryParameters?['kind'] as String?;
      return {
        'items': [
          if (withPosts)
            for (var i = 0; i < 30; i++)
              _post('$kind-$i', kind ?? 'observation')
        ],
        'next_cursor': null,
        'limit': 50,
      };
    })
    ..setHandler(
        'GET',
        'lost-pets/mine',
        (_) => withLostPet
            ? {
                'items': [_lostPet()],
                'next_cursor': null,
                'limit': 50,
              }
            : _empty)
    ..setHandler('GET', 'adoption-posts/mine', (_) => _empty)
    ..setHandler('GET', 'forum/topics', (call) {
      // UX-01: the tab asks for the user's own topics only.
      expect(call.queryParameters?['mine'], true);
      return {
        'items': [if (withTopic) _topic()],
        'next_cursor': null,
        'limit': 20,
      };
    });
  final container = ProviderContainer(overrides: [
    authRepositoryProvider.overrideWithValue(FakeAuthRepository(
      restoreResult: SessionRestoreSuccess(
        AuthSession.restored(accessToken: 'token', user: testUser()),
      ),
    )),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    mushukistanApiProvider
        .overrideWithValue(MushukistanApi(client: backend.client)),
    profileMeProvider.overrideWith((ref) async => UserProfileData(
          id: testUser().id,
          email: 'owner@example.com',
          registeredAt: DateTime.utc(2026, 7, 1),
          observationCount: 1,
          totalLikesReceived: 0,
          commentCount: 0,
          name: 'Sardor',
        )),
  ]);
  addTearDown(container.dispose);
  await container.read(authControllerProvider.notifier).restoreSession();
  // Same shape as the app: old routes redirect to the tab screen.
  final router = GoRouter(initialLocation: initialLocation, routes: [
    GoRoute(
      path: '/profile',
      builder: (_, __) => const ProfileScreen(),
      routes: [
        GoRoute(
          path: 'activity',
          builder: (_, state) => MyActivityScreen(
            initialTab:
                MyActivityTab.fromQuery(state.uri.queryParameters['tab']),
            openFirstWithItems: openFirstWithItems &&
                state.uri.queryParameters['tab'] == null,
          ),
        ),
        for (final (path, tab) in [
          ('cat-posts', MyActivityTab.cats),
          ('needs-help-posts', MyActivityTab.needsHelp),
          ('lost-pets', MyActivityTab.lostPets),
          ('adoption-posts', MyActivityTab.rehoming),
        ])
          GoRoute(path: path, redirect: (_, __) => tab.location),
      ],
    ),
    GoRoute(
      path: '/posts/:postId',
      builder: (_, state) =>
          Scaffold(body: Text('Post page ${state.pathParameters['postId']}')),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return (backend, router);
}

TabController _controller(WidgetTester tester) =>
    tester.widget<TabBar>(find.byType(TabBar)).controller!;

void main() {
  testWidgets('opened without a tab, it moves to the first tab with items',
      (tester) async {
    // QA P25: someone with only a lost-pet report landed on "no cat posts yet".
    await _mount(tester,
        openFirstWithItems: true, withPosts: false, withLostPet: true);
    expect(_controller(tester).index, MyActivityTab.lostPets.index);
  });

  testWidgets('with only a forum topic it opens the Forum tab', (tester) async {
    await _mount(tester,
        openFirstWithItems: true, withPosts: false, withTopic: true);
    expect(_controller(tester).index, MyActivityTab.forum.index);
    await tester.pumpAndSettle();
    expect(find.text('My cat sneezes'), findsOneWidget);
  });

  testWidgets('?tab=forum lists own topics, or says there are none',
      (tester) async {
    final (backend, _) = await _mount(tester,
        initialLocation: '/profile/activity?tab=forum', withTopic: false);
    expect(_controller(tester).index, MyActivityTab.forum.index);
    expect(find.text('You haven’t started any topics yet.'), findsOneWidget);
    expect(backend.loads, contains('forum/topics'));
  });

  testWidgets('an explicit tab is kept even when it is empty', (tester) async {
    await _mount(tester,
        initialLocation: '/profile/activity?tab=cats',
        openFirstWithItems: true,
        withPosts: false,
        withLostPet: true);
    expect(_controller(tester).index, 0);
  });

  testWidgets('with nothing anywhere it stays on the first tab',
      (tester) async {
    await _mount(tester, openFirstWithItems: true, withPosts: false);
    expect(_controller(tester).index, 0);
  });

  testWidgets('the profile row opens Your activities on the Cats tab',
      (tester) async {
    final (backend, _) = await _mount(tester, initialLocation: '/profile');
    // The profile loads only its open tab; the others wait until chosen.
    const profileLoads = ['posts:observation'];
    expect(backend.loads, profileLoads);
    await tester.tap(find.byKey(const ValueKey('profile-my-activity-row')));
    await tester.pumpAndSettle();
    expect(find.byType(MyActivityScreen), findsOneWidget);
    for (final label in ['Cats', 'Needs help', 'Lost', 'Rehoming']) {
      expect(find.widgetWithText(Tab, label), findsOneWidget);
    }
    expect(_controller(tester).index, 0);
    expect(find.text('Cat observation-0'), findsOneWidget);
    // Opening the screen loads nothing more: the Cats tab reuses the list the
    // profile loaded, and the other tabs wait until they are opened.
    expect(backend.loads, profileLoads);
  });

  testWidgets('tabs switch lists and each loads only when first opened',
      (tester) async {
    final (backend, _) = await _mount(tester);
    expect(backend.loads, ['posts:observation']);

    await tester.tap(find.widgetWithText(Tab, 'Needs help'));
    await tester.pumpAndSettle();
    expect(find.text('Cat needs_help-0'), findsOneWidget);
    expect(backend.loads, ['posts:observation', 'posts:needs_help']);

    await tester.tap(find.widgetWithText(Tab, 'Lost'));
    await tester.pumpAndSettle();
    expect(find.text('No lost pets yet.'), findsOneWidget);
    expect(backend.loads.last, 'lost-pets/mine');
    expect(backend.loads, isNot(contains('adoption-posts/mine')));

    await tester.tap(find.widgetWithText(Tab, 'Rehoming'));
    await tester.pumpAndSettle();
    expect(find.text('No rehoming posts yet.'), findsOneWidget);

    // Coming back does not load again: the tab kept its list.
    final loads = backend.loads.length;
    await tester.tap(find.widgetWithText(Tab, 'Cats'));
    await tester.pumpAndSettle();
    expect(find.text('Cat observation-0'), findsOneWidget);
    expect(backend.loads.length, loads);
  });

  testWidgets('the post tabs list compact rows that open the post',
      (tester) async {
    // Polish item 12: the Cats and Needs help tabs showed full feed cards
    // while the other tabs showed compact rows.
    await _mount(tester);
    expect(find.byType(FeedPostCard), findsNothing);
    final row = find.byKey(const ValueKey('my-activity-post-observation-0'));
    expect(row, findsOneWidget);
    expect(tester.getSize(row).height, lessThan(100));
    // Thumbnail-sized row: name, then the date and the start of the text.
    expect(find.descendant(of: row, matching: find.text('Cat observation-0')),
        findsOneWidget);
    expect(
        find.descendant(
            of: row, matching: find.textContaining('Post observation-0')),
        findsOneWidget);
    expect(
        find.descendant(
            of: row, matching: find.byIcon(Icons.chevron_right_rounded)),
        findsOneWidget);
    // The card's own actions are on the post page, which the row opens.
    expect(find.byTooltip('Like'), findsNothing);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Post page observation-0'), findsOneWidget);
  });

  testWidgets('a tab keeps its scroll position', (tester) async {
    await _mount(tester);
    Finder catsList() => find
        .descendant(
            of: find.byKey(const ValueKey('my-activity-page-cats')),
            matching: find.byType(Scrollable))
        .first;
    await tester.drag(catsList(), const Offset(0, -1500));
    await tester.pumpAndSettle();
    final offset = tester.state<ScrollableState>(catsList()).position.pixels;
    expect(offset, greaterThan(500));

    await tester.tap(find.widgetWithText(Tab, 'Needs help'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Cats'));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(catsList()).position.pixels, offset);
  });

  testWidgets('pull to refresh reloads the open tab', (tester) async {
    final (backend, _) = await _mount(tester);
    await tester.fling(
        find.text('Cat observation-0'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(backend.loads, ['posts:observation', 'posts:observation']);
  });

  for (final (path, index, shown) in [
    ('/profile/cat-posts', 0, 'Cat observation-0'),
    ('/profile/needs-help-posts', 1, 'Cat needs_help-0'),
    ('/profile/lost-pets', 2, 'No lost pets yet.'),
    ('/profile/adoption-posts', 3, 'No rehoming posts yet.'),
    ('/profile/activity?tab=unknown', 0, 'Cat observation-0'),
  ]) {
    testWidgets('$path opens tab $index', (tester) async {
      final (backend, router) = await _mount(tester, initialLocation: path);
      expect(find.byType(MyActivityScreen), findsOneWidget);
      expect(_controller(tester).index, index);
      expect(find.text(shown), findsOneWidget);
      // Only the opened tab loaded.
      expect(backend.loads, hasLength(1));
      if (index != 0 || path.contains('cat-posts')) {
        expect(router.routerDelegate.currentConfiguration.uri.path,
            '/profile/activity');
      }
    });
  }

  testWidgets('a post change reloads the opened tabs', (tester) async {
    final (backend, _) = await _mount(tester);
    await tester.tap(find.widgetWithText(Tab, 'Lost'));
    await tester.pumpAndSettle();
    final before = backend.loads.length;
    final container = ProviderScope.containerOf(
        tester.element(find.byType(MyActivityScreen)));
    container.read(postMutationRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    final reloaded = backend.loads.sublist(before);
    expect(reloaded, containsAll(['posts:observation', 'lost-pets/mine']));
  });
}
