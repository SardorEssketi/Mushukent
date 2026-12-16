// Design B detail pages: no overflow on a small phone in every language and
// theme at a large system font, and the actions stay where the design puts
// them (over the photo, in the bottom bar).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/adoption_posts/presentation/screens/adoption_post_detail_screen.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/presentation/widgets/feed_card_parts.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/screens/post_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/widgets/publication_detail_parts.dart';

import '../../support/fakes.dart';

const _longInfo = 'Very affectionate, answers to the name. Red collar with a '
    'small bell. Please call if you see the cat anywhere near the park.';

Map<String, Object?> _comments() =>
    {'items': <Object>[], 'next_cursor': null, 'limit': 20};

FakeApiClient _client() => FakeApiClient()
  ..setHandler(
      'GET',
      'lost-pets/pet-1',
      (_) => {
            'id': 'pet-1',
            'pet_name': 'Mittens',
            'author': {'id': 'owner-1', 'name': 'Owner'},
            'owner_phone_number': '+998 90 123 45 67',
            'owner_telegram_username': 'owner_handle',
            'contact_available': true,
            'photo_url': 'https://example.com/pet.jpg',
            'photo_urls': [
              'https://example.com/pet.jpg',
              'https://example.com/pet-2.jpg',
            ],
            'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
            'additional_info': _longInfo,
            'created_at': '2026-09-28T09:00:00Z',
            'is_resolved': false,
            'comment_count': 0,
          })
  ..setHandler('GET', 'lost-pets/pet-1/comments', (_) => _comments())
  ..setHandler(
      'GET',
      'adoption-posts/adoption-1',
      (_) => {
            'id': 'adoption-1',
            'pet_name': 'Mittens',
            'author': {'id': 'viewer-1', 'name': 'Owner'},
            'owner_phone_number': '+998 90 123 45 67',
            'photo_url': 'https://example.com/pet.jpg',
            'photo_urls': ['https://example.com/pet.jpg'],
            'additional_info': _longInfo,
            'created_at': '2026-09-28T09:00:00Z',
            'is_resolved': false,
            'comment_count': 0,
          })
  ..setHandler('GET', 'adoption-posts/adoption-1/comments', (_) => _comments())
  ..setHandler(
      'GET',
      'posts/post-1',
      (_) => {
            'id': 'post-1',
            'cat': {'id': 'cat-1', 'status': 'unknown', 'name': null},
            'author': {'id': 'owner-1', 'name': 'Amina'},
            'photo_url': 'https://example.com/cat.jpg',
            'photo_urls': ['https://example.com/cat.jpg'],
            'location': {'latitude': 41.31, 'longitude': 69.28},
            'description': _longInfo,
            'kind': 'needs_help',
            'created_at': '2026-10-01T00:00:00Z',
            'like_count': 1200,
            'comment_count': 340,
            'view_count': 56000,
            'is_liked_by_me': true,
          })
  ..setHandler('GET', 'posts/post-1/comments', (_) => _comments());

Future<void> _mount(
  WidgetTester tester,
  Widget screen, {
  AppLanguage language = AppLanguage.english,
  ThemeData? theme,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final user = testUser(id: 'viewer-1');
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mushukistanApiProvider
          .overrideWithValue(MushukistanApi(client: _client())),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(
          AuthSession.restored(accessToken: 'token', user: user),
        ),
      )),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      appStringsProvider.overrideWithValue(AppStrings.forLanguage(language)),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final screens = <String, Widget>{
    'lost pet': const LostPetDetailScreen(lostPetId: 'pet-1'),
    'adoption': const AdoptionPostDetailScreen(adoptionPostId: 'adoption-1'),
    'needs help': const PostDetailScreen(postId: 'post-1'),
  };

  for (final entry in screens.entries) {
    testWidgets(
        '${entry.key} detail fits a small phone in every language and theme',
        (tester) async {
      for (final language in AppLanguage.values) {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await _mount(tester, entry.value,
              language: language, theme: theme, textScale: 1.3);
          expect(tester.takeException(), isNull,
              reason: '${entry.key} $language ${theme.brightness}');
          // Lost pet and needs help show their status as the serious-mode
          // band under the photo; the adoption page keeps its badge.
          if (entry.key == 'adoption') {
            expect(find.byType(StatusBadge), findsOneWidget);
          } else {
            expect(find.byType(PublicationStatusBand), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    });
  }

  testWidgets('phone: actions sit over the photo, contacts in the bottom bar',
      (tester) async {
    await _mount(tester, const LostPetDetailScreen(lostPetId: 'pet-1'));
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(PublicationPhotoBar), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-content')), findsOneWidget);
    expect(find.byTooltip('Post actions'), findsOneWidget);
    expect(find.byType(PhotoCounter), findsOneWidget);

    final bar = find.byType(PublicationBottomBar);
    expect(bar, findsOneWidget);
    expect(
        find.descendant(
            of: bar,
            matching: find.widgetWithText(FilledButton, 'Contact owner')),
        findsOneWidget);
    expect(
        find.descendant(
            of: bar, matching: find.widgetWithText(OutlinedButton, 'Telegram')),
        findsOneWidget);
    // The bar is pinned: it ends at the bottom of the screen.
    expect(tester.getBottomLeft(bar).dy, 640);
    // The photo is full width, from the top.
    expect(tester.getRect(find.byType(PublicationGallery)),
        const Rect.fromLTWH(0, 0, 360, 360));
    // The whole photo, never cropped, over a blurred copy of itself.
    final photo = tester.widget<Image>(find
        .descendant(
            of: find.byType(PublicationGallery), matching: find.byType(Image))
        .first);
    expect(photo.fit, BoxFit.contain);
    expect(
        find.descendant(
            of: find.byType(PublicationGallery),
            matching: find.byType(FeedPhotoBackdrop)),
        findsOneWidget);
  });

  for (final entry in screens.entries.take(2)) {
    testWidgets(
        '${entry.key}: scrolled to the end, the comment field is above the '
        'pinned bar', (tester) async {
      await _mount(tester, entry.value);
      final bar = find.byType(PublicationBottomBar);
      expect(bar, findsOneWidget);
      final scrollable = find
          .descendant(
              of: find.byType(PublicationDetailLayout),
              matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();

      final barTop = tester.getTopLeft(bar).dy;
      final composer = tester.getRect(find.byType(TextField));
      expect(composer.top, greaterThanOrEqualTo(0));
      expect(composer.bottom, lessThanOrEqualTo(barTop));
      // The last line of the discussion is clear of the bar too.
      final empty = tester.getRect(find.text('No comments yet.'));
      expect(empty.bottom, lessThanOrEqualTo(barTop));
    });
  }

  for (final entry in screens.entries) {
    testWidgets(
        '${entry.key}, desktop: the discussion sits in the info column and its '
        'field shows above the pinned bar', (tester) async {
      await _mount(tester, entry.value);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();

      // The info column's edges, as the hairline engagement row draws them.
      final info = tester.getRect(find.byType(PublicationEngagementBar));
      final composer = tester.getRect(find.byType(TextField));
      final heading = tester.getRect(find.text('Comments'));
      expect(composer.left, moreOrLessEquals(info.left));
      expect(heading.left, moreOrLessEquals(info.left));
      expect(composer.right, lessThanOrEqualTo(info.right));
      expect(composer.top, greaterThan(info.bottom));

      // Visible on first view, clear of the contact bar when there is one.
      final bar = find.byType(PublicationBottomBar);
      double visibleBottom() =>
          bar.evaluate().isEmpty ? 800 : tester.getTopLeft(bar).dy;
      expect(composer.bottom, lessThanOrEqualTo(visibleBottom()));

      // Scrolled to the end, nothing hides behind the bar.
      final scrollable = find
          .descendant(
              of: find.byType(PublicationDetailLayout),
              matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('No comments yet.')).bottom,
          lessThanOrEqualTo(visibleBottom()));
      expect(tester.takeException(), isNull);
    });
  }

  // The test font draws every glyph as wide as it is tall, so the widths
  // below are counted in characters of the 15 px body text.
  Future<(Rect, Rect)> factRow(WidgetTester tester, double width,
      {required String label}) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: PublicationFactRow(
                label: label, value: 'View on map', onTap: () {}),
          ),
        ),
      ),
    ));
    return (
      tester.getRect(find.text(label)),
      tester.getRect(find.text('View on map')),
    );
  }

  testWidgets('fact row: label and value share a line when both fit',
      (tester) async {
    final (label, value) = await factRow(tester, 358, label: 'Last seen');
    expect(label.center.dy, moreOrLessEquals(value.center.dy));
    expect(label.height, value.height); // one line each
    expect(value.right, greaterThan(label.right));
  });

  testWidgets(
      'fact row: a long label keeps one line and the value moves under it',
      (tester) async {
    // 16 + 11 characters do not fit beside each other in 358 px; the label
    // alone does, so it must not wrap into a half-width column.
    final (label, value) =
        await factRow(tester, 358, label: 'Where last seen?');
    expect(label.height, value.height);
    expect(value.top, greaterThanOrEqualTo(label.bottom));
    expect(value.left, moreOrLessEquals(label.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner: the bottom bar offers the resolution, not contacts',
      (tester) async {
    await _mount(
        tester, const AdoptionPostDetailScreen(adoptionPostId: 'adoption-1'));
    final bar = find.byType(PublicationBottomBar);
    expect(find.descendant(of: bar, matching: find.text('Mark as rehomed')),
        findsOneWidget);
    expect(find.text('Contact owner'), findsNothing);
  });

  testWidgets('wide screens keep the app bar and the adaptive layout',
      (tester) async {
    await _mount(tester, const LostPetDetailScreen(lostPetId: 'pet-1'));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(PublicationPhotoBar), findsNothing);
    expect(find.byTooltip('Post actions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
