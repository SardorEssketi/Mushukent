import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/about_account_screen.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/profile_screen.dart';

import '../../support/fakes.dart';

/// QA P19: the final "Delete account" button is disabled for 5 seconds (UI_UX, account
/// deletion) and nothing is sent before it is pressed.
void main() {
  testWidgets('the final delete button unlocks only after 5 seconds',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = FakeApiClient();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
        profileMeProvider.overrideWith((ref) async => UserProfileData.fromJson({
              'id': 'user-one',
              'email': 'private@example.com',
              'name': 'Amina',
              'registered_at': '2026-01-01T00:00:00Z',
              'observation_count': 0,
              'total_likes_received': 0,
              'comment_count': 0,
            })),
      ],
      child: const MaterialApp(home: AboutAccountScreen()),
    ));
    await tester.pumpAndSettle();
    // QA P22: the registration date uses the app's date style, as posts do.
    expect(find.text('Jan 1, 2026'), findsOneWidget);
    expect(find.text('2026-01-01'), findsNothing);
    // The row has a one-line hint; the dialog says what is deleted.
    expect(find.text('Permanent, after you confirm'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    FilledButton button() => tester.widget<FilledButton>(find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    expect(button().onPressed, isNull);
    expect(find.text('Delete account (5)'), findsOneWidget);
    for (final left in [4, 3, 2, 1]) {
      await tester.pump(const Duration(seconds: 1));
      expect(button().onPressed, isNull, reason: '$left s left');
      expect(find.text('Delete account ($left)'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(button().onPressed, isNotNull);
    expect(client.calls, isEmpty);
  });
}
