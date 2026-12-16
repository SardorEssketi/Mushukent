import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mushukistan_frontend/core/navigation/tab_actions.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/location/location_service.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/sticker.dart';
import 'package:mushukistan_frontend/features/notifications/application/notification_push.dart';
import 'package:mushukistan_frontend/features/add_observation/application/add_observation_controller.dart';
import 'package:mushukistan_frontend/features/add_observation/presentation/screens/add_observation_details_screen.dart';
import 'package:mushukistan_frontend/features/add_observation/presentation/screens/add_observation_screen.dart';

import '../../support/fakes.dart';

Map<String, Object?> _profile({String? phone}) => {
      'id': 'owner-one',
      'email': 'owner@example.com',
      'name': 'Owner',
      'phone_number': phone,
      'registered_at': '2026-01-01T00:00:00Z',
      'observation_count': 0,
      'total_likes_received': 0,
      'comment_count': 0,
    };

void _size(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<(ProviderContainer, GoRouter)> _mount(
  WidgetTester tester,
  FakeApiClient client, {
  AppLanguage language = AppLanguage.english,
}) async {
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
    appLanguageProvider.overrideWith((ref) => language),
  ]);
  addTearDown(container.dispose);
  final router = GoRouter(initialLocation: '/add', routes: [
    GoRoute(
      path: '/feed',
      builder: (_, __) => const Scaffold(body: Text('Feed destination')),
    ),
    GoRoute(
      path: '/posts/:id',
      builder: (_, state) =>
          Scaffold(body: Text('Post page ${state.pathParameters['id']}')),
    ),
    GoRoute(
      path: '/add',
      builder: (_, __) => const AddObservationScreen(),
      routes: [
        GoRoute(
            path: 'details',
            builder: (_, __) => const AddObservationDetailsScreen()),
        GoRoute(
            path: 'location',
            builder: (_, __) => Consumer(builder: (context, ref, child) {
                  final state = ref.watch(addObservationControllerProvider);
                  return Scaffold(body: Text('Location kind: ${state.kind}'));
                })),
        GoRoute(
            path: 'lost-pet',
            builder: (_, __) => const Scaffold(body: Text('Lost Pet form'))),
        GoRoute(
            path: 'adoption',
            builder: (_, __) => const Scaffold(body: Text('Rehoming form'))),
      ],
    ),
    GoRoute(
        path: '/profile/edit',
        builder: (_, __) => const Scaffold(body: Text('Edit Profile route'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return (container, router);
}

const _addPhotoTile = ValueKey('cat-post-add-photo');

void main() {
  testWidgets('Create shows four cards in a compact wide grid', (tester) async {
    _size(tester, 1280);
    await _mount(tester, FakeApiClient());
    expect(find.text('Cat post'), findsOneWidget);
    expect(find.text('Cat needs help'), findsOneWidget);
    expect(find.text('Lost pet'), findsOneWidget);
    expect(find.text('Find a new home'), findsOneWidget);
    expect(
        find.text('Choose a type: it decides who sees the post.'),
        findsOneWidget);
    final first = tester.getTopLeft(find.text('Cat post'));
    final second = tester.getTopLeft(find.text('Cat needs help'));
    final third = tester.getTopLeft(find.text('Lost pet'));
    expect((first.dy - second.dy).abs(), lessThan(2));
    expect(second.dx, greaterThan(first.dx));
    expect(third.dy, greaterThan(first.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: the header stickers sit right after the heading',
      (tester) async {
    _size(tester, 1280);
    await _mount(tester, FakeApiClient());
    final heading = tester.getRect(find.text('What shall we add?'));
    final hint = tester
        .getRect(find.text('Choose a type: it decides who sees the post.'));
    final textEnd = heading.right > hint.right ? heading.right : hint.right;
    final stickers = find.byType(Sticker);
    expect(stickers.evaluate().length, inInclusiveRange(1, 3));
    for (final element in stickers.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      expect(rect.left, greaterThanOrEqualTo(textEnd));
      expect(rect.left - textEnd, lessThan(AppSpacing.xxl * 2));
      expect(rect.top, lessThan(hint.bottom + AppSpacing.xxl));
    }
  });

  testWidgets('mobile stacks cards and translated copy stays in bounds',
      (tester) async {
    _size(tester, 360);
    for (final (width, language) in [
      (360.0, AppLanguage.english),
      (800.0, AppLanguage.russian),
      (1280.0, AppLanguage.uzbek),
      (1700.0, AppLanguage.english),
    ]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(ProviderScope(
        key: ValueKey('$width-${language.code}'),
        overrides: [
          appLanguageProvider.overrideWith((ref) => language),
        ],
        child: const MaterialApp(home: AddObservationScreen()),
      ));
      await tester.pumpAndSettle();
      if (width == 360) {
        expect(tester.getTopLeft(find.text('Cat needs help')).dy,
            greaterThan(tester.getTopLeft(find.text('Cat post')).dy));
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('dark compact layout supports larger Russian text',
      (tester) async {
    _size(tester, 360);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith((ref) => AppLanguage.russian),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: const AddObservationScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('design B rows fit 360 dp in every language, theme and at 1.3',
      (tester) async {
    _size(tester, 360);
    for (final language in AppLanguage.values) {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final strings = AppStrings.forLanguage(language);
        await tester.pumpWidget(ProviderScope(
          key: ValueKey('${language.code}-${theme.brightness}'),
          overrides: [
            appLanguageProvider.overrideWith((ref) => language),
          ],
          child: MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const AddObservationScreen(),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The four types, each with its hint, in the fixed order.
        final titles = [
          strings.catObservation,
          strings.needsHelp,
          strings.lostPet,
          strings.findANewHome,
        ];
        for (var i = 1; i < titles.length; i++) {
          await tester.ensureVisible(find.text(titles[i]));
          expect(tester.getTopLeft(find.text(titles[i])).dy,
              greaterThan(tester.getTopLeft(find.text(titles[i - 1])).dy));
        }
        // The status rows are tinted; the plain cat post is the white mat.
        final colors = theme.extension<AppColors>()!;
        Color rowColor(String title) => tester
            .widget<Material>(find
                .ancestor(
                    of: find.text(title), matching: find.byType(Material))
                .first)
            .color!;
        expect(rowColor(strings.catObservation), colors.mat);
        expect(rowColor(strings.needsHelp), colors.help.tint);
        expect(rowColor(strings.lostPet), colors.lost.tint);
        expect(rowColor(strings.findANewHome), colors.home.tint);
      }
    }
  });

  testWidgets('Cat post gallery keeps five-photo limit and kind',
      (tester) async {
    _size(tester, 800);
    final original = ImagePickerPlatform.instance;
    final picker = _EntryPicker();
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = original);
    final (container, _) = await _mount(tester, FakeApiClient());
    await tester.tap(find.text('Cat post'));
    await tester.pumpAndSettle();
    // The add tile of the photo picker offers the two sources.
    await tester.tap(find.byKey(_addPhotoTile));
    await tester.pumpAndSettle();
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    expect(picker.galleryCalls, 1);
    expect(picker.lastLimit, 5);
    expect(find.text('Share a cat post'), findsOneWidget);
    expect(
        container.read(addObservationControllerProvider).photos, hasLength(1));
  });

  testWidgets('Cat needs help camera keeps needs_help kind', (tester) async {
    _size(tester, 800);
    final original = ImagePickerPlatform.instance;
    final picker = _EntryPicker();
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = original);
    final (container, _) = await _mount(tester, FakeApiClient());
    await tester.tap(find.text('Cat needs help'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_addPhotoTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a photo'));
    await tester.pumpAndSettle();
    expect(picker.cameraCalls, 1);
    expect(find.text('Help this cat'), findsOneWidget);
    expect(container.read(addObservationControllerProvider).kind, 'needs_help');
  });

  testWidgets('Lost Pet and Rehoming require valid phone before opening forms',
      (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    client.setHandler('GET', 'users/me', (_) => _profile(phone: '12345'));
    await _mount(tester, client);
    await tester.tap(find.text('Lost pet'));
    await tester.pumpAndSettle();
    expect(
        find.text(AppStrings.forLanguage(AppLanguage.english)
            .phoneNumberRequiredForLostPet),
        findsOneWidget);
    expect(find.text('Lost Pet form'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a new home'));
    await tester.pumpAndSettle();
    expect(
        find.text(AppStrings.forLanguage(AppLanguage.english)
            .phoneNumberRequiredForAdoption),
        findsOneWidget);
    expect(find.text('Rehoming form'), findsNothing);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Profile route'), findsOneWidget);
  });

  testWidgets('valid contact opens each matching create route', (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    client.setHandler(
        'GET', 'users/me', (_) => _profile(phone: '+998 90 123 4567'));
    final (_, router) = await _mount(tester, client);
    await tester.tap(find.text('Lost pet'));
    await tester.pumpAndSettle();
    expect(find.text('Lost Pet form'), findsOneWidget);
    router.go('/add');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a new home'));
    await tester.pumpAndSettle();
    expect(find.text('Rehoming form'), findsOneWidget);
  });

  testWidgets('draft is separate, continues with photo, and deletes on confirm',
      (tester) async {
    _size(tester, 800);
    final (container, router) = await _mount(tester, FakeApiClient());
    final controller =
        container.read(addObservationControllerProvider.notifier);
    controller.setPhoto(
        bytes: _EntryPicker()._png(),
        filename: 'draft.jpg',
        contentType: 'image/jpeg');
    await tester.pumpAndSettle();
    expect(find.text('Continue draft'), findsOneWidget);
    expect(find.text('Delete draft'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Share a cat post'), findsOneWidget);
    router.go('/add');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete draft'));
    await tester.pumpAndSettle();
    expect(find.text('Delete draft?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(addObservationControllerProvider).hasDraft, isTrue);
    await tester.tap(find.text('Delete draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(container.read(addObservationControllerProvider).hasDraft, isFalse);
    expect(find.text('Draft deleted.'), findsOneWidget);
    expect(find.text('Continue draft'), findsNothing);
  });

  for (final (card, kind) in [
    ('Cat post', 'observation'),
    ('Cat needs help', 'needs_help'),
  ]) {
    testWidgets('$card: opening and leaving without input leaves no draft',
        (tester) async {
      _size(tester, 800);
      final (container, router) = await _mount(tester, FakeApiClient());
      await tester.tap(find.text(card));
      await tester.pumpAndSettle();
      expect(container.read(addObservationControllerProvider).kind, kind);
      router.go('/add');
      await tester.pumpAndSettle();
      expect(
          container.read(addObservationControllerProvider).hasDraft, isFalse);
      expect(find.text('Continue draft'), findsNothing);
    });

    testWidgets('$card: a description entered before leaving is a draft',
        (tester) async {
      _size(tester, 800);
      final (container, router) = await _mount(tester, FakeApiClient());
      await tester.tap(find.text(card));
      await tester.pumpAndSettle();
      final id = container.read(addObservationControllerProvider).publicationId;
      await tester.enterText(
          find.byKey(ValueKey('$id:description')), 'Sleeps by the door');
      router.go('/add');
      await tester.pumpAndSettle();
      final state = container.read(addObservationControllerProvider);
      expect(state.hasDraft, isTrue);
      expect(state.kind, kind);
      expect(state.description, 'Sleeps by the door');
      expect(find.text('Continue draft'), findsOneWidget);
    });
  }

  test('post kind and visibility alone are not a draft', () {
    expect(AddObservationState(kind: 'needs_help').hasDraft, isFalse);
    expect(AddObservationState(isPublic: false).hasDraft, isFalse);
    expect(AddObservationState(description: '   ').hasDraft, isFalse);
    expect(AddObservationState(catName: 'Mimi').hasDraft, isTrue);
    expect(
        AddObservationState(
                location: const GeoPoint(latitude: 41.3, longitude: 69.2))
            .hasDraft,
        isTrue);
  });

  testWidgets('draft without a photo opens the form for completion',
      (tester) async {
    _size(tester, 800);
    final (container, _) = await _mount(tester, FakeApiClient());
    container
        .read(addObservationControllerProvider.notifier)
        .setDescription('Unfinished description');
    await tester.pumpAndSettle();
    expect(find.text('Continue draft'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Share a cat post'), findsOneWidget);
  });

  testWidgets('pending photo preparation prevents another picker action',
      (tester) async {
    _size(tester, 800);
    final original = ImagePickerPlatform.instance;
    final picker = _EntryPicker(delayed: true);
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = original);
    await _mount(tester, FakeApiClient());
    await tester.tap(find.text('Cat post'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_addPhotoTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Preparing photo for upload...'), findsOneWidget);
    expect(find.text('Share a cat post'), findsOneWidget);
    // The busy tile does not open the sources again.
    await tester.tap(find.byKey(_addPhotoTile));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Choose from gallery'), findsNothing);
    expect(picker.galleryCalls, 1);
    expect(find.text('Preparing photo for upload...'), findsOneWidget);
    picker.completeDelayed();
    await tester.pumpAndSettle();
    expect(find.text('Share a cat post'), findsOneWidget);
  });

  // E2E-07: publishing opens the new post over the Feed; Back returns to the Feed.
  testWidgets('normal post publishes and opens the new post', (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    client.setHandler(
        'POST',
        'posts',
        (_) => {
              'id': 'secret-post-id',
              'cat': {'id': 'cat-1', 'status': 'unknown', 'name': 'Mimi'},
              'photo_url': 'https://example.com/cat.jpg',
              'photo_urls': ['https://example.com/cat.jpg'],
              'location': null,
              'kind': 'observation',
              'created_at': '2026-10-01T00:00:00Z',
              'like_count': 0,
              'comment_count': 0,
              'is_liked_by_me': false,
            });
    final (container, router) = await _mount(tester, client);
    container.read(addObservationControllerProvider.notifier).setPhoto(
          bytes: _EntryPicker()._png(),
          filename: 'cat.png',
          contentType: 'image/png',
        );
    router.go('/add/details');
    await tester.pumpAndSettle();
    expect(find.text('Add a note (optional)'), findsOneWidget);
    // A Cat post can be published without a location; the card marks it optional.
    expect(find.text('Location (optional)'), findsOneWidget);
    expect(find.text('Add a location to show this post on the Map.'),
        findsOneWidget);
    // The longer optional-location helper pushes the button below the fold.
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrollRequests = container.read(feedScrollToTopRequestsProvider);
    await tester.tap(find.text('Publish post'));
    await tester.pumpAndSettle();
    expect(find.text('Post page secret-post-id'), findsOneWidget);
    expect(find.text('Post published'), findsOneWidget);
    expect(container.read(feedScrollToTopRequestsProvider), scrollRequests + 1);
    expect(container.read(pushPromptRequestProvider), PushPromptContext.post);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Feed destination'), findsOneWidget);
    expect(container.read(addObservationControllerProvider).hasDraft, isFalse);
  });

  testWidgets('help form validates location and text before upload',
      (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    final (container, router) = await _mount(tester, client);
    final controller =
        container.read(addObservationControllerProvider.notifier);
    controller.reset(kind: 'needs_help');
    controller.setPhoto(
      bytes: _EntryPicker()._png(),
      filename: 'cat.png',
      contentType: 'image/png',
    );
    router.go('/add/details');
    await tester.pumpAndSettle();
    // Location is required for a help request, so it is never labelled optional.
    expect(find.text('Location (optional)'), findsNothing);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Confirm the location so people can find the cat.'),
        findsOneWidget);
    await tester.scrollUntilVisible(find.text('Publish help request'), 200,
        scrollable: find.byType(Scrollable).first);
    // Bring the whole button into view, not only its first pixels.
    await tester.ensureVisible(find.text('Publish help request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish help request'));
    await tester.pumpAndSettle();
    expect(find.text('A location is required for a Cat needs help post.'),
        findsOneWidget);
    controller.setLocation(const GeoPoint(latitude: 41.31, longitude: 69.28));
    await tester.pumpAndSettle();
    // UX-15: the message goes once the location is set.
    expect(find.text('A location is required for a Cat needs help post.'),
        findsNothing);
    await tester.drag(find.byType(ListView).last, const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Publish help request'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Publish help request'));
    await tester.pumpAndSettle();
    expect(find.text('Describe what help the cat needs.'), findsOneWidget);
    expect(client.calls.where((call) => call.path == 'posts'), isEmpty);
    controller.setDescription('   ');
    await tester.pumpAndSettle();
    expect(find.text('Describe what help the cat needs.'), findsOneWidget);
    controller.setDescription('Injured paw');
    await tester.pumpAndSettle();
    expect(find.text('Describe what help the cat needs.'), findsNothing);
  });

  testWidgets('help request publishes and opens the new post', (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    client.setHandler(
        'POST',
        'posts',
        (_) => {
              'id': 'secret-help-id',
              'cat': {'id': 'cat-1', 'status': 'unknown', 'name': null},
              'photo_url': 'https://example.com/cat.jpg',
              'photo_urls': ['https://example.com/cat.jpg'],
              'location': {'latitude': 41.31, 'longitude': 69.28},
              'kind': 'needs_help',
              'description': 'Injured paw',
              'created_at': '2026-10-01T00:00:00Z',
              'like_count': 0,
              'comment_count': 0,
              'is_liked_by_me': false,
            });
    final (container, router) = await _mount(tester, client);
    final controller =
        container.read(addObservationControllerProvider.notifier);
    controller.reset(kind: 'needs_help');
    controller.setPhoto(
      bytes: _EntryPicker()._png(),
      filename: 'cat.png',
      contentType: 'image/png',
    );
    controller.setLocation(const GeoPoint(latitude: 41.31, longitude: 69.28));
    controller.setDescription('Injured paw');
    router.go('/add/details');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Publish help request'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Publish help request'));
    await tester.pumpAndSettle();
    expect(find.text('Post page secret-help-id'), findsOneWidget);
    expect(find.text('Help request published'), findsOneWidget);
  });

  for (final (failure, settings) in [
    (LocateFailure.denied, false),
    (LocateFailure.deniedForever, true),
  ]) {
    testWidgets('a refused location says why and offers the way on ($failure)',
        (tester) async {
      // QA P5: a refused permission used to leave the form silent.
      _size(tester, 800);
      final location = _TestLocationService(failure: failure);
      final container = ProviderContainer(overrides: [
        mushukistanApiProvider
            .overrideWithValue(MushukistanApi(client: FakeApiClient())),
        locationServiceProvider.overrideWithValue(location),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AddObservationDetailsScreen()),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Use current location'));
      await tester.tap(find.text('Use current location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('location-failure-dialog')),
          findsOneWidget);
      expect(
          find.text(settings
              ? 'Location access for Mushukistan is turned off in your phone settings. You can turn it on there.'
              : 'Mushukistan was not allowed to use your location. You can allow it on the next try.'),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('location-failure-map')), findsOneWidget);
      expect(find.byKey(const ValueKey('location-failure-settings')),
          settings ? findsOneWidget : findsNothing);
      if (settings) {
        await tester
            .tap(find.byKey(const ValueKey('location-failure-settings')));
        await tester.pumpAndSettle();
        expect(location.settingsOpened, 1);
      }
      expect(container.read(addObservationControllerProvider).hasLocation,
          isFalse);
    });
  }

  testWidgets('current location selection and removal keep form draft',
      (tester) async {
    _size(tester, 800);
    final client = FakeApiClient();
    final container = ProviderContainer(overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      locationServiceProvider.overrideWithValue(_TestLocationService()),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: AddObservationDetailsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Use current location'));
    await tester.tap(find.text('Use current location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
        container.read(addObservationControllerProvider).hasLocation, isTrue);
    await tester.ensureVisible(find.byTooltip('Remove location'));
    await tester.tap(find.byTooltip('Remove location'));
    await tester.pumpAndSettle();
    expect(
        container.read(addObservationControllerProvider).hasLocation, isFalse);
  });

  testWidgets('back from map picker returns to the draft form', (tester) async {
    _size(tester, 800);
    final (container, router) = await _mount(tester, FakeApiClient());
    final controller =
        container.read(addObservationControllerProvider.notifier);
    controller.setCatName('Mimi');
    controller.setDescription('Sunny afternoon');
    router.go('/add/details');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Choose on map'));
    await tester.tap(find.text('Choose on map'));
    await tester.pumpAndSettle();
    expect(find.text('Location kind: observation'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Share a cat post'), findsOneWidget);
    expect(container.read(addObservationControllerProvider).catName, 'Mimi');
    expect(container.read(addObservationControllerProvider).description,
        'Sunny afternoon');
  });

  testWidgets('shared form fits compact and wide EN/RU/UZ layouts',
      (tester) async {
    for (final (width, language, kind, dark) in [
      (320.0, AppLanguage.english, 'observation', false),
      (360.0, AppLanguage.russian, 'needs_help', true),
      (800.0, AppLanguage.uzbek, 'observation', false),
      (1280.0, AppLanguage.russian, 'needs_help', true),
    ]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      final container = ProviderContainer(overrides: [
        appLanguageProvider.overrideWith((ref) => language),
      ]);
      addTearDown(container.dispose);
      container.read(addObservationControllerProvider.notifier).setKind(kind);
      await tester.pumpWidget(UncontrolledProviderScope(
        key: ValueKey('$width-${language.code}-$kind'),
        container: container,
        child: MaterialApp(
          theme: ThemeData(
              useMaterial3: true,
              brightness: dark ? Brightness.dark : Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const AddObservationDetailsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}

class _TestLocationService extends LocationService {
  _TestLocationService({this.failure});

  final LocateFailure? failure;
  var settingsOpened = 0;

  @override
  Future<GeoPoint?> resolveCurrentLocation() async =>
      const GeoPoint(latitude: 41.31, longitude: 69.28);

  @override
  Future<LocateResult> locate() async => failure == null
      ? const LocateResult.found(GeoPoint(latitude: 41.31, longitude: 69.28))
      : LocateResult.failed(failure!);

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

class _EntryPicker extends ImagePickerPlatform {
  _EntryPicker({this.delayed = false});

  final bool delayed;
  int galleryCalls = 0;
  int cameraCalls = 0;
  int? lastLimit;
  final Completer<Uint8List> _pendingBytes = Completer<Uint8List>();

  Uint8List _png() {
    final photo = image.Image(width: 32, height: 32)
      ..setPixelRgb(0, 0, 200, 100, 50);
    return Uint8List.fromList(image.encodePng(photo));
  }

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    galleryCalls++;
    lastLimit = options.limit;
    if (delayed) {
      return [_DelayedXFile(_pendingBytes)];
    }
    return [XFile.fromData(_png(), name: 'cat.png', mimeType: 'image/png')];
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    cameraCalls++;
    return XFile.fromData(_png(), name: 'cat.png', mimeType: 'image/png');
  }

  void completeDelayed() => _pendingBytes.complete(_png());
}

class _DelayedXFile extends XFile {
  _DelayedXFile(this.pending) : super('delayed.png');

  final Completer<Uint8List> pending;

  @override
  Future<int> length() async => 1024;

  @override
  Future<Uint8List> readAsBytes() => pending.future;
}
