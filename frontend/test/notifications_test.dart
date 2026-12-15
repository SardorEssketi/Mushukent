import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/comments/presentation/screens/comments_screen.dart';
import 'package:mushukistan_frontend/features/notifications/data/notification_api.dart';
import 'package:mushukistan_frontend/features/notifications/presentation/notification_center_screen.dart';
import 'package:mushukistan_frontend/features/notifications/presentation/notification_strings.dart';

class _NotificationClient extends Fake implements MushukistanApiClient {
  _NotificationClient({this.item, this.empty = false});

  /// Replaces the default comment notification when set.
  final Map<String, Object?>? item;

  /// An inbox with no notifications at all.
  final bool empty;
  final requestedPaths = <String>[];
  bool markedAll = false;
  bool markedOne = false;
  int markReadCalls = 0;

  /// Holds "mark read" until completed, to keep a tapped row in its opening state.
  Completer<void>? markReadGate;

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
  }) async {
    requestedPaths.add(path);
    if (path == 'notifications') {
      return decoder({
        'items': [
          if (empty)
            ...<Map<String, Object?>>[]
          else if (item != null)
            {
              ...item!,
              'read_at': markedAll || markedOne ? '2026-10-07T13:00:00Z' : null,
            }
          else
            {
              'id': '11111111-1111-1111-1111-111111111111',
              'kind': 'comment',
              'actor_name': 'Aziz',
              'target_kind': 'lost_pet',
              'target_id': '22222222-2222-2222-2222-222222222222',
              'comment_id': '33333333-3333-3333-3333-333333333333',
              'created_at': '2026-10-07T12:00:00Z',
              'read_at': markedAll || markedOne ? '2026-10-07T13:00:00Z' : null,
            },
        ],
        'next_cursor': null,
        'limit': 20,
      });
    }
    if (path == 'notifications/unread-count') {
      return decoder({'count': markedAll || markedOne ? 0 : 1});
    }
    throw StateError('Unexpected GET $path');
  }

  @override
  Future<T> postJson<T>(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
    String? bearerToken,
    Map<String, String>? headers,
  }) async {
    if (path == 'notifications/read-all') markedAll = true;
    if (path.endsWith('/read')) {
      markReadCalls++;
      await markReadGate?.future;
      markedOne = true;
    }
    return decoder(null);
  }
}

void main() {
  test('notification targets use only internal allowlisted routes', () {
    const id = '22222222-2222-2222-2222-222222222222';
    expect(notificationTargetPath('lost_pet', id), '/lost-pets/$id');
    expect(notificationTargetPath('post', id), '/posts/$id');
    expect(notificationTargetPath('adoption_post', id), '/adoption-posts/$id');
    expect(notificationTargetPath('https://example.com', id), isNull);
    expect(notificationTargetPath('lost_pet', '../../settings'), isNull);
  });

  test('notification copy is available in all supported languages', () {
    for (final language in AppLanguage.values) {
      final copy = NotificationStrings(language.code);
      expect(copy.get('title'), isNotEmpty);
      expect(copy.get('comment'), isNotEmpty);
      expect(copy.get('nearby_disclosure'), contains('500'));
      for (final key in [
        'push_off_banner',
        'enable',
        'push_unavailable_warning',
        'pref_comments',
        'pref_replies',
        'pref_followups',
        'pref_followups_hint',
        'nearby',
        'nearby_hint',
        'pref_inactivity',
        'save_failed',
        'nearby_permission_denied',
        'consent_allow',
        'consent_decline',
        'open_location_settings',
        'sync_failed',
        'open_android_settings',
        'retry',
        'settings_failed',
      ]) {
        expect(copy.get(key), isNot(key));
      }
      // The status-screen rows and hints were removed with the settings page.
      for (final key in ['automatic_hint', 'inbox_hint', 'push_status']) {
        expect(copy.get(key), key);
      }
    }
  });

  test('publication removal notices name the type, never the moderator', () {
    NotificationEntry entry(String targetKind) => NotificationEntry(
          id: '1',
          kind: 'publication_removed',
          targetKind: targetKind,
          targetId: '22222222-2222-2222-2222-222222222222',
          createdAt: DateTime.utc(2026, 11, 1),
          actorName: 'Moderator Name',
        );
    for (final language in AppLanguage.values) {
      final copy = NotificationStrings(language.code);
      final texts = {
        for (final kind in ['post', 'lost_pet', 'adoption_post'])
          kind: copy.forEntry(entry(kind)),
      };
      for (final text in texts.values) {
        expect(text, isNotEmpty);
        expect(text, isNot(contains('publication_removed')));
        expect(text, isNot(contains('Moderator Name')));
      }
      expect(texts.values.toSet(), hasLength(3));
      expect(copy.forEntry(entry('unknown')), texts['post']);
    }
    expect(const NotificationStrings('en').forEntry(entry('lost_pet')),
        'A moderator removed your lost pet post');
  });

  // QA P9, PLAN_BATCH3B 0.2: the notice explains what was removed and why, and links the rules.
  testWidgets('a removal notice opens a sheet with the item, reason and rules',
      (tester) async {
    final client = _NotificationClient(item: {
      'id': '11111111-1111-1111-1111-111111111111',
      'kind': 'publication_removed',
      'actor_name': null,
      'target_kind': 'forum_topic',
      'target_id': '22222222-2222-2222-2222-222222222222',
      'comment_id': null,
      'created_at': '2026-11-01T12:00:00Z',
      'removal_reason': 'spam',
      'target_title': 'Selling kittens cheap',
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
        appLanguageProvider.overrideWith((ref) => AppLanguage.russian),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Модератор удалил вашу тему на форуме'));
    await tester.pumpAndSettle();
    expect(find.text('«Selling kittens cheap»'), findsOneWidget);
    expect(
        find.text(
            'Модератор удалил эту публикацию, потому что она нарушает правила.'),
        findsOneWidget);
    expect(find.text('Причина: Спам'), findsOneWidget);
    expect(find.byKey(const ValueKey('removed-rules')), findsOneWidget);
    expect(find.text('Правила'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.text('«Selling kittens cheap»'), findsNothing);
  });

  testWidgets('a removal notice without a reason shows no reason line',
      (tester) async {
    final client = _NotificationClient(item: {
      'id': '11111111-1111-1111-1111-111111111111',
      'kind': 'publication_removed',
      'actor_name': null,
      'target_kind': 'post',
      'target_id': '22222222-2222-2222-2222-222222222222',
      'comment_id': null,
      'created_at': '2026-11-01T12:00:00Z',
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
      ],
      // A tapped removal push opens the inbox with this notice (QA P9).
      child: const MaterialApp(
        home: NotificationCenterScreen(
            openNotificationId: '11111111-1111-1111-1111-111111111111'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('A moderator removed this because it breaks the rules.'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('removed-reason')), findsNothing);
    expect(find.byKey(const ValueKey('removed-title')), findsNothing);
  });

  testWidgets('a row names the topic and quotes the reply (UX-02)',
      (tester) async {
    final client = _NotificationClient(item: {
      'id': '11111111-1111-1111-1111-111111111111',
      'kind': 'comment',
      'actor_name': 'Aziz',
      'target_kind': 'forum_topic',
      'target_id': '22222222-2222-2222-2222-222222222222',
      'comment_id': '33333333-3333-3333-3333-333333333333',
      'created_at': '2026-10-07T12:00:00Z',
      'target_title': 'Кот чихает третий день',
      'snippet': 'Попробуйте увлажнитель',
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        appLanguageProvider.overrideWith((ref) => AppLanguage.russian),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aziz: ответ в теме «Кот чихает третий день»'),
        findsOneWidget);
    expect(find.text('«Попробуйте увлажнитель»'), findsOneWidget);
  });

  test('titled wording per kind, and the old wording without a title', () {
    NotificationEntry entry(String kind, String target, {String? title}) =>
        NotificationEntry(
          id: 'n',
          kind: kind,
          targetKind: target,
          targetId: 't',
          createdAt: DateTime.utc(2026, 10, 7),
          actorName: 'Aziz',
          targetTitle: title,
          snippet: 'Hi',
        );
    const en = NotificationStrings('en');
    const uz = NotificationStrings('uz');
    expect(en.forEntry(entry('comment', 'post', title: 'Murka')),
        'Aziz commented on “Murka”');
    expect(en.forEntry(entry('reply', 'lost_pet', title: 'Rex')),
        'Aziz replied to your comment');
    expect(uz.forEntry(entry('reply', 'forum_topic', title: 'Savol')),
        'Aziz «Savol» mavzusida javob yozdi');
    expect(
        en.forEntry(entry('comment', 'post')), 'Aziz commented on your post');
    expect(
        entry('comment', 'post').markedRead(DateTime.utc(2026)).snippet, 'Hi');
    expect(en.quote(entry('comment', 'post')), '“Hi”');

    // Polish item 18: Russian cannot decline a name («от Сабина») and must
    // not guess a gender («ответил(а)»): the name stays first, in the
    // nominative, in one pattern for every row with a person.
    const ru = NotificationStrings('ru');
    NotificationEntry by(String kind, String target, {String? title}) =>
        NotificationEntry(
          id: 'n',
          kind: kind,
          targetKind: target,
          targetId: 't',
          createdAt: DateTime.utc(2026, 10, 7),
          actorName: 'Сабина',
          targetTitle: title,
        );
    expect(ru.forEntry(by('comment', 'post')),
        'Сабина: комментарий к вашей публикации');
    expect(ru.forEntry(by('reply', 'post')), 'Сабина: ответ на ваш комментарий');
    expect(ru.forEntry(by('comment', 'forum_topic')),
        'Сабина: ответ в вашей теме на форуме');
    expect(ru.forEntry(by('reply', 'forum_topic')),
        'Сабина: ответ на ваш комментарий на форуме');
    expect(ru.forEntry(by('comment', 'forum_topic', title: 'Кот чихает')),
        'Сабина: ответ в теме «Кот чихает»');
    expect(ru.forEntry(by('comment', 'post', title: 'Барсик')),
        'Сабина: комментарий к публикации «Барсик»');
    expect(ru.forEntry(by('reply', 'post', title: 'Барсик')),
        'Сабина: ответ на ваш комментарий');
    for (final language in ['ru', 'uz', 'en']) {
      final copy = NotificationStrings(language);
      for (final kind in ['comment', 'reply']) {
        for (final target in ['post', 'lost_pet', 'forum_topic']) {
          for (final title in [null, 'T']) {
            final text = copy.forEntry(by(kind, target, title: title));
            expect(text, startsWith('Сабина'), reason: '$language $kind $target');
            expect(text, isNot(contains('(а)')));
            expect(text, isNot(contains('{')));
            expect(text, isNot(contains('от Сабина')));
          }
        }
      }
    }
    // A deleted account still reads as a sentence.
    expect(
        ru.forEntry(NotificationEntry(
          id: 'n',
          kind: 'reply',
          targetKind: 'post',
          targetId: 't',
          createdAt: DateTime.utc(2026, 10, 7),
        )),
        'Пользователь: ответ на ваш комментарий');
  });

  testWidgets('the empty inbox says what will appear there', (tester) async {
    final client = _NotificationClient(empty: true);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.textContaining('Replies to your posts and comments'),
        findsOneWidget);
  });

  testWidgets('opening a removal notice only marks it read', (tester) async {
    final client = _NotificationClient(item: {
      'id': '11111111-1111-1111-1111-111111111111',
      'kind': 'publication_removed',
      'actor_name': null,
      'target_kind': 'adoption_post',
      'target_id': '22222222-2222-2222-2222-222222222222',
      'comment_id': null,
      'created_at': '2026-11-01T12:00:00Z',
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('A moderator removed your rehoming post'), findsOneWidget);
    expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);
    await tester.tap(find.text('A moderator removed your rehoming post'));
    await tester.pumpAndSettle();
    expect(client.markedOne, isTrue);
    // The removed post is not fetched or opened, so no "no longer available" error.
    expect(client.requestedPaths.where((path) => path.startsWith('adoption')),
        isEmpty);
    expect(find.text('This content is no longer available.'), findsNothing);
    expect(find.byType(NotificationCenterScreen), findsOneWidget);
  });

  testWidgets('a tapped row shows progress and ignores a second tap (APP-09)',
      (tester) async {
    final client = _NotificationClient()..markReadGate = Completer<void>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    final row = find.byType(ListTile);
    await tester.tap(row);
    await tester.pump();
    expect(
      find.descendant(
          of: row, matching: find.byType(CircularProgressIndicator)),
      findsOneWidget,
    );
    await tester.tap(row);
    await tester.pump();
    expect(client.markReadCalls, 1);
    client.markReadGate!.complete();
    await tester.pumpAndSettle();
    // The fake has no lost pet, so the target is reported as unavailable.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(client.markReadCalls, 1);
  });

  testWidgets('unread is a bold title plus an accent dot; a lost pet is tinted',
      (tester) async {
    const dot =
        ValueKey('notification-unread-11111111-1111-1111-1111-111111111111');
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final client = _NotificationClient(item: {
        'id': '11111111-1111-1111-1111-111111111111',
        'kind': 'nearby_lost_pet',
        'actor_name': null,
        'target_kind': 'lost_pet',
        'target_id': '22222222-2222-2222-2222-222222222222',
        'comment_id': null,
        'created_at': '2026-11-01T12:00:00Z',
      });
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(theme.brightness),
        overrides: [
          notificationApiProvider.overrideWithValue(NotificationApi(client)),
          mushukistanApiProvider
              .overrideWithValue(MushukistanApi(client: client)),
        ],
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const NotificationCenterScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final colors = theme.extension<AppColors>()!;
      final title = tester.widget<Text>(find.text(
          'A lost pet was reported near your last authorized location'));
      expect(title.style?.fontWeight, FontWeight.w700);
      expect(
        (tester.widget<Container>(find.byKey(dot)).decoration! as BoxDecoration)
            .color,
        colors.accent,
      );
      expect(tester.widget<ListTile>(find.byType(ListTile)).tileColor,
          colors.lost.tint);
      expect(tester.takeException(), isNull);

      // Read: the dot goes and the title is regular weight.
      await tester.tap(find.byType(TextButton).first);
      await tester.pumpAndSettle();
      expect(find.byKey(dot), findsNothing);
      expect(
        tester
            .widget<Text>(find.text(
                'A lost pet was reported near your last authorized location'))
            .style
            ?.fontWeight,
        FontWeight.w400,
      );
    }
  });

  testWidgets('bell hides zero and bounds large unread counts', (tester) async {
    Future<void> showCount(int count) async {
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(count),
        overrides: [
          unreadNotificationCountProvider.overrideWith((ref) async => count),
        ],
        child: const MaterialApp(
          home: Scaffold(body: NotificationBell()),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await showCount(0);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    await showCount(120);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('inbox stays unread until explicitly marked, then refreshes',
      (tester) async {
    final client = _NotificationClient();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aziz commented on your post'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsNothing);
    expect(client.markedAll, isFalse);
    await tester.tap(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    expect(client.markedAll, isTrue);
    expect(find.text('Aziz commented on your post'), findsOneWidget);
  });

  testWidgets(
      'opening one unavailable item marks it read and explains the target',
      (tester) async {
    final client = _NotificationClient();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationApiProvider.overrideWithValue(NotificationApi(client)),
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: client)),
      ],
      child: const MaterialApp(home: NotificationCenterScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aziz commented on your post'));
    await tester.pumpAndSettle();
    expect(client.markedOne, isTrue);
    expect(client.markedAll, isFalse);
    expect(find.text('This content is no longer available.'), findsOneWidget);
  });

  testWidgets('notification comment link scrolls to existing comments section',
      (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          controller: controller,
          child: const Column(children: [
            SizedBox(height: 1000),
            CommentDeepLinkFocus(focus: true, child: Text('Comments section')),
            SizedBox(height: 300),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
  });
}
