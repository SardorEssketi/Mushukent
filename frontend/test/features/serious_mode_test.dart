// Serious mode (owner decision, warmth pass «Соседи»): the lost-pet and the
// needs-help detail pages run inside SeriousMode, show their status as a
// full-width band under the photo, and never render a sticker or the mascot.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_mascot.dart';
import 'package:mushukistan_frontend/core/widgets/serious_mode.dart';
import 'package:mushukistan_frontend/core/widgets/sticker.dart';
import 'package:mushukistan_frontend/features/adoption_posts/presentation/screens/adoption_post_detail_screen.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/screens/post_detail_screen.dart';
import 'package:mushukistan_frontend/features/posts/presentation/widgets/publication_detail_parts.dart';

import '../support/fakes.dart';

Map<String, Object?> _comments() =>
    {'items': <Object>[], 'next_cursor': null, 'limit': 20};

FakeApiClient _client({bool resolved = false}) => FakeApiClient()
  ..setHandler(
      'GET',
      'lost-pets/pet-1',
      (_) => {
            'id': 'pet-1',
            'pet_name': 'Mittens',
            'author': {'id': 'owner-1', 'name': 'Owner'},
            'owner_phone_number': '+998 90 123 45 67',
            'contact_available': true,
            'photo_url': 'https://example.com/pet.jpg',
            'photo_urls': ['https://example.com/pet.jpg'],
            'last_seen_location': {'latitude': 41.3, 'longitude': 69.25},
            'additional_info': 'Red collar with a small bell.',
            'created_at': '2026-09-28T09:00:00Z',
            'is_resolved': resolved,
            'comment_count': 0,
          })
  ..setHandler('GET', 'lost-pets/pet-1/comments', (_) => _comments())
  ..setHandler(
      'GET',
      'posts/post-1',
      (_) => {
            'id': 'post-1',
            'cat': {'id': 'cat-1', 'status': 'unknown', 'name': 'Ugolyok'},
            'author': {'id': 'owner-1', 'name': 'Amina'},
            'photo_url': 'https://example.com/cat.jpg',
            'photo_urls': ['https://example.com/cat.jpg'],
            'description': 'Limps on the left paw, near the bakery.',
            'kind': 'needs_help',
            'created_at': '2026-10-01T00:00:00Z',
            'like_count': 3,
            'comment_count': 1,
            'view_count': 12,
            'is_liked_by_me': false,
          })
  ..setHandler('GET', 'posts/post-1/comments', (_) => _comments())
  ..setHandler(
      'GET',
      'adoption-posts/adoption-1',
      (_) => {
            'id': 'adoption-1',
            'pet_name': 'Luna',
            'author': {'id': 'owner-1', 'name': 'Owner'},
            'owner_phone_number': '+998 90 123 45 67',
            'photo_url': 'https://example.com/pet.jpg',
            'photo_urls': ['https://example.com/pet.jpg'],
            'created_at': '2026-09-28T09:00:00Z',
            'is_resolved': false,
            'comment_count': 0,
          })
  ..setHandler('GET', 'adoption-posts/adoption-1/comments', (_) => _comments());

Future<void> _mount(
  WidgetTester tester,
  Widget screen, {
  ThemeData? theme,
  AppLanguage language = AppLanguage.english,
  bool resolved = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      mushukistanApiProvider.overrideWithValue(
          MushukistanApi(client: _client(resolved: resolved))),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(AuthSession.restored(
          accessToken: 'token',
          user: testUser(id: 'viewer-1'),
        )),
      )),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      appStringsProvider.overrideWithValue(AppStrings.forLanguage(language)),
    ],
    child: MaterialApp(theme: theme ?? AppTheme.light, home: screen),
  ));
  await tester.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final serious = <String, (Widget, String)>{
    'lost pet': (const LostPetDetailScreen(lostPetId: 'pet-1'), 'Lost pet'),
    'needs help': (const PostDetailScreen(postId: 'post-1'), 'Cat needs help'),
  };

  for (final MapEntry(key: name, value: (screen, word)) in serious.entries) {
    testWidgets('$name detail runs in serious mode with no playful widgets',
        (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await _mount(tester, screen, theme: theme);
        expect(tester.takeException(), isNull);
        expect(find.byType(SeriousMode), findsOneWidget,
            reason: '$name must be wrapped in SeriousMode');
        // The whole page, including the bottom bar, is inside it.
        expect(
          find.descendant(
              of: find.byType(SeriousMode), matching: find.byType(Scaffold)),
          findsOneWidget,
        );
        expect(find.byType(Sticker), findsNothing);
        expect(find.byType(AppMascot), findsNothing);
        // Nothing is rotated: no tilted badge or card. (The Scaffold's own
        // floating-button transition is not content.)
        final rotated = tester
            .widgetList(find.byWidgetPredicate((w) =>
                w is Transform && w.transform.getRotation()[1].abs() > 1e-6))
            .where((w) => find
                .ancestor(
                    of: find.byWidget(w),
                    matching: find.byType(RotationTransition))
                .evaluate()
                .isEmpty);
        expect(rotated, isEmpty);
        expect(find.text(word.toUpperCase()), findsOneWidget);
      }
    });

    testWidgets(
        '$name: the status band is full width under the photo and its word '
        'has at least 4.5:1 contrast', (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await _mount(tester, screen, theme: theme);
        final band = find.byKey(const ValueKey('publication-status-band'));
        expect(band, findsOneWidget);
        final rect = tester.getRect(band);
        final photo = tester.getRect(find.byType(PublicationGallery));
        expect(rect.left, 0);
        expect(rect.width, 390);
        expect(rect.top, photo.bottom);

        final fill = tester.widget<Container>(band).color!;
        final text = tester.widget<Text>(
            find.descendant(of: band, matching: find.text(word.toUpperCase())));
        expect(_contrast(fill, text.style!.color!), greaterThanOrEqualTo(4.5),
            reason: '$name ${theme.brightness}');
        final icon = tester.widget<Icon>(
            find.descendant(of: band, matching: find.byType(Icon)));
        expect(icon.color, text.style!.color);
        // The date sits on the band too, after the word.
        final texts = tester
            .widgetList<Text>(
                find.descendant(of: band, matching: find.byType(Text)))
            .map((t) => t.data)
            .toList();
        expect(texts, hasLength(2));
        expect(texts.last, isNotEmpty);
      }
    });
  }

  testWidgets('lost and help bands use the status colours', (tester) async {
    await _mount(tester, const LostPetDetailScreen(lostPetId: 'pet-1'));
    Color fill() => tester
        .widget<Container>(
            find.byKey(const ValueKey('publication-status-band')))
        .color!;
    expect(fill(), AppPalette.lost);
    await _mount(tester, const PostDetailScreen(postId: 'post-1'));
    expect(fill(), AppPalette.help);
  });

  testWidgets('a found pet keeps serious mode with a green band',
      (tester) async {
    await _mount(tester, const LostPetDetailScreen(lostPetId: 'pet-1'),
        resolved: true);
    expect(find.byType(SeriousMode), findsOneWidget);
    final band = tester.widget<Container>(
        find.byKey(const ValueKey('publication-status-band')));
    expect(band.color, AppPalette.home);
  });

  testWidgets('the contact button is a full-width ink button, 56 high',
      (tester) async {
    await _mount(tester, const LostPetDetailScreen(lostPetId: 'pet-1'));
    final button = find.widgetWithText(FilledButton, 'Contact Owner');
    expect(button, findsOneWidget);
    final rect = tester.getRect(button);
    expect(rect.height, greaterThanOrEqualTo(56));
    expect(rect.width, greaterThanOrEqualTo(390 - 2 * 16 - 1));
    final fill =
        tester.widget<FilledButton>(button).style?.backgroundColor?.resolve({});
    // The themed primary fill: ink in the light theme.
    expect(fill ?? AppTheme.light.colorScheme.primary, AppPalette.ink);
  });

  testWidgets('a needs-help page gets no contact button it did not have',
      (tester) async {
    await _mount(tester, const PostDetailScreen(postId: 'post-1'));
    expect(find.byType(PublicationBottomBar), findsNothing);
  });

  testWidgets('the adoption page is not serious', (tester) async {
    await _mount(
        tester, const AdoptionPostDetailScreen(adoptionPostId: 'adoption-1'));
    expect(find.byType(SeriousMode), findsNothing);
    expect(find.byKey(const ValueKey('publication-status-band')), findsNothing);
  });

  testWidgets('a sticker placed in a serious screen fails the build',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: SeriousMode(child: Sticker(StickerKind.paw)),
    ));
    expect(tester.takeException(), isFlutterError);
  });
}
