import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_back_button.dart';
import 'package:mushukistan_frontend/core/widgets/draft_leave_guard.dart';

/// A pushed page with the shared back button; [wrap] adds a leave guard.
Widget _page({Widget Function(Widget child)? wrap}) {
  final scaffold = Scaffold(
    appBar: AppBar(
      leading: const AppBackButton(fallbackLocation: '/forum'),
      title: const Text('New topic'),
    ),
    body: const Text('Form'),
  );
  return wrap == null ? scaffold : wrap(scaffold);
}

Future<GoRouter> _mount(
  WidgetTester tester, {
  required String initialLocation,
  Widget Function(Widget child)? wrap,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/forum',
        builder: (context, __) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/forum/new'),
            child: const Text('Open form'),
          ),
        ),
      ),
      GoRoute(path: '/forum/new', builder: (_, __) => _page(wrap: wrap)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

String _path(GoRouter router) => router.routeInformationProvider.value.uri.path;

void main() {
  testWidgets('with a page underneath it is the usual back button',
      (tester) async {
    final router = await _mount(tester, initialLocation: '/forum');
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    expect(find.text('Form'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('Form'), findsNothing);
    expect(find.text('Open form'), findsOneWidget);
    expect(_path(router), '/forum');
  });

  testWidgets(
      'a page opened by its address still shows it, and it opens the '
      'fallback', (tester) async {
    final router = await _mount(tester, initialLocation: '/forum/new');
    // Nothing is underneath: the default AppBar would show no back arrow.
    expect(router.canPop(), isFalse);
    expect(find.byType(BackButtonIcon), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(_path(router), '/forum');
    expect(find.text('Open form'), findsOneWidget);
    expect(find.text('Form'), findsNothing);
  });

  testWidgets('a leave guard still runs when a page is underneath',
      (tester) async {
    var asked = 0;
    final router = await _mount(
      tester,
      initialLocation: '/forum',
      wrap: (child) => PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) asked++;
        },
        child: child,
      ),
    );
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(asked, 1);
    expect(find.text('Form'), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets(
      'a draft guard on a page opened by its address is asked first, then '
      'the form closes to the fallback', (tester) async {
    var discarded = 0;
    final router = await _mount(
      tester,
      initialLocation: '/forum/new',
      wrap: (child) => DraftLeaveGuard(
        hasDraft: true,
        onDiscard: () => discarded++,
        keptMessage: 'Kept in drafts',
        fallbackLocation: '/forum',
        child: child,
      ),
    );

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    // The guard's question, not a silent jump away from the draft.
    expect(find.text('Kept in drafts'), findsOneWidget);
    expect(_path(router), '/forum/new');

    await tester.tap(find.byKey(const ValueKey('draft-leave-delete')));
    await tester.pumpAndSettle();

    expect(discarded, 1);
    expect(_path(router), '/forum');
    expect(find.text('Open form'), findsOneWidget);
  });

  testWidgets('a draft guard without a draft does not get in the way',
      (tester) async {
    final router = await _mount(
      tester,
      initialLocation: '/forum/new',
      wrap: (child) => DraftLeaveGuard(
        hasDraft: false,
        onDiscard: () {},
        keptMessage: 'Kept in drafts',
        fallbackLocation: '/forum',
        child: child,
      ),
    );

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();

    expect(find.text('Kept in drafts'), findsNothing);
    expect(_path(router), '/forum');
  });
}
