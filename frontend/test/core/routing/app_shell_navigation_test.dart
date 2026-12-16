import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/navigation/settings_changes_guard.dart';
import 'package:mushukistan_frontend/core/navigation/tab_actions.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_shell_scaffold.dart';
import 'package:mushukistan_frontend/core/widgets/cat_head.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';

import '../../support/fakes.dart';

Map<String, Object?> _feedResponse() => {
      'items': List.generate(
          16,
          (index) => {
                'id': 'post-$index',
                'cat': {'id': 'cat-$index', 'name': 'Milo $index'},
                'author': {'id': 'author', 'name': 'Amina'},
                'photo_url': 'invalid:',
                'photo_urls': <Object?>[],
                'description': 'A neighborhood cat update',
                'created_at': '2026-09-01T10:00:00Z',
                'like_count': 0,
                'comment_count': 0,
                'is_liked_by_me': false,
              }),
      'next_cursor': null,
      'limit': 30,
    };

Future<(ProviderContainer, GoRouter)> _mount(
  WidgetTester tester, {
  String initialLocation = '/feed',
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  final apiClient = FakeApiClient()
    ..setHandler('GET', 'feed', (_) => _feedResponse());
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(apiClient),
    authRepositoryProvider.overrideWithValue(
      FakeAuthRepository(restoreResult: const SessionRestoreMissing()),
    ),
    googleIdentityTokenProvider.overrideWithValue(
      FakeGoogleIdentityTokenProvider(),
    ),
  ]);
  await container.read(authControllerProvider.notifier).restoreSession();

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShellScaffold(
          navigationShell: shell,
          location: state.uri.path,
        ),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/feed', builder: (_, __) => const FeedScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/map',
              builder: (_, __) => const Scaffold(body: Text('Map root')),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/add',
              builder: (_, __) => const Scaffold(body: Text('Add root')),
              routes: [
                GoRoute(
                  path: 'inner',
                  builder: (_, __) => const Scaffold(body: Text('Add inner')),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/forum',
              builder: (_, __) => const Scaffold(body: Text('Forum root')),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/profile',
              builder: (context, __) => Scaffold(
                body: Column(
                  children: [
                    const Text('Profile root'),
                    TextButton(
                      onPressed: () => context.push('/profile/edit'),
                      child: const Text('Open edit'),
                    ),
                  ],
                ),
              ),
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (_, __) =>
                      const Scaffold(body: Text('Edit profile')),
                ),
                GoRoute(
                  path: 'settings',
                  builder: (_, __) =>
                      const Scaffold(body: Text('Settings screen')),
                ),
              ],
            ),
          ]),
        ],
      ),
    ],
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router, theme: theme),
  ));
  await tester.pumpAndSettle();
  addTearDown(container.dispose);
  addTearDown(router.dispose);
  return (container, router);
}

Finder _tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );

/// The fill, the shape and the glyph colour of the Add button.
(Color?, ShapeBorder, Color?) _addButtonLook(WidgetTester tester) {
  final head = find.byKey(const ValueKey('nav-add-button'));
  final box = tester.widget<Container>(head);
  final glyph = tester.widget<Icon>(
      find.descendant(of: head, matching: find.byType(Icon)));
  final decoration = box.decoration! as ShapeDecoration;
  return (decoration.color, decoration.shape, glyph.color);
}

void main() {
  // «Соседи»: the Add button is a cat head in the accent fill with an ink plus,
  // in both themes, whether or not Add is open.
  for (final entry in {
    'light': AppTheme.light,
    'dark': AppTheme.dark,
  }.entries) {
    for (final size in const [Size(390, 844), Size(1440, 900)]) {
      final layout = size.width < 720 ? 'bottom bar' : 'rail';
      testWidgets(
          'Add button, ${entry.key} theme, $layout: accent cat head with an '
          'ink plus', (tester) async {
        final (_, router) = await _mount(tester,
            initialLocation: '/map', size: size, theme: entry.value);
        const look = (AppPalette.accent, CatHeadBorder(), AppPalette.ink);
        expect(_addButtonLook(tester), look);
        final hit = tester.getSize(find.byKey(const ValueKey('nav-add-button')));
        expect(hit.height, greaterThanOrEqualTo(44));

        router.go('/add');
        await tester.pumpAndSettle();
        expect(_addButtonLook(tester), look);
      });
    }
  }

  testWidgets('the active tab icon wiggles once, and not under reduced motion',
      (tester) async {
    final (_, router) = await _mount(tester, initialLocation: '/map');
    Finder turned() => find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byWidgetPredicate(
            (w) => w is Transform && w.transform.getRotation()[1] != 0));
    router.go('/profile');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(turned(), findsOneWidget);
    await tester.pumpAndSettle();
    expect(turned(), findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    router.go('/map');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(turned(), findsNothing);
  });

  testWidgets('tablet and desktop widths use a navigation rail',
      (tester) async {
    await _mount(tester, initialLocation: '/map', size: const Size(768, 1024));
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).extended,
        isFalse);
  });

  testWidgets('desktop rail is extended and switches tabs', (tester) async {
    final (_, router) = await _mount(tester,
        initialLocation: '/map', size: const Size(1440, 900));
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
    await tester.tap(find.descendant(
        of: find.byType(NavigationRail), matching: find.text('Profile')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/profile');
  });

  testWidgets(
      'desktop rail destinations and the Add cat head are labelled '
      'buttons with a selected state', (tester) async {
    final semantics = tester.ensureSemantics();
    final (_, router) = await _mount(tester,
        initialLocation: '/map', size: const Size(1280, 800));
    // The same labels as the bottom bar, Add included.
    const labels = ['Feed', 'Map', 'Add', 'Forum', 'Profile'];
    for (var i = 0; i < labels.length; i++) {
      final label = labels[i];
      final node = find.bySemanticsLabel('$label\nTab ${i + 1} of 5');
      expect(node, findsOneWidget, reason: label);
      expect(
        tester.getSemantics(node),
        containsSemantics(
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
          isSelected: label == 'Map',
        ),
        reason: label,
      );
    }

    final add = tester.getSemantics(find.bySemanticsLabel('Add\nTab 3 of 5'));
    tester.binding.pipelineOwner.semanticsOwner!
        .performAction(add.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/add');
    semantics.dispose();
  });

  testWidgets('Profile edit then Map then Profile returns to Profile root',
      (tester) async {
    final (_, router) = await _mount(tester, initialLocation: '/profile');
    await tester.tap(find.text('Open edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);

    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    expect(find.text('Map root'), findsOneWidget);
    await tester.tap(_tab('Profile'));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/profile');
    expect(find.text('Profile root'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);
  });

  testWidgets('Add inner route hides navigation and Add returns to its root',
      (tester) async {
    final (_, router) = await _mount(tester, initialLocation: '/add/inner');
    expect(find.text('Add inner'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    router.go('/map');
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    // Add is the square button without a text label; its name is the tooltip.
    await tester.tap(find.byTooltip('Add'));
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/add');
    expect(find.text('Add root'), findsOneWidget);
    expect(find.text('Add inner'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('Feed Map Feed reuses the root without losing scroll position',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final (container, router) = await _mount(tester);
    final feedState = tester.state(find.byType(FeedScreen));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    final scrollController = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    final scrollOffset = scrollController.offset;
    expect(scrollOffset, greaterThan(0));

    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    await tester.tap(_tab('Feed'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/feed');
    expect(tester.state(find.byType(FeedScreen)), same(feedState));
    expect(scrollController.offset, scrollOffset);
    expect(container.read(feedScrollToTopRequestsProvider), 0);

    await tester.tap(_tab('Feed'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(scrollController.offset, 0);
    expect(find.byType(FeedScreen), findsOneWidget);
  });

  testWidgets('Forum tab: entering and re-tapping signal the list (E2E-06)',
      (tester) async {
    final (container, router) = await _mount(tester);
    await tester.tap(_tab('Forum'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/forum');
    expect(container.read(forumTabEntriesProvider), 1);
    expect(container.read(forumScrollToTopRequestsProvider), 0);

    await tester.tap(_tab('Forum'));
    await tester.pumpAndSettle();
    expect(container.read(forumScrollToTopRequestsProvider), 1);
    expect(container.read(forumTabEntriesProvider), 1);
  });

  testWidgets('tab switching respects dirty Edit Profile confirmation',
      (tester) async {
    final (container, router) = await _mount(
      tester,
      initialLocation: '/profile/edit',
    );
    container.read(editProfileHasUnsavedChangesProvider.notifier).state = true;
    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/profile/edit');

    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/map');
  });

  testWidgets('tab switching still respects dirty Settings confirmation',
      (tester) async {
    final (container, router) = await _mount(
      tester,
      initialLocation: '/profile/settings',
    );
    var discarded = false;
    container.read(settingsHasUnsavedChangesProvider.notifier).state = true;
    container.read(settingsDiscardChangesProvider.notifier).state = () {
      discarded = true;
    };

    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/profile/settings');

    await tester.tap(_tab('Map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(discarded, isTrue);
    expect(router.routeInformationProvider.value.uri.path, '/map');
  });
}
