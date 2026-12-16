// Design B: the user's own profile shows a tab per publication type with its
// count, over a three-column photo grid built from the existing "my ..." lists.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/profile_screen.dart';
import 'package:mushukistan_frontend/features/profile/presentation/widgets/profile_components.dart';
import 'package:mushukistan_frontend/features/profile/presentation/widgets/profile_publications.dart';

import '../../support/fakes.dart';

Map<String, Object?> _post(String id, String kind, {String? catName}) => {
      'id': id,
      'kind': kind,
      'cat': {'id': 'cat-$id', 'name': catName, 'status': 'unknown'},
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

FakeApiClient? _lastClient;

const _empty = {'items': <Object>[], 'next_cursor': null, 'limit': 50};

Future<FakeApiClient> _mount(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  int cats = 2,
  String? nextCursor,
  bool failRehoming = false,
  AppLanguage? language,
  ThemeData? theme,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = FakeApiClient()
    ..setHandler('GET', 'users/${testUser().id}/posts', (call) {
      final kind = call.queryParameters?['kind'] as String?;
      return {
        'items': [
          if (kind == 'observation')
            for (var i = 0; i < cats; i++)
              _post('cat-$i', 'observation', catName: i == 0 ? 'Momiq' : null),
        ],
        'next_cursor': kind == 'observation' ? nextCursor : null,
        'limit': 50,
      };
    })
    ..setHandler('GET', 'lost-pets/mine', (_) {
      return {
        'items': [_lostPet()],
        'next_cursor': null,
        'limit': 50,
      };
    })
    ..setHandler('GET', 'adoption-posts/mine', (_) {
      if (failRehoming) throw StateError('offline');
      return _empty;
    });
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(client),
    authRepositoryProvider.overrideWithValue(FakeAuthRepository(
      restoreResult: SessionRestoreSuccess(
        AuthSession.restored(accessToken: 'token', user: testUser()),
      ),
    )),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    profileMeProvider.overrideWith((ref) async => UserProfileData(
          id: testUser().id,
          email: 'owner@example.com',
          registeredAt: DateTime.utc(2026, 7, 1),
          observationCount: cats,
          totalLikesReceived: 128,
          commentCount: 7,
          name: 'Dilnoza',
          bio: 'Feeding the cats of Mirabad in the evenings. Write to me if '
              'you need a temporary home for a cat.',
        )),
    if (language != null) appLanguageProvider.overrideWith((ref) => language),
  ]);
  addTearDown(container.dispose);
  await container.read(authControllerProvider.notifier).restoreSession();
  Widget page(String label) => Scaffold(body: Builder(builder: (context) {
        return Text('$label ${GoRouterState.of(context).uri}');
      }));
  final router = GoRouter(initialLocation: '/profile', routes: [
    GoRoute(
      path: '/profile',
      builder: (_, __) => const ProfileScreen(),
      routes: [
        GoRoute(path: 'activity', builder: (_, __) => page('Activity')),
      ],
    ),
    GoRoute(path: '/posts/:id', builder: (_, __) => page('Post')),
    GoRoute(path: '/lost-pets/:id', builder: (_, __) => page('Lost pet')),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      routerConfig: router,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  _lastClient = client;
  return client;
}

void main() {
  testWidgets('each type has a tab; only the open tab is loaded and counted',
      (tester) async {
    final client = await _mount(tester);
    for (final label in ['Cats 2', 'Needs help', 'Lost', 'Rehoming']) {
      expect(find.widgetWithText(Tab, label), findsOneWidget);
    }
    // Opening the profile asks for the first tab's list only.
    final kinds = [
      for (final call in client.calls)
        if (call.path == 'users/${testUser().id}/posts')
          call.queryParameters?['kind'],
    ];
    expect(kinds, ['observation']);
    expect(client.calls.where((call) => call.path == 'lost-pets/mine'), isEmpty);
    expect(client.calls.where((call) => call.path == 'adoption-posts/mine'),
        isEmpty);
    // The first tab is open: one tile per cat post, three columns.
    final tiles = find.byType(ProfilePublicationTile);
    expect(tiles, findsNWidgets(2));
    final first = tester.getRect(tiles.at(0));
    final second = tester.getRect(tiles.at(1));
    expect(first.top, second.top);
    expect(second.left - first.right, ProfilePublicationGrid.gap);
    // Matted tiles inside the 16 px side padding, 8 px apart.
    expect(first.width,
        moreOrLessEquals((390 - 2 * 16 - 2 * 8) / 3, epsilon: 0.01));
    expect(first.height, moreOrLessEquals(first.width, epsilon: 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tile without a photo shows an icon and the title',
      (tester) async {
    await _mount(tester);
    // The test photo address does not load, so the neutral tile is shown.
    expect(find.text('Momiq'), findsOneWidget);
    expect(find.text('Unnamed cat'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(ProfilePublicationTile).first,
            matching: find.byIcon(Icons.pets_outlined)),
        findsOneWidget);
  });

  testWidgets('a tile opens the detail page of its type', (tester) async {
    await _mount(tester);
    await tester.tap(find.byKey(const ValueKey('profile-publication-cat-0')));
    await tester.pumpAndSettle();
    expect(find.text('Post /posts/cat-0'), findsOneWidget);
  });

  testWidgets('another tab shows its own list and route', (tester) async {
    await _mount(tester);
    final client = _lastClient!;
    int loads() =>
        client.calls.where((call) => call.path == 'lost-pets/mine').length;
    expect(loads(), 0);
    await tester.tap(find.widgetWithText(Tab, 'Lost'));
    await tester.pumpAndSettle();
    // The tab loads when first chosen, then shows its count.
    expect(loads(), 1);
    expect(find.widgetWithText(Tab, 'Lost 1'), findsOneWidget);
    expect(find.byType(ProfilePublicationTile), findsOneWidget);
    expect(find.text('Mittens'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-publication-pet-1')));
    await tester.pumpAndSettle();
    expect(find.text('Lost pet /lost-pets/pet-1'), findsOneWidget);
  });

  testWidgets('an empty tab says so; a failed tab can be retried',
      (tester) async {
    final client = await _mount(tester, failRehoming: true);
    await tester.tap(find.widgetWithText(Tab, 'Needs help'));
    await tester.pumpAndSettle();
    expect(find.text('No “Cat needs help” posts yet.'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Needs help 0'), findsOneWidget);

    // No count is shown for a list that did not load.
    // In the test font the tabs do not fit side by side, so they scroll.
    await tester.ensureVisible(find.widgetWithText(Tab, 'Rehoming'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Rehoming'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load this section'), findsOneWidget);
    int loads() =>
        client.calls.where((call) => call.path == 'adoption-posts/mine').length;
    final before = loads();
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(loads(), before + 1);
  });

  testWidgets('a long list shows three rows and opens the full list',
      (tester) async {
    await _mount(tester, cats: 12, nextCursor: 'next');
    // More pages on the server: the count is a lower bound.
    expect(find.widgetWithText(Tab, 'Cats 12+'), findsOneWidget);
    expect(find.byType(ProfilePublicationTile),
        findsNWidgets(ProfilePublicationTabs.previewCount));
    final seeAll = find.byKey(const ValueKey('profile-publications-see-all'));
    await tester.ensureVisible(seeAll);
    await tester.pumpAndSettle();
    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    expect(find.text('Activity /profile/activity?tab=cats'), findsOneWidget);
  });

  for (final language in AppLanguage.values) {
    for (final dark in [false, true]) {
      testWidgets(
          'no overflow at 360 dp, text scale 1.3: ${language.name}'
          '${dark ? ' dark' : ''}', (tester) async {
        await _mount(
          tester,
          size: const Size(360, 740),
          language: language,
          theme: dark ? AppTheme.dark : AppTheme.light,
          textScale: 1.3,
          cats: 12,
          nextCursor: 'next',
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(ProfilePublicationTile),
            findsNWidgets(ProfilePublicationTabs.previewCount));
        // Every row under the grid is reachable by scrolling.
        final logout = find.byKey(const ValueKey('profile-logout'));
        await tester.scrollUntilVisible(logout, 300,
            scrollable: find.byType(Scrollable).first);
        expect(logout, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
