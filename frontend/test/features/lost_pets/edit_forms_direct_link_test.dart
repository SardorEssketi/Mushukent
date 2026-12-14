// Polish pass: an edit form opened by its address (a link, a refresh) has a
// back arrow that leads to the publication; the edit forms use the shared
// photo picker, persistent field labels and the shared counter rule.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/widgets/app_photo_picker.dart';
import 'package:mushukistan_frontend/features/adoption_posts/presentation/screens/adoption_post_edit_screen.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_edit_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/screens/post_edit_screen.dart';

import '../../support/fakes.dart';

const _pet = {
  'id': 'pet-1',
  'pet_name': 'Mittens',
  'author': {'id': 'owner-1', 'name': 'Owner'},
  'owner_phone_number': '+998 90 123 45 67',
  'contact_available': true,
  'photo_url': 'https://example.com/pet.jpg',
  'photo_urls': ['https://example.com/pet.jpg'],
  'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
  'created_at': '2026-09-28T09:00:00Z',
  'is_resolved': false,
  'comment_count': 0,
};

/// Mounts the app at [location], as a browser does for a pasted address:
/// nothing is underneath the page.
Future<void> _open(
  WidgetTester tester,
  String location, {
  FakeApiClient? client,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider
        .overrideWithValue(MushukistanApi(client: client ?? FakeApiClient())),
    authRepositoryProvider.overrideWithValue(FakeAuthRepository(
      restoreResult: SessionRestoreSuccess(AuthSession.restored(
        accessToken: 'token',
        user: testUser(id: '11111111-1111-4111-8111-111111111111'),
      )),
    )),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
  ]);
  addTearDown(container.dispose);
  GoRoute page(String path, Widget Function(GoRouterState state) build) =>
      GoRoute(path: path, builder: (_, state) => build(state));
  final router = GoRouter(initialLocation: location, routes: [
    for (final section in ['lost-pets', 'adoption-posts', 'posts'])
      page('/$section/:id',
          (state) => Scaffold(body: Text('Page ${state.uri.path}'))),
    page('/lost-pets/:id/edit',
        (state) => LostPetEditScreen(lostPetId: state.pathParameters['id']!)),
    page(
        '/adoption-posts/:id/edit',
        (state) => AdoptionPostEditScreen(
            adoptionPostId: state.pathParameters['id']!)),
    page('/posts/:id/edit',
        (state) => PostEditScreen(postId: state.pathParameters['id']!)),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

FakeApiClient _petClient() =>
    FakeApiClient()..setHandler('GET', 'lost-pets/pet-1', (_) => _pet);

void main() {
  for (final (location, parent) in [
    ('/lost-pets/pet-1/edit', '/lost-pets/pet-1'),
    ('/adoption-posts/ad-1/edit', '/adoption-posts/ad-1'),
    ('/posts/post-1/edit', '/posts/post-1'),
  ]) {
    testWidgets('$location opened by its address: the back arrow opens $parent',
        (tester) async {
      await _open(tester, location);
      expect(find.byType(BackButtonIcon), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.tap(find.byType(BackButtonIcon));
      await tester.pumpAndSettle();
      expect(find.text('Page $parent'), findsOneWidget);
    });
  }

  testWidgets('opened over the publication, the back arrow pops to it',
      (tester) async {
    await _open(tester, '/lost-pets/pet-1', client: _petClient());
    final context = tester.element(find.text('Page /lost-pets/pet-1'));
    final result = GoRouter.of(context).push<bool>('/lost-pets/pet-1/edit');
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Page /lost-pets/pet-1'), findsOneWidget);
    expect(await result, isNull);
  });

  testWidgets('the lost pet edit form uses the shared photo picker',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, '/lost-pets/pet-1/edit', client: _petClient());
    final picker = tester.widget<AppPhotoPicker>(find.byType(AppPhotoPicker));
    expect(picker.thumbnails, hasLength(1));
    expect(picker.keepAddTileWhenFull, isTrue);
    expect(picker.onRemove, isNull);
    // One tile replaces the photos; the wide button is gone.
    expect(
        find.byKey(const ValueKey('lost-pet-replace-photos')), findsOneWidget);
    expect(find.bySemanticsLabel('Replace photos'), findsOneWidget);
    expect(find.text('Replace'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Replace photos'), findsNothing);
    handle.dispose();
  });

  testWidgets('fields keep their labels and count only near the limit',
      (tester) async {
    await _open(tester, '/lost-pets/pet-1/edit', client: _petClient());
    // The labels stay while the fields have text.
    expect(find.widgetWithText(TextFormField, 'Mittens'), findsOneWidget);
    for (final label in [
      "Pet's name",
      'Additional information',
      'Phone number',
      'Telegram username',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    // "7/100" is not shown; the counter appears from 80% of the limit.
    expect(find.text('7/100'), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Mittens'), 'M' * 85);
    await tester.pump();
    expect(find.text('85/100'), findsOneWidget);
  });
}
