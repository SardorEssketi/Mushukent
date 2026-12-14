import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/profile_screen.dart';

import '../../support/fakes.dart';

void main() {
  testWidgets('profile header has edit and settings; the support card opens',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(
            restoreResult: SessionRestoreSuccess(
              AuthSession.restored(
                accessToken: 'token-123',
                user: testUser(),
              ),
            ),
          ),
        ),
        googleIdentityTokenProvider.overrideWithValue(
          FakeGoogleIdentityTokenProvider(),
        ),
        profileMeProvider.overrideWith((ref) async {
          return UserProfileData(
            id: testUser().id,
            email: 'user@example.com',
            registeredAt: DateTime.utc(2026, 7, 1, 10),
            observationCount: 12,
            totalLikesReceived: 45,
            commentCount: 17,
            name: 'Sardor',
          );
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Moderation reports'), findsNothing);
    // Design B: the header carries Edit and Settings; Support is a row.
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect((appBar.actions![0] as IconButton).tooltip, 'Edit profile');
    expect((appBar.actions![1] as IconButton).tooltip, 'Settings');

    final support = find.byKey(const ValueKey('profile-donate-row'));
    await tester.ensureVisible(support);
    await tester.pumpAndSettle();
    await tester.tap(support);
    await tester.pumpAndSettle();

    expect(find.text('Support the app'), findsNWidgets(2));
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.text('5614 6810 1028 4564'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Copy card number'), findsOneWidget);
  });

  testWidgets('self profile keeps activity and account entries',
      (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession.restored(accessToken: 'token', user: testUser()),
        ),
      )),
      googleIdentityTokenProvider.overrideWithValue(
        FakeGoogleIdentityTokenProvider(),
      ),
      profileMeProvider.overrideWith((ref) async => UserProfileData(
            id: testUser().id,
            email: 'owner@example.com',
            registeredAt: DateTime.utc(2026, 7, 1),
            observationCount: 12,
            totalLikesReceived: 45,
            commentCount: 17,
            name: 'Sardor',
            bio: 'Helping neighborhood cats',
            phoneNumber: '+998901234567',
            telegramUsername: 'sardor_cat',
            isModerator: true,
          )),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ProfileScreen()),
    ));
    await tester.pumpAndSettle();

    // The name is shown once, under the avatar; the bar names the screen.
    expect(find.text('Sardor'), findsOneWidget);
    expect(find.text('Helping neighborhood cats'), findsOneWidget);
    // Contacts stay in Edit profile and Settings, not on the profile.
    expect(find.text('owner@example.com'), findsNothing);
    expect(find.text('+998901234567'), findsNothing);
    expect(find.textContaining('sardor_cat'), findsNothing);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
    expect(find.text('17'), findsOneWidget);
    // One entry opens all of the user's own posts, one tab per type.
    expect(find.text('Your posts and listings'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('profile-my-activity-row')), findsOneWidget);
    for (final old in [
      'My cat posts',
      'My “Cat needs help” posts',
      'My lost pets',
      'My rehoming posts',
    ]) {
      expect(find.text(old), findsNothing);
    }
    expect(find.text('Saved'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('Moderation reports'), findsOneWidget);
    expect(find.text('Support the app'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-logout')), findsOneWidget);
  });

  testWidgets('compact self profile keeps app bar and stats in bounds',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession.restored(accessToken: 'token', user: testUser()),
        ),
      )),
      googleIdentityTokenProvider.overrideWithValue(
        FakeGoogleIdentityTokenProvider(),
      ),
      profileMeProvider.overrideWith((ref) async => UserProfileData(
            id: testUser().id,
            email: 'owner@example.com',
            registeredAt: DateTime.utc(2026, 7, 1),
            observationCount: 12,
            totalLikesReceived: 45,
            commentCount: 17,
            name: 'A very long contributor name for compact screens',
          )),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ProfileScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.byTooltip('Edit profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a slow profile shows the known name and entries at once (UX-20)',
      (tester) async {
    final pending = Completer<UserProfileData>();
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(AuthSession.restored(
            accessToken: 'token', user: testUser(name: 'Sardor'))),
      )),
      googleIdentityTokenProvider.overrideWithValue(
        FakeGoogleIdentityTokenProvider(),
      ),
      profileMeProvider.overrideWith((ref) => pending.future),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ProfileScreen()),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('Sardor'), findsOneWidget);
    expect(find.text('Cat lover'), findsOneWidget);
    expect(find.text('Your posts and listings'), findsOneWidget);
    // Counts are not guessed: they show a dash until the profile arrives.
    expect(find.text('–'), findsNWidgets(3));
    expect(find.text('12'), findsNothing);

    pending.complete(UserProfileData(
      id: testUser().id,
      email: 'user@example.com',
      registeredAt: DateTime.utc(2026, 7, 1),
      observationCount: 13,
      totalLikesReceived: 45,
      commentCount: 17,
      name: 'Sardor',
    ));
    await tester.pumpAndSettle();
    expect(find.text('–'), findsNothing);
    expect(find.text('13'), findsOneWidget);
  });
}
