import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/moderation/presentation/screens/post_history_screen.dart';

import '../../support/fakes.dart';

/// QA P14: an unedited post's history said "Постов пока нет." (no posts yet).
void main() {
  testWidgets('an empty edit history says the post was not edited',
      (tester) async {
    final client = FakeApiClient();
    client.setHandler(
        'GET', 'moderation/posts/post-1/history', (_) => <Object>[]);
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(client),
      currentUserProvider.overrideWithValue(testUser(isModerator: true)),
    ]);
    addTearDown(container.dispose);
    container.read(appLanguageProvider.notifier).state = AppLanguage.russian;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: PostHistoryScreen(postId: 'post-1')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Пост ещё не редактировали.'), findsOneWidget);
    expect(find.text('Постов пока нет.'), findsNothing);
  });
}
