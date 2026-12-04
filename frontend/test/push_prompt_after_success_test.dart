import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/notifications/application/nearby_alerts.dart';
import 'package:mushukistan_frontend/features/notifications/application/notification_push.dart';
import 'package:mushukistan_frontend/features/notifications/data/notification_api.dart';

import 'support/fakes.dart';

/// RET-01: after a first post, topic or reply the app asks once for notification permission,
/// with a reason, over whatever page is visible by then. Never at launch, never for guests.

class _Consent extends NearbyConsentStore {
  final asked = <String>{};
  @override
  Future<bool> pushAsked(String user) async => asked.contains(user);
  @override
  Future<void> markPushAsked(String user) async => asked.add(user);
}

class _PushAccess extends DevicePushAccess {
  _PushAccess({this.isAvailable = true});
  final bool isAvailable;
  int requests = 0;

  @override
  bool get available => isAvailable;
  @override
  Future<DevicePushPermission> status() async =>
      DevicePushPermission.notDetermined;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return true;
  }
}

class _InstallIds implements InstallIdStore {
  @override
  Future<InstallId> read() async =>
      const InstallId('3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d', created: false);
}

void main() {
  late List<Map<String, Object>> events;
  late _Consent consent;
  late _PushAccess access;

  Future<ProviderContainer> pumpApp(WidgetTester tester,
      {bool signedIn = true, _PushAccess? pushAccess}) async {
    events = [];
    consent = _Consent();
    access = pushAccess ?? _PushAccess();
    final client = FakeApiClient();
    client.setHandler('POST', 'notifications/activity', (_) => null);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Feed'))),
    ]);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: signedIn
            ? SessionRestoreSuccess(AuthSession.restored(
                accessToken: 'test-token',
                user: MushukistanUser(id: 'owner', registeredAt: DateTime(2026)),
              ))
            : const SessionRestoreMissing(),
      )),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      appLanguageProvider.overrideWith((ref) => AppLanguage.russian),
      nearbyConsentStoreProvider.overrideWithValue(consent),
      devicePushAccessProvider.overrideWithValue(access),
      notificationApiProvider.overrideWithValue(NotificationApi(client)),
      appAnalyticsProvider.overrideWithValue(AppAnalytics(
        installIds: _InstallIds(),
        sender: (_, batch) async => events.addAll(batch),
      )),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: NotificationLifecycle(
            router: router, child: MaterialApp.router(routerConfig: router))));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> succeed(WidgetTester tester, ProviderContainer container,
      PushPromptContext where) async {
    container.read(pushPromptRequestProvider.notifier).state = where;
    await tester.pump();
    await tester.pump(pushPromptDelay);
    await tester.pumpAndSettle();
  }

  List<Object?> named(String name) => [
        for (final event in events)
          if (event['name'] == name) event['properties'],
      ];

  testWidgets('after a first topic the app explains why and asks once',
      (tester) async {
    final container = await pumpApp(tester);
    expect(find.byType(AlertDialog), findsNothing, reason: 'never at launch');

    await succeed(tester, container, PushPromptContext.forumTopic);
    expect(find.text('Мы сообщим, когда в вашей теме появится ответ.'),
        findsOneWidget);
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(access.requests, 1);
    expect(container.read(pushPermissionGrantsProvider), 1);
    expect(named('push_permission_prompted'), [
      {'context': 'forum_topic'}
    ]);
    expect(named('push_permission_answered'), [
      {'context': 'forum_topic', 'accepted': true, 'granted': true}
    ]);

    // A later reply or post does not ask again.
    await succeed(tester, container, PushPromptContext.comment);
    await succeed(tester, container, PushPromptContext.post);
    expect(find.byType(AlertDialog), findsNothing);
    expect(access.requests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('declining is remembered and recorded', (tester) async {
    final container = await pumpApp(tester);
    await succeed(tester, container, PushPromptContext.post);
    expect(find.text('Мы сообщим, когда кто-то прокомментирует ваш пост.'),
        findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(access.requests, 0);
    expect(named('push_permission_answered'), [
      {'context': 'post', 'accepted': false, 'granted': false}
    ]);
    await succeed(tester, container, PushPromptContext.comment);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('guests are never asked', (tester) async {
    final container = await pumpApp(tester, signedIn: false);
    await succeed(tester, container, PushPromptContext.comment);
    expect(find.byType(AlertDialog), findsNothing);
    expect(consent.asked, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('without device push (web) nothing is shown', (tester) async {
    final container =
        await pumpApp(tester, pushAccess: _PushAccess(isAvailable: false));
    await succeed(tester, container, PushPromptContext.comment);
    expect(find.byType(AlertDialog), findsNothing);
    expect(events, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
