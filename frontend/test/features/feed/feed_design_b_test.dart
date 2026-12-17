import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/share/content_share.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/feed/application/feed_intro.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';
import 'package:mushukistan_frontend/features/feed/presentation/widgets/feed_card_parts.dart';

import '../../support/fakes.dart';

/// Design B "Чистый город": posts run edge to edge, the actions sit under the
/// photo, and a status is a badge with its word.

const _tashkent = {'latitude': 41.3111, 'longitude': 69.2797};

Map<String, Object?> _page(List<Object?> items) => {
      'items': items,
      'next_cursor': null,
      'limit': 30,
    };

Map<String, Object?> _post(
  String id, {
  String kind = 'observation',
  bool liked = false,
  bool saved = false,
  Object? location,
}) =>
    {
      'item_type': 'observation',
      'id': id,
      'kind': kind,
      'cat': {'id': 'cat-$id', 'name': 'Cat $id', 'status': 'healthy'},
      'author': {
        'id': 'author-1',
        'name': 'Abdurakhmonova Gulnorakhon Shavkatovna-Tashkentskaya',
      },
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:', 'invalid:second', 'invalid:third'],
      'description': 'A calm cat near the bakery. ' * 6,
      'location': location,
      'created_at': '2026-09-01T10:00:00Z',
      'like_count': 1234,
      'comment_count': 567,
      'view_count': 98765,
      'is_liked_by_me': liked,
      'is_saved_by_me': saved,
    };

Map<String, Object?> _lost(String id) => {
      'item_type': 'lost_pet',
      'id': id,
      'pet_name': 'Lost Milo',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'last_seen_location': _tashkent,
      'additional_info': 'Last seen near the park',
      'is_resolved': false,
      'comment_count': 5,
      'view_count': 1234,
      'created_at': '2026-09-01T10:00:00Z',
    };

Map<String, Object?> _adoption(String id) => {
      'item_type': 'adoption',
      'id': id,
      'pet_name': 'Rehome Luna',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'comment_count': 0,
      'created_at': '2026-09-01T10:00:00Z',
    };

class _DismissedIntro implements FeedIntroStorage {
  @override
  Future<bool> isDismissed() async => true;

  @override
  Future<void> dismiss() async {}
}

void _size(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<FakeApiClient> _pump(
  WidgetTester tester,
  List<Object?> items, {
  bool authenticated = false,
  AppLanguage language = AppLanguage.english,
  ThemeData? theme,
  double textScale = 1,
  List<String>? shared,
  Key? key,
}) async {
  final client = FakeApiClient()
    ..setHandler('GET', 'feed', (_) => _page(items))
    ..setHandler('POST', 'posts/one/saved', (_) => null)
    ..setHandler('DELETE', 'posts/one/saved', (_) => null)
    ..setHandler('POST', 'posts/one/likes',
        (_) => {'liked': true, 'like_count': 1235})
    ..setHandler('DELETE', 'posts/one/likes', (_) => null);
  await tester.pumpWidget(ProviderScope(
    key: key,
    overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      appLanguageProvider.overrideWith((ref) => language),
      feedIntroStorageProvider.overrideWithValue(_DismissedIntro()),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: authenticated
            ? SessionRestoreSuccess(AuthSession.restored(
                accessToken: 'test-token',
                user: testUser(),
              ))
            : const SessionRestoreMissing(),
      )),
      googleIdentityTokenProvider.overrideWithValue(
        FakeGoogleIdentityTokenProvider(),
      ),
      if (shared != null)
        systemShareProvider
            .overrideWithValue((text, origin) async => shared.add(text)),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: const FeedScreen(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return client;
}

void main() {
  testWidgets(
      'every post kind fits 360dp in each language and theme, also at large text',
      (tester) async {
    final items = [
      _post('one'),
      _post('help', kind: 'needs_help', location: _tashkent),
      _lost('lost'),
      _adoption('adopt'),
    ];
    for (final language in AppLanguage.values) {
      for (final dark in [false, true]) {
        for (final textScale in [1.0, 1.3]) {
          for (final authenticated in [false, true]) {
            _size(tester, 360, 4000);
            final reason =
                '${language.code} dark=$dark x$textScale in=$authenticated';
            await _pump(
              tester,
              items,
              language: language,
              theme: dark ? AppTheme.dark : AppTheme.light,
              textScale: textScale,
              authenticated: authenticated,
              key: ValueKey(reason),
            );
            expect(tester.takeException(), isNull, reason: reason);
            expect(find.byType(FeedCardFrame), findsNWidgets(4),
                reason: reason);
            // «Соседи»: a matted card on the oat board, 12px of board on
            // each side, the photo inside a 4px mat.
            for (final media in tester
                .widgetList(find.byKey(const ValueKey('feed-media')))) {
              final rect = tester.getRect(find.byWidget(media));
              expect(rect.left, 12 + 4, reason: reason);
              expect(rect.width, 360 - 2 * (12 + 4), reason: reason);
            }
            expect(
              find.descendant(
                  of: find.byType(FeedCardFrame), matching: find.byType(Card)),
              findsNothing,
              reason: reason,
            );
          }
        }
      }
    }
  });

  testWidgets('a status post shows its status as a badge with the word',
      (tester) async {
    _size(tester, 390, 4000);
    await _pump(tester, [
      _post('help', kind: 'needs_help'),
      _lost('lost'),
      _adoption('adopt'),
      _post('plain'),
    ]);
    final badges = tester
        .widgetList<FeedStatusBadge>(find.byType(FeedStatusBadge))
        .toList();
    // A short word on the badge, the full status name for screen readers.
    // A plain cat post has no badge.
    expect(
      [for (final badge in badges) (badge.kind, badge.label)],
      [
        (FeedKind.needsHelp, 'Needs help'),
        (FeedKind.lostPet, 'Lost'),
        (FeedKind.rehoming, 'Looking for a home'),
      ],
    );
    // (The label is part of the post's merged description.)
    expect(find.bySemanticsLabel(RegExp('Cat needs help')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Lost pet')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Adoption')), findsWidgets);
    // The long badge under the photo is gone.
    expect(find.byType(StatusBadge), findsNothing);
    for (final badge in find.byType(FeedStatusBadge).evaluate()) {
      final finder = find.byWidget(badge.widget);
      // Never colour alone: each badge carries an icon next to its word.
      expect(find.descendant(of: finder, matching: find.byType(Icon)),
          findsOneWidget);
      // On the photo, 10px from its top-left corner, 26 high.
      final media = tester.getRect(find
          .ancestor(
              of: finder, matching: find.byKey(const ValueKey('feed-media')))
          .first);
      final rect = tester.getRect(find
          .descendant(of: finder, matching: find.byType(Container))
          .first);
      expect(rect.left - media.left, 10);
      expect(rect.top - media.top, 10);
      expect(rect.height, 26);
    }
  });

  testWidgets(
      'the photo badge is a solid status fill with readable text in both '
      'themes and every language at 360px', (tester) async {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final language in AppLanguage.values) {
      for (final dark in [false, true]) {
        _size(tester, 360, 4000);
        final reason = '${language.code} dark=$dark';
        await _pump(
          tester,
          [_post('help', kind: 'needs_help'), _lost('lost'), _adoption('a')],
          language: language,
          theme: dark ? AppTheme.dark : AppTheme.light,
          key: ValueKey(reason),
        );
        expect(tester.takeException(), isNull, reason: reason);
        final badges = find.byType(FeedStatusBadge);
        expect(badges, findsNWidgets(3), reason: reason);
        for (final element in badges.evaluate()) {
          final finder = find.byWidget(element.widget);
          final box = tester.widget<Container>(find
              .descendant(of: finder, matching: find.byType(Container))
              .first);
          final fill = (box.decoration! as BoxDecoration).color!;
          // Solid, so it reads over any photo.
          expect(fill.a, 1.0, reason: reason);
          final text = tester.widget<Text>(
              find.descendant(of: finder, matching: find.byType(Text)));
          expect(text.style!.fontSize, 12, reason: reason);
          // Nunito 800, uppercase (straight, plain, no rotation).
          expect(text.style!.fontWeight, FontWeight.w800, reason: reason);
          expect(text.style!.fontFamily, AppTheme.displayFamily,
              reason: reason);
          expect(contrast(fill, text.style!.color!), greaterThanOrEqualTo(4.5),
              reason: '$reason ${text.data}');
          // The whole word fits on a 360px photo.
          final media =
              tester.getRect(find.byKey(const ValueKey('feed-media')).first);
          expect(tester.getRect(finder).right, lessThanOrEqualTo(media.right),
              reason: reason);
          final painter = TextPainter(
            text: TextSpan(text: text.data, style: text.style),
            textDirection: TextDirection.ltr,
          )..layout();
          expect(
              tester
                  .getSize(find.descendant(
                      of: finder, matching: find.byType(Text)))
                  .width,
              greaterThanOrEqualTo(painter.width - 0.5),
              reason: '$reason ${text.data} is not cut');
          painter.dispose();
        }
      }
    }
  });

  testWidgets('the liked heart is filled with the liked colour, the outline '
      'is ink', (tester) async {
    _size(tester, 390, 2400);
    await _pump(tester, [_post('liked', liked: true), _post('plain')]);
    final scheme = AppTheme.light.colorScheme;
    expect(tester.widget<Icon>(find.byIcon(Icons.favorite)).color,
        AppColors.light.liked);
    expect(tester.widget<Icon>(find.byIcon(Icons.favorite_outline)).color,
        scheme.onSurface);
    // The liked colour is never a text colour: the count stays ink.
    final likedCount = tester.widget<Text>(find
        .descendant(
            of: find.ancestor(
                of: find.byIcon(Icons.favorite),
                matching: find.byType(FeedCountAction)),
            matching: find.text('1234'))
        .first);
    expect(likedCount.style?.color, scheme.onSurface);
  });

  testWidgets('Save in the actions row saves the post and fills the bookmark',
      (tester) async {
    _size(tester, 390, 1400);
    final client = await _pump(tester, [_post('one')], authenticated: true);
    final save = find.byKey(const ValueKey('feed-save:one'));
    expect(find.byTooltip('Save'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_outline_rounded), findsOneWidget);
    // It closes the actions row, at the right edge of the card.
    final card = tester.getRect(find.byType(FeedCardFrame));
    expect(tester.getRect(save).right, greaterThan(card.right - 24));

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
        client.calls
            .where((c) => c.method == 'POST' && c.path == 'posts/one/saved'),
        hasLength(1));
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    expect(find.byTooltip('Remove from saved'), findsOneWidget);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
        client.calls
            .where((c) => c.method == 'DELETE' && c.path == 'posts/one/saved'),
        hasLength(1));
    expect(find.byIcon(Icons.bookmark_outline_rounded), findsOneWidget);
  });

  testWidgets('Save follows the menu rule: not for guests or Needs help',
      (tester) async {
    _size(tester, 390, 2400);
    await _pump(tester, [_post('one')]);
    expect(find.byKey(const ValueKey('feed-save:one')), findsNothing);

    await _pump(tester, [_post('one', kind: 'needs_help')],
        authenticated: true, key: const ValueKey('signed-in'));
    expect(find.byKey(const ValueKey('feed-save:one')), findsNothing);
  });

  testWidgets('Share in the actions row opens the share menu for the link',
      (tester) async {
    _size(tester, 390, 4000);
    final shared = <String>[];
    await _pump(tester, [_post('one'), _lost('lost'), _adoption('adopt')],
        shared: shared);
    expect(find.byTooltip('Share'), findsNWidgets(3));

    for (final key in [
      'feed-share:post:one',
      'feed-share:lost_pet:lost',
      'feed-share:adoption_post:adopt',
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      // More… in the share menu: the system share sheet.
      await tester.tap(find.byKey(const ValueKey('share-sheet:system')));
      await tester.pumpAndSettle();
    }
    expect(shared, hasLength(3));
    expect(shared[0], contains('/posts/one?src=share'));
    expect(shared[1], contains('/lost-pets/lost?src=share'));
    expect(shared[2], contains('/adoption-posts/adopt?src=share'));
    // Sharing does not open the post.
    expect(find.byType(FeedScreen), findsOneWidget);
  });

  testWidgets('wide layouts keep the centred column and round the photo',
      (tester) async {
    _size(tester, 1280, 1400);
    await _pump(tester, [_post('one')]);
    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byType(FeedCardFrame));
    expect(card.left, greaterThan(0));
    expect(card.width, lessThanOrEqualTo(760));
    final clip = tester.widget<ClipRRect>(find
        .ancestor(
            of: find.byKey(const ValueKey('feed-media')),
            matching: find.byType(ClipRRect))
        .first);
    expect(clip.borderRadius, BorderRadius.circular(AppRadii.mattedPhoto));
  });

  testWidgets('«Соседи»: matted cards on the oat board in both themes',
      (tester) async {
    for (final (theme, colors) in [
      (AppTheme.light, AppColors.light),
      (AppTheme.dark, AppColors.dark),
    ]) {
      _size(tester, 390, 2400);
      await _pump(tester, [_post('one'), _lost('lost')],
          theme: theme, key: ValueKey(theme.brightness));
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, colors.board);
      final mat = tester.widget<Material>(find
          .descendant(
              of: find.byType(FeedCardFrame).first,
              matching: find.byType(Material))
          .first);
      expect(mat.color, colors.mat);
      expect(mat.elevation, 0);
      expect(
        (mat.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AppRadii.mattedCard),
      );
      // Titles are Nunito.
      final title = tester.widget<Text>(find.text('Cat one'));
      expect(title.style?.fontFamily, AppTheme.displayFamily);
    }
  });

  testWidgets('a like pops the heart with paws on the tapped card only',
      (tester) async {
    _size(tester, 390, 2400);
    await _pump(tester, [_post('one'), _post('two')], authenticated: true);
    final paws = find.byKey(const ValueKey('feed-like-paws'));
    expect(paws, findsNothing);

    await tester.tap(find.byTooltip('Like').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(paws, findsOneWidget);
    final scaled = find.ancestor(
        of: find.byIcon(Icons.favorite), matching: find.byType(Transform));
    expect(scaled, findsWidgets);
    await tester.pumpAndSettle();
    expect(paws, findsNothing);
    expect(tester.widget<Icon>(find.byIcon(Icons.favorite)).color,
        AppColors.light.liked);

    // Unliking does not pop.
    await tester.tap(find.byTooltip('Unlike'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(paws, findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('under reduced motion a like only swaps the icon and colour',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    _size(tester, 390, 2400);
    await _pump(tester, [_post('one')], authenticated: true);
    await tester.tap(find.byTooltip('Like'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('feed-like-paws')), findsNothing);
    expect(tester.widget<Icon>(find.byIcon(Icons.favorite)).color,
        AppColors.light.liked);
    await tester.pumpAndSettle();
  });
}
