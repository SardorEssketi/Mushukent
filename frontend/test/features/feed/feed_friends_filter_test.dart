import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';

import '../../support/fakes.dart';

Future<(FakeApiClient, ProviderContainer)> _pumpFeed(
  WidgetTester tester, {
  required bool signedIn,
}) async {
  tester.view.physicalSize = const Size(640, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = FakeApiClient()
    ..setHandler(
        'GET', 'feed', (_) => {'items': <Object?>[], 'limit': 30});
  final repository = FakeAuthRepository(
    restoreResult: signedIn
        ? SessionRestoreSuccess(
            AuthSession.restored(accessToken: 'token', user: testUser()))
        : const SessionRestoreMissing(),
  );
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    authControllerProvider.overrideWith(
      (ref) => AuthController(
        repository,
        FakeGoogleIdentityTokenProvider(),
        reconnectBackoff: const <Duration>[],
      ),
    ),
  ]);
  addTearDown(container.dispose);
  await container.read(authControllerProvider.notifier).restoreSession();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: AppTheme.light, home: const FeedScreen()),
  ));
  await tester.pumpAndSettle();
  return (client, container);
}

Iterable<Object?> _filters(FakeApiClient client) => client.calls
    .where((call) => call.path == 'feed')
    .map((call) => call.queryParameters?['filter']);

void main() {
  testWidgets('guests have no Friends filter', (tester) async {
    await _pumpFeed(tester, signedIn: false);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Friends'), findsNothing);
  });

  testWidgets('signed in: the Friends filter loads the friends feed',
      (tester) async {
    final (client, _) = await _pumpFeed(tester, signedIn: true);
    expect(find.text('Friends'), findsOneWidget);
    await tester.ensureVisible(find.text('Friends'));
    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    expect(_filters(client), contains('friends'));
    expect(
      find.text('Posts and listings from your friends will appear here. '
          'You can add a friend from their profile.'),
      findsOneWidget,
    );
  });

  testWidgets('signing out on the Friends feed goes back to Recent',
      (tester) async {
    final (client, container) = await _pumpFeed(tester, signedIn: true);
    container.read(feedModeProvider.notifier).state = 'friends';
    await tester.pumpAndSettle();
    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(container.read(feedModeProvider), 'recent');
    expect(find.text('Friends'), findsNothing);
    final afterLogout = client.calls
        .where((call) => call.path == 'feed' && !call.authenticated)
        .map((call) => call.queryParameters?['filter']);
    expect(afterLogout, isNot(contains('friends')));
  });
}
