// Forum screens (ADR-0026): list, filter, pinned topics, empty state, the
// Telegram card, create validation, topic page with replies, moderator pin.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/navigation/tab_actions.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/routing/auth_navigation.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/forum/application/forum_providers.dart';
import 'package:mushukistan_frontend/features/forum/presentation/forum_strings.dart';
import 'package:mushukistan_frontend/features/forum/presentation/screens/forum_screen.dart';
import 'package:mushukistan_frontend/features/forum/presentation/screens/forum_topic_detail_screen.dart';
import 'package:mushukistan_frontend/features/forum/presentation/screens/forum_topic_form_screen.dart';
import 'package:mushukistan_frontend/features/notifications/application/notification_target_refresh.dart';

import '../../support/fakes.dart';

final _now = DateTime.utc(2026, 12, 2, 12);

Map<String, Object?> _topic(
  String id, {
  String title = 'Topic',
  String category = 'health',
  bool pinned = false,
  int replies = 0,
  String authorId = 'author-1',
  String? body,
}) =>
    {
      'id': id,
      'category': category,
      'title': title,
      'preview': 'Preview of $title',
      if (body != null) 'body': body,
      'author': {'id': authorId, 'name': 'Dilnoza'},
      'photo_count': 0,
      'photos': <Object?>[],
      'is_pinned': pinned,
      'reply_count': replies,
      'last_activity_at': '2026-12-02T11:00:00Z',
      'created_at': '2026-12-01T10:00:00Z',
    };

Map<String, Object?> _page(List<Map<String, Object?>> items) =>
    {'items': items, 'next_cursor': null, 'limit': 20};

FakeApiClient _client({
  String? chatUrl = 'https://t.me/mushukistan_chat',
  List<Map<String, Object?>> topics = const [],
}) {
  return FakeApiClient()
    ..setHandler(
        'GET',
        'forum/meta',
        (_) => {
              'categories': [
                'health',
                'food_care',
                'behavior',
                'street_cats',
                'about_app'
              ],
              'chat_url': chatUrl,
            })
    ..setHandler('GET', 'forum/topics', (call) {
      final category = call.queryParameters?['category'];
      return _page([
        for (final topic in topics)
          if (category == null || topic['category'] == category) topic,
      ]);
    });
}

ProviderContainer _container(
  FakeApiClient client, {
  String? userId = 'viewer-1',
  bool moderator = false,
  AppLanguage language = AppLanguage.english,
  List<Uri>? launched,
  bool launchSucceeds = true,
  List<Map<String, Object>>? events,
  DateTime Function()? refreshClock,
}) {
  return ProviderContainer(overrides: [
    if (events != null)
      appAnalyticsProvider.overrideWithValue(AppAnalytics(
        installIds: _InstallIds(),
        sender: (_, batch) async => events.addAll(batch),
      )),
    mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    authRepositoryProvider.overrideWithValue(FakeAuthRepository(
      restoreResult: userId == null
          ? const SessionRestoreMissing()
          : SessionRestoreSuccess(AuthSession.restored(
              accessToken: 'token',
              user: testUser(id: userId, isModerator: moderator))),
    )),
    googleIdentityTokenProvider
        .overrideWithValue(FakeGoogleIdentityTokenProvider()),
    appLanguageProvider.overrideWith((ref) => language),
    forumClockProvider.overrideWithValue(() => _now),
    if (refreshClock != null)
      forumRefreshClockProvider.overrideWithValue(refreshClock),
    forumLinkLauncherProvider.overrideWithValue((uri) async {
      launched?.add(uri);
      return launchSucceeds;
    }),
  ]);
}

Future<GoRouter> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  String initial = '/forum',
}) async {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: '/forum', builder: (_, __) => const ForumScreen()),
      GoRoute(
          path: '/forum/new',
          builder: (_, __) => const ForumTopicCreateScreen()),
      GoRoute(
        path: '/forum/topics/:id',
        builder: (_, state) =>
            ForumTopicDetailScreen(topicId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/forum/topics/:id/edit',
        builder: (_, state) =>
            ForumTopicEditScreen(topicId: state.pathParameters['id']!),
      ),
      GoRoute(
          path: '/report',
          builder: (_, state) => Text('Report ${state.uri.query}')),
      GoRoute(path: '/login', builder: (_, __) => const Text('Sign in')),
      GoRoute(
          path: '/profile/activity',
          builder: (_, state) =>
              Text('Activity ${state.uri.queryParameters['tab']}')),
      GoRoute(
          path: '/auth-required',
          builder: (_, state) =>
              Text('Sign in → ${state.uri.queryParameters['redirect']}')),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

class _InstallIds extends InstallIdStore {
  @override
  Future<InstallId> read() async =>
      const InstallId('3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d', created: false);
}

List<String> _titles(WidgetTester tester) => [
      for (final tile
          in tester.widgetList<ForumTopicTile>(find.byType(ForumTopicTile)))
        tile.topic.title,
    ];

void main() {
  setUpAll(() async {
    // The header measures its labels, so tests need the real app font: the
    // default test font is about twice as wide.
    final loader = FontLoader('Onest')
      ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
    await loader.load();
    // Titles, labels and buttons are Nunito.
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
  });

  group('forum list layout (design B)', () {
    // CI #39: on a tablet the navigation rail narrows the header while the
    // window is still wide; New topic plus two labelled buttons overflowed.
    for (final language in AppLanguage.values) {
      testWidgets('the header fits every width from phone to desktop: '
          '${language.name}', (tester) async {
        final container = _container(
          _client(topics: [_topic('t1', title: 'My cat sneezes')]),
          language: language,
        );
        addTearDown(container.dispose);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final width in [
          360.0, 600.0, 657.0, 689.0, 700.0, 720.0, 736.0, 748.0, 760.0, //
          800.0, 1200.0,
        ]) {
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpWidget(UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light,
              home: const ForumScreen(),
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'width $width');
          expect(find.byKey(const ValueKey('forum-create-topic')),
              findsOneWidget);
        }
      });
    }

    for (final language in AppLanguage.values) {
      for (final dark in [false, true]) {
        testWidgets(
            'fits 360 dp at text scale 1.3: ${language.name}, ${dark ? 'dark' : 'light'}',
            (tester) async {
          tester.view.physicalSize = const Size(360, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final container = _container(
            _client(topics: [
              _topic('t1',
                  title: 'A long pinned starter title that needs two lines '
                      'on a narrow phone screen',
                  pinned: true,
                  category: 'behavior'),
              _topic('t2', title: 'My cat sneezes', replies: 12),
              _topic('t3', title: 'Best food?', category: 'about_app'),
              _topic('t4', title: 'Winter shelters', category: 'street_cats'),
            ]),
            language: language,
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: dark ? AppTheme.dark : AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: const ForumScreen(),
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(ForumTopicTile), findsNWidgets(4));
          expect(find.byType(ForumChatCard), findsOneWidget);
          // On a phone the two header actions are text items of one menu;
          // its button keeps at least a 44 px touch target.
          final menu = find.byKey(const ValueKey('forum-header-menu'));
          final target = tester.getSize(menu);
          expect(target.width, greaterThanOrEqualTo(44));
          expect(target.height, greaterThanOrEqualTo(44));
          await tester.tap(menu);
          await tester.pumpAndSettle();
          final forum = ForumStrings(language.code);
          expect(
              find.descendant(
                  of: find.byKey(const ValueKey('forum-my-topics')),
                  matching: find.text(forum.get('my_topics'))),
              findsOneWidget);
          expect(
              find.descendant(
                  of: find.byKey(const ValueKey('forum-guidelines')),
                  matching: find.text(forum.get('guidelines'))),
              findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('forum list', () {
    testWidgets('shows topics in server order with the pinned badge',
        (tester) async {
      final client = _client(topics: [
        _topic('t1', title: 'Starter: how to use the forum', pinned: true),
        _topic('t2', title: 'My cat sneezes', replies: 3),
        _topic('t3', title: 'Best food?', category: 'food_care'),
      ]);
      await _pump(tester, _container(client));
      expect(_titles(tester),
          ['Starter: how to use the forum', 'My cat sneezes', 'Best food?']);
      // Design B: a small uppercase label; screen readers get the plain word.
      expect(find.text('PINNED'), findsOneWidget);
      expect(tester.widget<Text>(find.text('PINNED')).semanticsLabel, 'Pinned');
      expect(find.textContaining('3\u00A0replies'), findsOneWidget);
      // PLAN_BATCH3B 0.7: the rules are one tap away, without pushing the list down.
      // On a wide window it is a button with its name written out.
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('forum-guidelines')),
              matching: find.text('Community guidelines')),
          findsOneWidget);
      expect(find.textContaining('No replies yet'), findsNWidgets(2));
      expect(find.textContaining('1\u00A0h\u00A0ago'), findsWidgets);
      expect(find.text('Health and vets'), findsWidgets);
    });

    testWidgets('category chips filter the list on the server', (tester) async {
      final client = _client(topics: [
        _topic('t1', title: 'Vet question'),
        _topic('t2', title: 'Food question', category: 'food_care'),
      ]);
      await _pump(tester, _container(client));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Food and care'));
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Food question']);
      expect(client.calls.last.queryParameters?['category'], 'food_care');

      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Vet question', 'Food question']);
    });

    // UX-07: "Unanswered" is a toggle that combines with the category chips.
    testWidgets(
        'the Unanswered toggle asks the server and combines with a category',
        (tester) async {
      final client = _client(topics: [
        _topic('t1', title: 'Vet question'),
        _topic('t2', title: 'Food question', category: 'food_care', replies: 2),
      ]);
      client.setHandler('GET', 'forum/topics', (call) {
        final params = call.queryParameters ?? const {};
        final category = params['category'];
        final unanswered = params['unanswered'] == true;
        return _page([
          for (final topic in [
            _topic('t1', title: 'Vet question'),
            _topic('t2', title: 'Food question', category: 'food_care'),
          ])
            if ((category == null || topic['category'] == category) &&
                (!unanswered || topic['id'] == 't1'))
              topic,
        ]);
      });
      await _pump(tester, _container(client));
      await tester.tap(find.byKey(const ValueKey('forum-unanswered')));
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Vet question']);
      expect(client.calls.last.queryParameters?['unanswered'], isTrue);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Food and care'));
      await tester.pumpAndSettle();
      expect(client.calls.last.queryParameters?['unanswered'], isTrue);
      expect(client.calls.last.queryParameters?['category'], 'food_care');
      expect(find.text('Every question has an answer'), findsOneWidget);
      expect(find.text('Thank you for helping!'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('forum-unanswered')));
      await tester.pumpAndSettle();
      expect(_titles(tester), ['Food question']);
      expect(client.calls.last.queryParameters?.containsKey('unanswered'),
          isFalse);
    });

    testWidgets('an empty forum invites the first question (ru)',
        (tester) async {
      await _pump(tester, _container(_client(), language: AppLanguage.russian));
      expect(find.text('Здесь пока тихо'), findsOneWidget);
      expect(
        find.text('Задайте первый вопрос о своей кошке.'),
        findsOneWidget,
      );
      // QA P17: one call to action; the header button is hidden while the list is empty.
      expect(find.text('Создать тему'), findsOneWidget);
      expect(find.byKey(const ValueKey('forum-create-topic')), findsNothing);
      expect(find.text('Общий чат кошатников в Telegram'), findsOneWidget);
    });

    testWidgets(
        'New topic sits in the header, not over the list or the Telegram card',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _client(topics: [
        for (var i = 0; i < 12; i++) _topic('t$i', title: 'Topic $i'),
      ]);
      await _pump(tester, _container(client));
      expect(find.byType(FloatingActionButton), findsNothing);
      final button = find.byKey(const ValueKey('forum-create-topic'));
      expect(find.descendant(of: button, matching: find.text('New topic')),
          findsOneWidget);
      // On the title's row, above the category chips.
      expect(tester.getCenter(button).dy,
          lessThan(tester.getTopLeft(find.text('All')).dy));
      final card = find.text('Cat lovers chat on Telegram');
      expect(tester.getRect(button).overlaps(tester.getRect(card)), isFalse);
    });

    testWidgets('a narrow window or large text keeps New topic as a round +',
        (tester) async {
      tester.view.physicalSize = const Size(340, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester,
          _container(_client(topics: [_topic('t1', title: 'Topic 1')])));
      final button = find.byKey(const ValueKey('forum-create-topic'));
      expect(tester.widget(button), isA<IconButton>());
      expect(find.byTooltip('New topic'), findsOneWidget);
    });

    testWidgets('offline, the list says so in the app-wide words',
        (tester) async {
      final client = _client()
        ..setHandler('GET', 'forum/topics', (_) {
          throw const MushukistanApiException(
            kind: ApiFailureKind.network,
            code: 'NETWORK_ERROR',
            message: 'Offline',
          );
        });
      await _pump(tester, _container(client));
      // QA P13: the Feed and the Forum used two different offline texts.
      expect(find.text('No connection. Check your internet and try again.'),
          findsOneWidget);
    });

    group('refresh (E2E-06)', () {
      int listLoads(FakeApiClient client) => client.calls
          .where((call) => call.method == 'GET' && call.path == 'forum/topics')
          .length;

      testWidgets('coming back after 30 s reloads, sooner does not',
          (tester) async {
        var clock = DateTime.utc(2026, 12, 1, 12);
        final client = _client(topics: [_topic('t1', title: 'First topic')]);
        final container = _container(client, refreshClock: () => clock);
        await _pump(tester, container);
        expect(listLoads(client), 1);

        clock = clock.add(const Duration(seconds: 20));
        container.read(forumTabEntriesProvider.notifier).state++;
        await tester.pumpAndSettle();
        expect(listLoads(client), 1);

        clock = clock.add(const Duration(seconds: 20));
        container.read(forumTabEntriesProvider.notifier).state++;
        await tester.pump();
        // The old topics stay on screen while the new page loads.
        expect(find.text('First topic'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(listLoads(client), 2);
      });

      testWidgets('a tap on the open Forum tab scrolls up and reloads',
          (tester) async {
        final client = _client(topics: [
          for (var i = 0; i < 12; i++) _topic('t$i', title: 'Topic $i'),
        ]);
        final container = _container(client);
        await _pump(tester, container);
        final scrollable = find.byType(CustomScrollView);
        await tester.drag(scrollable, const Offset(0, -600));
        await tester.pumpAndSettle();
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        expect(position.pixels, greaterThan(0));

        container.read(forumScrollToTopRequestsProvider.notifier).state++;
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        expect(listLoads(client), 2);
      });
    });

    testWidgets('My topics opens the Forum tab of Your activities (UX-01)',
        (tester) async {
      final router = await _pump(tester, _container(_client()));
      await tester.tap(find.byKey(const ValueKey('forum-my-topics')));
      await tester.pumpAndSettle();
      expect(find.text('Activity forum'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.toString(),
          '/profile/activity?tab=forum');
    });

    testWidgets('guests have no My topics button', (tester) async {
      await _pump(tester, _container(_client(), userId: null));
      expect(find.byKey(const ValueKey('forum-my-topics')), findsNothing);
    });

    testWidgets('on a phone the header menu names both actions and opens them',
        (tester) async {
      // Polish item 13: the person and gavel icons did not say what they open.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = await _pump(tester, _container(_client()));
      expect(find.byKey(const ValueKey('forum-my-topics')), findsNothing);
      expect(find.byTooltip('Forum menu'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('forum-header-menu')));
      await tester.pumpAndSettle();
      expect(find.text('My topics'), findsOneWidget);
      expect(find.text('Community guidelines'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('forum-my-topics')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.toString(),
          '/profile/activity?tab=forum');
    });

    testWidgets('on a phone guests get the guidelines alone in the menu',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester, _container(_client(), userId: null));
      await tester.tap(find.byKey(const ValueKey('forum-header-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('forum-my-topics')), findsNothing);
      expect(find.byKey(const ValueKey('forum-guidelines')), findsOneWidget);
    });

    testWidgets('guests are sent to sign in before creating a topic',
        (tester) async {
      final router = await _pump(tester, _container(_client(), userId: null));
      await tester.tap(find.widgetWithText(FilledButton, 'New topic'));
      await tester.pumpAndSettle();
      expect(
          router.routeInformationProvider.value.uri.path, isNot('/forum/new'));
      // RET-06: after signing in they land on the form they asked for.
      expect(find.text('Sign in → /forum/new'), findsOneWidget);
    });
  });

  group('Telegram card', () {
    testWidgets('opens the chat link served by the backend', (tester) async {
      final launched = <Uri>[];
      await _pump(tester, _container(_client(), launched: launched));
      await tester.tap(find.text('Cat lovers chat on Telegram'));
      await tester.pumpAndSettle();
      expect(launched, [Uri.parse('https://t.me/mushukistan_chat')]);
    });

    testWidgets('is hidden when the backend sends no chat link',
        (tester) async {
      await _pump(tester, _container(_client(chatUrl: null)));
      expect(find.byType(ForumChatCard), findsNothing);
      expect(find.text('Cat lovers chat on Telegram'), findsNothing);
    });

    testWidgets('explains when no app can open the link', (tester) async {
      await _pump(tester, _container(_client(), launchSucceeds: false));
      await tester.tap(find.text('Cat lovers chat on Telegram'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open Telegram'), findsOneWidget);
    });

    testWidgets('is announced as a link button', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _container(_client()));
      final data =
          tester.getSemantics(find.byType(ForumChatCard)).getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isLink, isTrue);
      expect(data.label, contains('Cat lovers chat on Telegram'));
      // E2E-18: its own node, not merged with the Forum subtitle above it.
      expect(data.label, isNot(contains('Ask other cat people')));
      handle.dispose();
    });

    testWidgets('comes after the first three topics, not above them (UX-06)',
        (tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
          tester,
          _container(_client(topics: [
            for (var i = 1; i <= 5; i++) _topic('t$i', title: 'Topic $i'),
          ])));
      final card = tester.getRect(find.byType(ForumChatCard)).top;
      expect(tester.getRect(find.text('Topic 3')).top, lessThan(card));
      expect(tester.getRect(find.text('Topic 4')).top, greaterThan(card));
    });

    testWidgets('comes last when there are fewer topics', (tester) async {
      await _pump(
          tester,
          _container(_client(topics: [
            _topic('t1', title: 'Topic 1'),
          ])));
      expect(tester.getRect(find.text('Topic 1')).top,
          lessThan(tester.getRect(find.byType(ForumChatCard)).top));
    });
  });

  group('create topic', () {
    testWidgets('validates category, title and text before sending',
        (tester) async {
      final client = _client();
      await _pump(tester, _container(client), initial: '/forum/new');
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a section'), findsOneWidget);
      expect(find.text('Write a title'), findsOneWidget);
      expect(find.text('Write your question'), findsOneWidget);
      expect(client.calls.where((c) => c.method == 'POST'), isEmpty);
    });

    testWidgets('a fixed field loses its error at once (UX-15)',
        (tester) async {
      final client = _client();
      await _pump(tester, _container(client), initial: '/forum/new');
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Write a title'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), 'My cat sneezes');
      await tester.pump();
      expect(find.text('Write a title'), findsNothing);
      // Fields that were not touched keep their message until fixed.
      expect(find.text('Write your question'), findsOneWidget);
    });

    testWidgets('Back on a started topic asks whether to keep the draft',
        (tester) async {
      // QA P4.
      final container = _container(_client());
      final router = await _pump(tester, container);
      router.push('/forum/new');
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), 'My cat sneezes');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('It opens again the next time you tap New topic.'),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('draft-leave-keep')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/forum');
      router.push('/forum/new');
      await tester.pumpAndSettle();
      expect(find.text('My cat sneezes'), findsOneWidget);
    });

    testWidgets('opened by its address, the form has Back to the Forum',
        (tester) async {
      // Polish item 17: on the web a page opened by its URL had no Back.
      final router =
          await _pump(tester, _container(_client()), initial: '/forum/new');
      expect(router.canPop(), isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/forum');
      expect(find.byType(ForumScreen), findsOneWidget);
    });

    testWidgets('Back on the form opened by its address still asks about a draft',
        (tester) async {
      final router =
          await _pump(tester, _container(_client()), initial: '/forum/new');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), 'Half a question');
      await tester.pump();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('draft-leave-keep')), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/forum/new');
      await tester.tap(find.byKey(const ValueKey('draft-leave-keep')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/forum');
    });

    testWidgets('the edit form opened by its address has Back to its topic',
        (tester) async {
      final client = _client()
        ..setHandler('GET', 'forum/topics/t1',
            (_) => _topic('t1', title: 'My cat sneezes', body: 'Since Monday'))
        ..setHandler('GET', 'forum/topics/t1/comments', (_) => _page([]));
      final router = await _pump(tester, _container(client),
          initial: '/forum/topics/t1/edit');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/forum/topics/t1');
    });

    testWidgets('the counter appears only near the limit', (tester) async {
      await _pump(tester, _container(_client()), initial: '/forum/new');
      expect(find.text('0/120'), findsNothing);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), 'a' * 96);
      await tester.pump();
      expect(find.text('96/120'), findsOneWidget);
    });

    testWidgets('a pasted title over the limit is kept and the form says so',
        (tester) async {
      // QA P12 / E2E-22: the end of a pasted text used to vanish without a word.
      final client = _client();
      await _pump(tester, _container(client), initial: '/forum/new');
      final long = 'a' * 130;
      await tester.enterText(find.widgetWithText(TextFormField, 'Title'), long);
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text(long), findsOneWidget);
      expect(
          find.text('Too long: 130 of 120 characters. Shorten it to publish.'),
          findsOneWidget);
      expect(client.calls.where((c) => c.method == 'POST'), isEmpty);
    });

    testWidgets('publishes and opens the new topic', (tester) async {
      final client = _client()
        ..setHandler('POST', 'forum/topics',
            (_) => _topic('new-1', title: 'Sneezing kitten', body: 'Help'))
        ..setHandler('GET', 'forum/topics/new-1',
            (_) => _topic('new-1', title: 'Sneezing kitten', body: 'Help'))
        ..setHandler('GET', 'forum/topics/new-1/comments', (_) => _page([]));
      final router =
          await _pump(tester, _container(client), initial: '/forum/new');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Health and vets').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), 'Sneezing kitten');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Text'), 'Help');
      // The shared photo tile: its name is the tooltip and the screen-reader label.
      expect(find.byKey(const ValueKey('forum-add-photos')), findsOneWidget);
      expect(find.bySemanticsLabel('Add photos (0/3)'), findsOneWidget);
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();

      final post = client.calls.singleWhere((c) => c.method == 'POST');
      final fields = Map.fromEntries((post.body as FormData).fields);
      expect(fields, {
        'category': 'health',
        'title': 'Sneezing kitten',
        'body': 'Help',
      });
      expect(router.routeInformationProvider.value.uri.path,
          '/forum/topics/new-1');
      expect(find.text('Topic published'), findsOneWidget);
    });

    testWidgets('shows the forum limit message when rate limited',
        (tester) async {
      final client = _client()
        ..setHandler('POST', 'forum/topics', (_) {
          throw const MushukistanApiException(
            kind: ApiFailureKind.unknown,
            code: 'FORUM_TOPIC_RATE_LIMITED',
            message: 'Too many',
            statusCode: 429,
          );
        });
      await _pump(tester, _container(client), initial: '/forum/new');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Street cats').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'T');
      await tester.enterText(find.widgetWithText(TextFormField, 'Text'), 'B');
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('many topics in the last hour'), findsOneWidget);
    });

    testWidgets('the limit message says when the next topic can be published',
        (tester) async {
      final client = _client()
        ..setHandler('POST', 'forum/topics', (_) {
          throw const MushukistanApiException(
            kind: ApiFailureKind.unknown,
            code: 'FORUM_TOPIC_RATE_LIMITED',
            message: 'Too many',
            statusCode: 429,
            retryAfter: Duration(minutes: 41, seconds: 20),
          );
        });
      await _pump(tester, _container(client), initial: '/forum/new');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Street cats').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'T');
      await tester.enterText(find.widgetWithText(TextFormField, 'Text'), 'B');
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      // 12:00 UTC + 41 min 20 s, rounded up to the next minute, in local time (UX-14).
      final at = _now.add(const Duration(minutes: 42)).toLocal();
      final time = '${at.hour.toString().padLeft(2, '0')}:'
          '${at.minute.toString().padLeft(2, '0')}';
      expect(
          find.text('You have created many topics in the last hour. '
              'You can publish the next one at $time.'),
          findsOneWidget);
    });
  });

  group('topic page', () {
    FakeApiClient detailClient(
        {String authorId = 'author-1', bool pinned = false}) {
      return _client()
        ..setHandler(
            'GET',
            'forum/topics/t1',
            (_) => _topic('t1',
                title: 'My cat sneezes',
                body: 'Since Monday, twice a day.',
                authorId: authorId,
                pinned: pinned,
                replies: 1))
        ..setHandler(
            'GET',
            'forum/topics/t1/comments',
            (_) => _page([
                  {
                    'id': 'c1',
                    'forum_topic_id': 't1',
                    'content': 'Take her to the vet.',
                    'created_at': '2026-12-02T10:00:00Z',
                    'user': {'id': 'helper-1', 'name': 'Helper'},
                  }
                ]));
    }

    testWidgets('with no replies the reply box is its own screen-reader node',
        (tester) async {
      final handle = tester.ensureSemantics();
      final client = detailClient()
        ..setHandler('GET', 'forum/topics/t1/comments', (_) => _page([]));
      await _pump(tester, _container(client), initial: '/forum/topics/t1');
      // E2E-18: the field used to absorb the "Replies" title and the empty text.
      final field =
          tester.getSemantics(find.byType(TextField)).getSemanticsData();
      expect(field.flagsCollection.isTextField, isTrue);
      expect(field.label, isNot(contains('Replies')));
      expect(field.label, isNot(contains('No replies yet')));
      expect(find.bySemanticsLabel('Replies'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('shows the full text and its replies', (tester) async {
      await _pump(tester, _container(detailClient()),
          initial: '/forum/topics/t1');
      expect(find.text('My cat sneezes'), findsOneWidget);
      expect(find.text('Since Monday, twice a day.'), findsOneWidget);
      expect(find.text('Replies'), findsWidgets);
      expect(find.text('Take her to the vet.'), findsOneWidget);
      // PLAN_BATCH3B 0.3: Share in the app bar, Copy link in the menu.
      expect(find.byTooltip('Share'), findsOneWidget);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Copy link'), findsOneWidget);
    });

    testWidgets('a reader can report; the menu has an accessible name',
        (tester) async {
      final router = await _pump(tester, _container(detailClient()),
          initial: '/forum/topics/t1');
      expect(find.byTooltip('More actions'), findsOneWidget);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Pin'), findsNothing);
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      expect(find.textContaining('type=forum_topic'), findsOneWidget);
      expect(router.canPop(), isTrue);
    });

    testWidgets('the author can edit and delete', (tester) async {
      await _pump(tester, _container(detailClient(), userId: 'author-1'),
          initial: '/forum/topics/t1');
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Report'), findsNothing);
    });

    testWidgets('the edit page offers Retry when the topic fails to load',
        (tester) async {
      var fail = true;
      final client = detailClient()
        ..setHandler('GET', 'forum/topics/t1', (_) {
          if (fail) {
            throw const MushukistanApiException(
              kind: ApiFailureKind.network,
              code: 'NETWORK_ERROR',
              message: 'Offline',
            );
          }
          return _topic('t1',
              title: 'My cat sneezes', body: 'Since Monday, twice a day.');
        });
      await _pump(tester, _container(client, userId: 'author-1'),
          initial: '/forum/topics/t1/edit');
      expect(find.text('No connection. Check your internet and try again.'),
          findsOneWidget);
      fail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('My cat sneezes'), findsOneWidget);
    });
  });

  testWidgets(
      'a moderator seeds several topics in a row and pins them from the app',
      (tester) async {
    final created = <String>[];
    final pinned = <String>[];
    final client = _client();
    client.setHandler('POST', 'forum/topics', (call) {
      final id = 'seed-${created.length + 1}';
      created.add(id);
      final fields = Map.fromEntries((call.body as FormData).fields);
      return _topic(id, title: fields['title']!, body: fields['body']);
    });
    for (final id in ['seed-1', 'seed-2']) {
      client
        ..setHandler(
            'GET',
            'forum/topics/$id',
            (_) =>
                _topic(id, title: id, body: 'b', pinned: pinned.contains(id)))
        ..setHandler('GET', 'forum/topics/$id/comments', (_) => _page([]))
        ..setHandler('POST', 'forum/topics/$id/pin', (_) {
          pinned.add(id);
          return _topic(id, title: id, body: 'b', pinned: true);
        });
    }
    final container =
        _container(client, userId: 'moderator-1', moderator: true);
    final router = await _pump(tester, container, initial: '/forum/new');

    for (final title in ['Welcome', 'Vaccination schedule']) {
      router.go('/forum/new');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About Mushukistan').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'), title);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Text'), 'Body');
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();
      expect(find.text('Topic pinned'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }

    expect(created, ['seed-1', 'seed-2']);
    expect(pinned, ['seed-1', 'seed-2']);
    // Each new draft is a new publication: two different idempotency keys
    // would be sent (the fake records one POST per topic).
    expect(
        client.calls
            .where((c) => c.method == 'POST' && c.path == 'forum/topics'),
        hasLength(2));
  });

  group('retention (audit batch 1)', () {
    FakeApiClient topicClient() => _client(topics: [_topic('t1')])
      ..setHandler(
          'GET',
          'forum/topics/t1',
          (_) => _topic('t1',
              title: 'My cat sneezes',
              body: 'Since Monday.',
              category: 'behavior'))
      ..setHandler('GET', 'forum/topics/t1/comments', (_) => _page(const []));

    int topicLoads(FakeApiClient client) => client.calls
        .where((c) => c.method == 'GET' && c.path == 'forum/topics/t1')
        .length;

    testWidgets('a guest who signs in from an opened topic returns to it',
        (tester) async {
      final router =
          await _pump(tester, _container(topicClient(), userId: null));
      unawaited(router.push('/forum/topics/t1'));
      await tester.pumpAndSettle();
      requestAuthentication(tester.element(find.text('My cat sneezes')));
      await tester.pumpAndSettle();
      expect(find.text('Sign in → /forum/topics/t1'), findsOneWidget);
    });

    testWidgets(
        'viewing a topic and opening the chat are recorded without text',
        (tester) async {
      final events = <Map<String, Object>>[];
      final client = topicClient();
      final router = await _pump(tester, _container(client, events: events));
      await tester.tap(find.text('Cat lovers chat on Telegram'));
      await tester.pumpAndSettle();
      unawaited(router.push('/forum/topics/t1'));
      await tester.pumpAndSettle();
      // A reload of the same page is not a second view.
      await tester.fling(
          find.text('My cat sneezes'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(topicLoads(client), 2, reason: 'pull to refresh reloads');
      expect([for (final e in events) e['name']],
          ['forum_chat_link_opened', 'forum_topic_viewed']);
      expect(events.last['properties'], {'category': 'behavior'});
    });

    testWidgets('a push for the topic already on screen reloads it',
        (tester) async {
      final client = topicClient();
      await _pump(tester, _container(client), initial: '/forum/topics/t1');
      final loadsBefore = topicLoads(client);
      final replyLoads = client.calls
          .where((c) => c.path == 'forum/topics/t1/comments')
          .length;
      final ref =
          tester.element(find.byType(ForumTopicDetailScreen)) as WidgetRef;
      refreshNotificationTarget(ref, Uri.parse('/forum/topics/t1?comments=1'));
      await tester.pumpAndSettle();
      expect(topicLoads(client), loadsBefore + 1);
      expect(
          client.calls
              .where((c) => c.path == 'forum/topics/t1/comments')
              .length,
          replyLoads + 1);
    });
  });
}
