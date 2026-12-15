import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/posts/presentation/screens/post_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/widgets/publication_detail_parts.dart';

import '../../support/fakes.dart';

final _owner = MushukistanUser(
  id: 'owner-1',
  registeredAt: DateTime.utc(2026, 1, 1),
);

Map<String, Object?> _post({
  String kind = 'observation',
  String? name,
  bool located = false,
}) =>
    {
      'id': 'post-1',
      'cat': {'id': 'cat-1', 'status': 'unknown', 'name': name},
      'author': {'id': 'owner-1', 'name': 'Amina'},
      'photo_url': 'https://example.com/cat.jpg',
      'photo_urls': ['https://example.com/cat.jpg'],
      'location': located ? {'latitude': 41.31, 'longitude': 69.28} : null,
      'description': kind == 'needs_help' ? 'Injured paw' : null,
      'kind': kind,
      'created_at': '2026-10-01T00:00:00Z',
      'like_count': 3,
      'comment_count': 2,
      'is_liked_by_me': false,
    };

Future<(FakeApiClient, GoRouter)> _mount(
  WidgetTester tester, {
  String kind = 'observation',
  String? name,
  bool located = false,
  bool moderator = false,
  String? viewerId,
  ThemeData? theme,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = FakeApiClient();
  client.setHandler('GET', 'posts/post-1',
      (_) => _post(kind: kind, name: name, located: located));
  client.setHandler('GET', 'posts/post-1/comments',
      (_) => {'items': <Object>[], 'next_cursor': null, 'limit': 20});
  client.setHandler(
      'POST', 'posts/post-1/likes', (_) => {'liked': true, 'like_count': 4});
  client.setHandler('DELETE', 'posts/post-1', (_) => null);
  client.setHandler('DELETE', 'moderation/posts/post-1', (_) => null);
  final user = MushukistanUser(
    id: moderator ? 'moderator-1' : (viewerId ?? _owner.id),
    registeredAt: _owner.registeredAt,
    isModerator: moderator,
  );
  final router = GoRouter(initialLocation: '/feed', routes: [
    GoRoute(
      path: '/feed',
      builder: (_, __) => const Scaffold(body: Text('Feed destination')),
    ),
    GoRoute(
      path: '/posts/:id',
      builder: (_, __) => const PostDetailScreen(postId: 'post-1'),
    ),
    GoRoute(
      path: '/posts/:id/edit',
      builder: (_, __) => const Scaffold(body: Text('Edit destination')),
    ),
    GoRoute(
      path: '/moderation/posts/:id/history',
      builder: (_, __) => const Scaffold(body: Text('History destination')),
    ),
    GoRoute(
      path: '/map',
      builder: (_, __) => const Scaffold(body: Text('Map destination')),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession(accessToken: 'test-token', user: user),
        ),
      )),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      currentUserProvider.overrideWith((ref) => user),
    ],
    child: MaterialApp.router(routerConfig: router, theme: theme),
  ));
  await tester.pumpAndSettle();
  router.push('/posts/post-1');
  await tester.pumpAndSettle();
  return (client, router);
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Post actions'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('unnamed Cat post has no generic title and no map action',
      (tester) async {
    await _mount(tester);
    // On a phone the photo leads, as on the other detail pages: no app bar
    // and no «Cat post» heading; the author is in the body.
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(PublicationPhotoBar), findsOneWidget);
    expect(find.byType(PublicationTitle), findsNothing);
    expect(find.text('Cat post'), findsNothing);
    expect(find.text('Unnamed cat'), findsNothing);
    expect(find.text('View on map'), findsNothing);
    expect(find.text('Likes'), findsNothing);
    // One compact engagement row; no always-visible management buttons.
    expect(find.byTooltip('Like'), findsOneWidget);
    expect(find.byTooltip('Comments'), findsOneWidget);
    expect(find.text('Edit post'), findsNothing);
    expect(find.text('Delete post'), findsNothing);
    expect(find.text('Amina'), findsOneWidget);
  });

  testWidgets('help post shows badge, callout and location action',
      (tester) async {
    await _mount(tester, kind: 'needs_help', located: true, moderator: true);
    // The status is said once, by the badge: no title repeats it.
    expect(find.text('CAT NEEDS HELP'), findsOneWidget);
    expect(find.text('Cat needs help'), findsNothing);
    expect(find.byType(PublicationTitle), findsNothing);
    expect(find.text('What help is needed'), findsOneWidget);
    expect(find.text('Injured paw'), findsOneWidget);
    expect(find.text('View on map'), findsOneWidget);
    await _openMenu(tester);
    expect(find.text('Post history'), findsOneWidget);
    expect(find.text('Remove as moderator'), findsOneWidget);
    expect(find.text('Edit post'), findsNothing);
    expect(find.text('Report'), findsOneWidget);
  });

  testWidgets('phone: the post page has the hero layout of the other pages',
      (tester) async {
    await _mount(tester, name: 'Snowball', viewerId: 'viewer-1');
    // Full-width photo from the top with the round buttons over it.
    expect(find.byType(AppBar), findsNothing);
    expect(tester.getRect(find.byType(PublicationGallery)),
        const Rect.fromLTWH(0, 0, 390, 390));
    final bar = find.byType(PublicationPhotoBar);
    expect(find.descendant(of: bar, matching: find.byTooltip('Back')),
        findsOneWidget);
    expect(
        find.descendant(
            of: bar, matching: find.byKey(const ValueKey('share-content'))),
        findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byTooltip('Post actions')),
        findsOneWidget);
    // The cat's name is the large title; a plain post has no status badge.
    final title = tester.widget<PublicationTitle>(find.byType(PublicationTitle));
    expect((title.title, title.display), ('Snowball', true));
    expect(find.byType(StatusBadge), findsNothing);
    // The author, with the date, is in the body under the photo.
    final author = find.byType(PublicationAuthorRow);
    expect(author, findsOneWidget);
    expect(tester.widget<PublicationAuthorRow>(author).showDate, isTrue);
    expect(find.descendant(of: author, matching: find.text('Amina')),
        findsOneWidget);
    expect(tester.getTopLeft(author).dy,
        greaterThan(tester.getBottomLeft(find.byType(PublicationGallery)).dy));
    expect(tester.getTopLeft(author).dy,
        lessThan(tester.getTopLeft(find.byTooltip('Like')).dy));
  });

  testWidgets('a named needs-help post is titled with the cat\'s name',
      (tester) async {
    await _mount(tester, kind: 'needs_help', name: 'Coal');
    final title = tester.widget<PublicationTitle>(find.byType(PublicationTitle));
    expect((title.title, title.display), ('Coal', true));
    expect(find.text('CAT NEEDS HELP'), findsOneWidget);
    expect(find.text('Cat needs help'), findsNothing);
    // The date stands next to the badge, not in the author row.
    expect(
        tester
            .widget<PublicationAuthorRow>(find.byType(PublicationAuthorRow))
            .showDate,
        isFalse);
  });

  testWidgets('wide screens keep the app bar, which names the kind of page',
      (tester) async {
    await _mount(tester, size: const Size(1280, 800));
    expect(find.byType(PublicationPhotoBar), findsNothing);
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.text('Cat post')),
        findsOneWidget);
    expect(find.byType(PublicationTitle), findsNothing);
    expect(find.byType(PublicationAuthorRow), findsOneWidget);
  });

  testWidgets('like toggles through the existing endpoint', (tester) async {
    final (client, _) = await _mount(tester, viewerId: 'viewer-1');
    expect(find.text('3'), findsOneWidget);
    int pageLoads() => client.calls
        .where((call) => call.method == 'GET' && call.path == 'posts/post-1')
        .length;
    final loadsBefore = pageLoads();
    await tester.tap(find.byTooltip('Like'));
    await tester.pumpAndSettle();
    expect(
        client.calls.where((call) =>
            call.method == 'POST' && call.path == 'posts/post-1/likes'),
        hasLength(1));
    expect(find.text('4'), findsOneWidget);
    expect(find.byTooltip('Unlike'), findsOneWidget);
    // The result is shown without reloading the page (APP-07).
    expect(pageLoads(), loadsBefore);
  });

  testWidgets('comments shortcut scrolls to the discussion', (tester) async {
    await _mount(tester, size: const Size(390, 600));
    await tester.tap(find.byTooltip('Comments'));
    await tester.pumpAndSettle();
    expect(find.text('No comments yet.'), findsOneWidget);
    expect(tester.getTopLeft(find.text('No comments yet.')).dy, lessThan(600));
  });

  testWidgets('owner menu offers edit and delete, never report',
      (tester) async {
    await _mount(tester);
    await _openMenu(tester);
    expect(find.text('Edit post'), findsOneWidget);
    expect(find.text('Delete post'), findsOneWidget);
    expect(find.text('Post history'), findsNothing);
    expect(find.text('Report'), findsNothing);
    await tester.tap(find.text('Edit post'));
    await tester.pumpAndSettle();
    expect(find.text('Edit destination'), findsOneWidget);
  });

  testWidgets('another user can only report', (tester) async {
    await _mount(tester, viewerId: 'viewer-1');
    await _openMenu(tester);
    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Edit post'), findsNothing);
    expect(find.text('Delete post'), findsNothing);
    expect(find.text('Remove as moderator'), findsNothing);
  });

  testWidgets('owner deletion confirms and calls the existing post endpoint',
      (tester) async {
    final (client, _) = await _mount(tester);
    await _openMenu(tester);
    await tester.tap(find.text('Delete post'));
    await tester.pumpAndSettle();
    expect(client.calls.where((call) => call.method == 'DELETE'), isEmpty);
    // The post confirmation, not the comment one.
    expect(find.text('This post will be removed.'), findsOneWidget);
    expect(find.text('This action cannot be undone.'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
        client.calls.where(
            (call) => call.method == 'DELETE' && call.path == 'posts/post-1'),
        hasLength(1));
    expect(find.text('Feed destination'), findsOneWidget);
  });

  testWidgets('moderator removal uses the moderation endpoint', (tester) async {
    final (client, _) = await _mount(tester, moderator: true);
    await _openMenu(tester);
    await tester.tap(find.text('Remove as moderator'));
    await tester.pumpAndSettle();
    // QA P9: a moderator says why; Delete is disabled until then.
    await tester.tap(find.byKey(const ValueKey('removal-reason-spam')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
        client.calls.where((call) =>
            call.method == 'DELETE' && call.path == 'moderation/posts/post-1'),
        hasLength(1));
  });

  testWidgets('located post opens the Map from its location row',
      (tester) async {
    await _mount(tester, located: true);
    await tester.tap(find.text('View on map'));
    await tester.pumpAndSettle();
    expect(find.text('Map destination'), findsOneWidget);
  });

  testWidgets('layout adapts without overflow across sizes and themes',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final size in const [
      Size(1440, 900),
      Size(800, 1000),
      Size(360, 640),
    ]) {
      await _mount(tester,
          size: size,
          kind: 'needs_help',
          located: true,
          theme: size.width == 360 ? ThemeData.dark() : ThemeData.light());
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.text('Injured paw'), findsOneWidget);
    }
  });
}
