import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/feed/application/feed_intro.dart';
import 'package:mushukistan_frontend/features/feed/presentation/screens/feed_screen.dart';
import 'package:mushukistan_frontend/features/feed/presentation/widgets/feed_card_parts.dart';

import '../../support/fakes.dart';

Map<String, Object?> _page(List<Object?> items) => {
      'items': items,
      'next_cursor': null,
      'limit': 30,
    };

Map<String, Object?> _post(
  String id, {
  String kind = 'observation',
  Map<String, Object?>? location,
  List<String> photos = const ['invalid:'],
}) =>
    {
      'item_type': 'observation',
      'id': id,
      'kind': kind,
      'cat': {'id': 'cat-$id', 'name': 'Cat $id', 'status': 'unknown'},
      'author': {'id': 'author-1', 'name': 'Amina'},
      'photo_url': photos.first,
      'photo_urls': photos,
      'description': 'Limping near the bus stop.',
      'location': location,
      'created_at': '2026-09-01T10:00:00Z',
      'like_count': 0,
      'comment_count': 0,
      'is_liked_by_me': false,
    };

class _MemoryFeedIntroStorage implements FeedIntroStorage {
  bool dismissed = false;

  @override
  Future<bool> isDismissed() async => dismissed;

  @override
  Future<void> dismiss() async => dismissed = true;
}

const _tashkent = {'latitude': 41.3111, 'longitude': 69.2797};

void _size(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<GoRouter> _pumpRouted(
  WidgetTester tester,
  List<Object?> items, {
  AppLanguage language = AppLanguage.english,
  ThemeData? theme,
  FeedIntroStorage? introStorage,
}) async {
  final client = FakeApiClient()
    ..setHandler('GET', 'feed', (_) => _page(items));
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, __) => const FeedScreen()),
    GoRoute(
      path: '/map',
      builder: (_, state) => Scaffold(body: Text('Map ${state.uri.query}')),
    ),
    GoRoute(
      path: '/register',
      builder: (_, __) => const Scaffold(body: Text('Register screen')),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      appLanguageProvider.overrideWith((ref) => language),
      // A confirmed guest (no stored session), not an unfinished session check.
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      googleIdentityTokenProvider
          .overrideWithValue(FakeGoogleIdentityTokenProvider()),
      if (introStorage != null)
        feedIntroStorageProvider.overrideWithValue(introStorage),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light,
      routerConfig: router,
    ),
  ));
  await tester.pumpAndSettle();
  return router;
}

Map<String, Object?> _lost(String id, Object? location) => {
      'item_type': 'lost_pet',
      'id': id,
      'pet_name': 'Lost $id',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'last_seen_location': location,
      'additional_info': 'Last seen near the park',
      'is_resolved': false,
      'comment_count': 0,
      'created_at': '2026-09-01T10:00:00Z',
    };

Map<String, Object?> _adoption(String id) => {
      'item_type': 'adoption',
      'id': id,
      'pet_name': 'Adopt $id',
      'owner_phone_number': '+998901234567',
      'photo_url': 'invalid:',
      'photo_urls': ['invalid:'],
      'comment_count': 0,
      'created_at': '2026-09-01T10:00:00Z',
    };

void main() {
  group('view counts', () {
    Finder viewCount(String label) => find.descendant(
        of: find.byType(FeedViewCount), matching: find.text(label));

    testWidgets('every card kind shows its view count', (tester) async {
      _size(tester, 390, 3200);
      await _pumpRouted(tester, [
        {..._post('plain'), 'view_count': 12},
        {..._lost('lost', null), 'view_count': 7},
        {..._adoption('adopt'), 'view_count': 3},
      ]);
      expect(find.byType(FeedViewCount), findsNWidgets(3));
      for (final count in ['12', '7', '3']) {
        expect(viewCount(count), findsOneWidget);
      }
      // The count sits on the muted line of the author row, which closes the
      // card under the photo («Соседи»).
      final media =
          tester.getRect(find.byKey(const ValueKey('feed-media')).first);
      final card = tester.getRect(find.byType(FeedCardFrame).first);
      final count = tester.getRect(viewCount('12'));
      expect(count.top, greaterThanOrEqualTo(media.bottom));
      expect(count.bottom, lessThanOrEqualTo(card.bottom));
    });

    testWidgets('a card is not announced starting with "Views"',
        (tester) async {
      final handle = tester.ensureSemantics();
      _size(tester, 390, 1600);
      await _pumpRouted(tester, [
        {..._post('plain'), 'view_count': 12},
      ]);
      final card = tester
          .getSemantics(find.byType(FeedCardFrame).first)
          .getSemanticsData();
      expect(card.tooltip, isNot(contains('Views')));
      expect(card.label, isNot(startsWith('Views')));
      expect(card.label, contains('Views: 12'));
      handle.dispose();
    });

    testWidgets('shares the row with View on map at 320px', (tester) async {
      for (final language in AppLanguage.values) {
        _size(tester, 320, 2400);
        await _pumpRouted(
          tester,
          [
            {
              ..._post('help', kind: 'needs_help', location: _tashkent),
              'view_count': 1234
            },
            {..._lost('lost', _tashkent), 'view_count': 999},
          ],
          language: language,
        );
        expect(tester.takeException(), isNull, reason: language.code);
        expect(viewCount('1234'), findsOneWidget);
        expect(viewCount('999'), findsOneWidget);
      }
    });
  });

  group('Lost Pet View on map', () {
    testWidgets('opens the Map at the pet coordinates with the pet id',
        (tester) async {
      _size(tester, 390, 1400);
      await _pumpRouted(tester, [_lost('milo', _tashkent)]);
      final action = find.byKey(const ValueKey('lost-pet-view-on-map'));
      expect(action, findsOneWidget);
      // The button sits at the end of the space the action takes.
      await tester.tap(find.descendant(
          of: action, matching: find.byIcon(Icons.map_outlined)));
      await tester.pumpAndSettle();
      expect(find.text('Map lat=41.3111&lon=69.2797&lostPetId=milo'),
          findsOneWidget);
    });

    testWidgets('shows for a point exactly on the Map boundary',
        (tester) async {
      _size(tester, 390, 1400);
      await _pumpRouted(tester, [
        _lost('edge', {'latitude': 41.18, 'longitude': 69.05}),
      ]);
      expect(
          find.byKey(const ValueKey('lost-pet-view-on-map')), findsOneWidget);
    });

    testWidgets('is hidden for missing, malformed or outside locations',
        (tester) async {
      _size(tester, 390, 4000);
      await _pumpRouted(tester, [
        _lost('missing', null),
        _lost('malformed', {'latitude': 'abc', 'longitude': 'x'}),
        _lost('samarkand', {'latitude': 39.65, 'longitude': 66.96}),
        _lost('just-outside', {'latitude': 41.1799, 'longitude': 69.2}),
      ]);
      expect(find.text('LOST'), findsWidgets);
      expect(find.byKey(const ValueKey('lost-pet-view-on-map')), findsNothing);
      expect(find.text('View on map'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Cat needs help View on map', () {
    testWidgets('opens the Map at the post coordinates with needs-help focus',
        (tester) async {
      // Wide enough for the words: a narrower row shows the icon alone.
      _size(tester, 480, 1400);
      await _pumpRouted(
          tester, [_post('help', kind: 'needs_help', location: _tashkent)]);

      final action = find.byKey(const ValueKey('needs-help-view-on-map'));
      expect(action, findsOneWidget);
      expect(find.descendant(of: action, matching: find.text('View on map')),
          findsOneWidget);
      // Likes and comments stay alongside the new action.
      expect(find.byIcon(Icons.favorite_outline), findsOneWidget);
      expect(find.byTooltip('Comments'), findsOneWidget);

      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Map lat=41.3111&lon=69.2797&focus=needs_help'),
          findsOneWidget);
    });

    testWidgets('is hidden without a location or outside the Map area',
        (tester) async {
      _size(tester, 390, 3000);
      await _pumpRouted(tester, [
        _post('none', kind: 'needs_help'),
        _post('null-island',
            kind: 'needs_help', location: {'latitude': 0, 'longitude': 0}),
        _post('samarkand',
            kind: 'needs_help',
            location: {'latitude': 39.65, 'longitude': 66.96}),
      ]);
      expect(find.text('NEEDS HELP'), findsWidgets);
      expect(
          find.byKey(const ValueKey('needs-help-view-on-map')), findsNothing);
      expect(find.text('View on map'), findsNothing);
    });

    testWidgets('ordinary posts keep likes and comments only', (tester) async {
      _size(tester, 390, 1400);
      await _pumpRouted(tester, [_post('plain', location: _tashkent)]);
      expect(find.byType(FeedPostCard), findsOneWidget);
      expect(find.text('View on map'), findsNothing);
    });

    testWidgets('fits narrow screens in every language and theme',
        (tester) async {
      for (final (width, language, dark) in [
        (320.0, AppLanguage.russian, false),
        (320.0, AppLanguage.uzbek, true),
        (360.0, AppLanguage.english, true),
        (430.0, AppLanguage.russian, false),
      ]) {
        _size(tester, width, 1400);
        await _pumpRouted(
          tester,
          [_post('help', kind: 'needs_help', location: _tashkent)],
          language: language,
          theme: dark ? AppTheme.dark : AppTheme.light,
        );
        expect(tester.takeException(), isNull,
            reason: '$width ${language.code}');
        final action = find.byKey(const ValueKey('needs-help-view-on-map'));
        expect(action, findsOneWidget);
        final card = tester.getRect(find.byType(FeedCardFrame));
        expect(tester.getRect(action).right, lessThanOrEqualTo(card.right));
        // The label is whole or absent, never cut short: a row too narrow
        // for the words shows the icon alone, named by its tooltip.
        final labels = tester.widgetList<Text>(
            find.descendant(of: action, matching: find.byType(Text)));
        for (final text in labels) {
          final box = tester.renderObject<RenderParagraph>(
              find.descendant(of: action, matching: find.text(text.data!)));
          expect(box.didExceedMaxLines, isFalse,
              reason: '$width ${language.code}');
        }
        if (labels.isEmpty) {
          expect(find.descendant(of: action, matching: find.byType(IconButton)),
              findsOneWidget);
          expect(
              tester
                  .getSize(find.descendant(
                      of: action, matching: find.byType(IconButton)))
                  .shortestSide,
              greaterThanOrEqualTo(44));
        }
      }
    });
  });

  testWidgets('each feed card has the post actions menu at the bottom right',
      (tester) async {
    _size(tester, 390, 1400);
    await _pumpRouted(tester, [_post('one')]);
    final card = find.byType(FeedCardFrame).first;
    final menu =
        find.descendant(of: card, matching: find.byTooltip('Post actions'));
    expect(menu, findsOneWidget);
    final cardRect = tester.getRect(card);
    final menuRect = tester.getRect(menu);
    expect(cardRect.right - menuRect.right, lessThan(24));
    // On the author row that closes the card.
    expect(cardRect.bottom - menuRect.bottom, lessThan(24));
  });

  testWidgets('trackpad drags scroll the feed, only touch swipes photos',
      (tester) async {
    _size(tester, 390, 1400);
    await _pumpRouted(tester, [
      _post('multi', photos: ['invalid:1', 'invalid:2', 'invalid:3'])
    ]);
    final media = find.byKey(const ValueKey('feed-media'));
    expect(find.text('1 / 3'), findsOneWidget);

    // Two-finger trackpad gesture that drifts sideways: photo stays.
    final trackpad =
        await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await trackpad.panZoomStart(tester.getCenter(media));
    for (var i = 1; i <= 10; i++) {
      await trackpad.panZoomUpdate(tester.getCenter(media),
          pan: Offset(-25.0 * i, -4.0 * i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await trackpad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.dragFrom(tester.getCenter(media), const Offset(-250, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);

    // A finger swipe on a phone still changes the photo.
    await tester.dragFrom(tester.getCenter(media), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);

    // And the arrow button still works for desktop users.
    await tester.tap(find.byTooltip('Next photo'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('wheel or web-trackpad scroll over photos scrolls the feed',
      (tester) async {
    _size(tester, 390, 900);
    await _pumpRouted(tester, [
      _post('multi', photos: ['invalid:1', 'invalid:2', 'invalid:3']),
      _post('two'),
      _post('three'),
    ]);
    final media = find.byKey(const ValueKey('feed-media')).first;
    final topBefore = tester.getTopLeft(media).dy;
    // Browsers deliver trackpad scrolling as wheel events; this one drifts
    // sideways while mostly going down.
    final pointer = TestPointer(1, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(pointer.hover(tester.getCenter(media)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(80, 120)));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget, reason: 'photo must not change');
    expect(tester.getTopLeft(media).dy, lessThan(topBefore),
        reason: 'feed scrolled down');
  });

  group('feed introduction', () {
    const tips = [
      'Map – cats and pet places nearby',
      // UX-04: the Forum is named for newcomers.
      'Forum – ask and answer questions',
      'Add – post a cat you saw',
      'Lost pets – help them get home',
      'Adoption – find or give a home',
    ];

    testWidgets('is compact on phones and its sign-up button works',
        (tester) async {
      _size(tester, 390, 1400);
      await _pumpRouted(tester, [_post('one')]);

      final card = find.byKey(const ValueKey('feed-intro'));
      final more = find.byKey(const ValueKey('feed-intro-more'));
      final close = find.byKey(const ValueKey('feed-intro-close'));
      Finder inCard(String text) =>
          find.descendant(of: card, matching: find.text(text));

      // Collapsed by default: one row with the title, "More details" and
      // the close button, so the first photo stays on screen.
      expect(inCard('What you can do here'), findsOneWidget);
      expect(find.descendant(of: more, matching: find.text('More details')),
          findsOneWidget);
      for (final line in tips) {
        expect(inCard(line), findsNothing);
      }
      expect(find.text('Create account'), findsNothing);
      // flutter_test renders text in a wide square-glyph font, so the title
      // wraps to two lines here; the row is still one 44px target high.
      final collapsedHeight = tester.getSize(card).height;
      expect(collapsedHeight, lessThanOrEqualTo(56));
      expect(tester.getSize(more).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      final title = tester.widget<Text>(inCard('What you can do here'));
      expect(title.style?.fontSize, greaterThanOrEqualTo(16));
      expect(tester.getTopLeft(find.byType(FeedCardFrame)).dy, lessThan(200));

      // "More details" opens the list in place.
      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final line in tips) {
        expect(inCard(line), findsOneWidget);
      }
      expect(find.descendant(of: more, matching: find.text('Show less')),
          findsOneWidget);
      expect(tester.getSize(card).height, greaterThan(collapsedHeight));
      // Tips are 13px in the body colour (owner decision, 2026-12-13).
      final tip = tester.widget<Text>(inCard('Add – post a cat you saw'));
      expect(tip.style?.fontSize, greaterThanOrEqualTo(13));

      // And closes it again.
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(inCard(tips.first), findsNothing);
      expect(tester.getSize(card).height, collapsedHeight);

      // The sign-up button is in the opened list and works.
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Register screen'), findsOneWidget);
    });

    testWidgets('shows the whole list without a toggle from 600px',
        (tester) async {
      _size(tester, 600, 1400);
      await _pumpRouted(tester, [_post('one')]);
      final card = find.byKey(const ValueKey('feed-intro'));
      for (final line in tips) {
        expect(find.descendant(of: card, matching: find.text(line)),
            findsOneWidget);
      }
      expect(find.byKey(const ValueKey('feed-intro-more')), findsNothing);
      expect(find.text('Create account'), findsOneWidget);
    });

    testWidgets('closing it hides it and is remembered', (tester) async {
      _size(tester, 390, 1400);
      final storage = _MemoryFeedIntroStorage();
      await _pumpRouted(tester, [_post('one')], introStorage: storage);
      expect(find.byKey(const ValueKey('feed-intro')), findsOneWidget);

      // Closing works from the opened list as well as from the row.
      await tester.tap(find.byKey(const ValueKey('feed-intro-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-intro-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-intro')), findsNothing);
      expect(storage.dismissed, isTrue);

      // A later launch on the same device does not show it again.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpRouted(tester, [_post('one')], introStorage: storage);
      expect(find.byKey(const ValueKey('feed-intro')), findsNothing);
      expect(find.byType(FeedPostCard), findsOneWidget);
    });

    testWidgets('fits 320px in all languages and themes', (tester) async {
      for (final language in AppLanguage.values) {
        for (final dark in [false, true]) {
          _size(tester, 320, 1400);
          await _pumpRouted(tester, [_post('one')],
              language: language, theme: dark ? AppTheme.dark : AppTheme.light);
          expect(tester.takeException(), isNull, reason: language.code);
          expect(
              find.byKey(const ValueKey('feed-intro-close')), findsOneWidget);
          // The row, and then the opened list with the sign-up button.
          expect(find.byType(FilledButton), findsNothing);
          await tester.tap(find.byKey(const ValueKey('feed-intro-more')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: language.code);
          expect(find.byType(FilledButton), findsOneWidget);
        }
      }
    });
  });

  group('Feed media frame', () {
    Future<void> pumpMedia(WidgetTester tester, double width,
        {List<String> photos = const ['invalid:a', 'invalid:b']}) async {
      _size(tester, width, 1200);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width - 24,
              child: FeedMedia(
                photoUrl: photos.first,
                photoUrls: photos,
                strings: AppStrings.forLanguage(AppLanguage.english),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    test('backdrop renders once into a small bitmap at device resolution',
        () async {
      // A half-red, half-blue portrait source.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 30, 80),
          Paint()..color = const Color(0xFFFF0000));
      canvas.drawRect(const Rect.fromLTWH(30, 0, 30, 80),
          Paint()..color = const Color(0xFF0000FF));
      final source = await recorder.endRecording().toImage(60, 80);

      for (final (frame, ratio) in [
        (const Size(366, 366), 2.625),
        (const Size(728, 420), 1.0),
      ]) {
        final image = await renderFeedBackdrop(source, frame, ratio);
        expect(
            image.width, (frame.width / feedBackdropDownscale * ratio).ceil());
        expect(image.height,
            (frame.height / feedBackdropDownscale * ratio).ceil());
        // The blur blends the two halves at the seam instead of a hard edge.
        final bytes = (await image.toByteData())!;
        final mid = image.height ~/ 2;
        final seam = (mid * image.width + image.width ~/ 2) * 4;
        expect(bytes.getUint8(seam), inExclusiveRange(10, 245)); // red
        expect(bytes.getUint8(seam + 2), inExclusiveRange(10, 245)); // blue
        image.dispose();
      }
      source.dispose();
    });

    testWidgets('frame is fixed, photos whole, and responsive', (tester) async {
      for (final width in [320.0, 360.0, 390.0, 430.0, 800.0, 1280.0]) {
        await pumpMedia(tester, width);
        final frame = tester.getSize(find.byKey(const ValueKey('feed-media')));
        final cardWidth = width - 24;
        // Square without the navigation rail, wide beside it; never taller
        // than 420.
        final expected =
            (width < 720 ? cardWidth : cardWidth * 0.6).clamp(0, 420);
        expect(frame.height, moreOrLessEquals(expected.toDouble()),
            reason: '$width');
        // Photos are never cropped (a portrait cat lost its head and ears
        // when they were): contained over a blurred copy of themselves.
        final image = tester.widget<Image>(find.byType(Image).first);
        expect(image.fit, BoxFit.contain);
        expect(find.byType(FeedPhotoBackdrop), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'the first photo is the thumbnail on phones and the full photo '
        'beside the navigation rail', (tester) async {
      const full = 'https://media.mushukistan.uz/posts/full.jpg';
      const second = 'https://media.mushukistan.uz/posts/second.jpg';
      const thumb = 'https://media.mushukistan.uz/posts/thumb.jpg';
      String url(Image image) {
        var provider = image.image;
        if (provider is ResizeImage) provider = provider.imageProvider;
        return (provider as NetworkImage).url;
      }

      for (final (width, expected) in [
        (360.0, thumb),
        (719.0, thumb),
        (720.0, full),
        (1280.0, full),
      ]) {
        _size(tester, width, 1200);
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(width),
          theme: AppTheme.light,
          home: Scaffold(
            body: FeedMedia(
              photoUrl: full,
              thumbUrl: thumb,
              photoUrls: const [full, second],
              strings: AppStrings.forLanguage(AppLanguage.english),
            ),
          ),
        ));
        expect(url(tester.widget<Image>(find.byType(Image).first)), expected,
            reason: '$width');
        // The gallery keeps every photo either way.
        expect(find.text('1 / 2'), findsOneWidget, reason: '$width');
      }
    });

    testWidgets('failed photos show the fallback and no backdrop',
        (tester) async {
      await pumpMedia(tester, 390, photos: const ['invalid:only']);
      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
    });

    testWidgets('gallery controls are compact with 48px hit areas',
        (tester) async {
      await pumpMedia(tester, 390);
      final next = find.byTooltip('Next photo');
      expect(next, findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      final hit = tester.getSize(
          find.ancestor(of: next, matching: find.byType(IconButton)).first);
      expect(hit.width, greaterThanOrEqualTo(48));
      expect(hit.height, greaterThanOrEqualTo(48));
      final disc = tester.getSize(find
          .descendant(
              of: find.byType(IconButton), matching: find.byType(Material))
          .first);
      expect(disc.width, lessThanOrEqualTo(36));

      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.byTooltip('Previous photo'), findsOneWidget);
    });
  });
}
