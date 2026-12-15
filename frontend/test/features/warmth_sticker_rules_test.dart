// «Соседи» sticker rules on the create, profile and empty screens: chrome only,
// at most three per screen, never on or next to lost or help content.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_empty_state.dart';
import 'package:mushukistan_frontend/core/widgets/app_mascot.dart';
import 'package:mushukistan_frontend/core/widgets/sticker.dart';
import 'package:mushukistan_frontend/features/add_observation/presentation/screens/add_observation_screen.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/profile/presentation/screens/profile_screen.dart';

import '../support/fakes.dart';

/// "Next to": a sticker closer than this to a tile counts as touching it.
const _nearby = 12.0;

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(Widget home,
        {ThemeData? theme,
        double scale = 1,
        List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );

List<Rect> _stickers(WidgetTester tester) => [
      for (final element in find.byType(Sticker).evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ];

void main() {
  setUpAll(() async {
    await (FontLoader('Onest')
          ..addFont(rootBundle.load('assets/fonts/Onest.ttf')))
        .load();
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
  });

  group('create', () {
    for (final language in AppLanguage.values) {
      for (final (width, scale) in [
        (360.0, 1.0),
        (360.0, 1.3),
        (1280.0, 1.0)
      ]) {
        testWidgets(
            '${language.code} ${width.toInt()} dp x$scale: at most three '
            'stickers, none on or next to the lost and help tiles',
            (tester) async {
          _size(tester, Size(width, 900));
          await tester.pumpWidget(_app(
            const AddObservationScreen(),
            scale: scale,
            overrides: [appLanguageProvider.overrideWith((ref) => language)],
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final stickers = _stickers(tester);
          expect(stickers.length, inInclusiveRange(1, 3));
          for (final key in ['create-type-lost', 'create-type-needs_help']) {
            final tile =
                tester.getRect(find.byKey(ValueKey(key))).inflate(_nearby);
            for (final sticker in stickers) {
              expect(tile.overlaps(sticker), isFalse,
                  reason: 'a sticker at $sticker touches $key');
            }
          }
          // The stickers never cover the heading or its hint.
          final strings = AppStrings.forLanguage(language);
          for (final text in [
            strings.createInMushukistan,
            strings.chooseShareType,
          ]) {
            final rect = tester.getRect(find.text(text));
            for (final sticker in stickers) {
              expect(rect.overlaps(sticker), isFalse, reason: text);
            }
          }
        });
      }
    }
  });

  group('profile', () {
    Future<void> mount(WidgetTester tester, ThemeData theme) async {
      _size(tester, const Size(360, 800));
      final client = FakeApiClient()
        ..setHandler('GET', 'users/${testUser().id}/posts',
            (_) => {'items': <Object>[], 'next_cursor': null, 'limit': 50});
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository(
          restoreResult: SessionRestoreSuccess(
            AuthSession.restored(accessToken: 'token', user: testUser()),
          ),
        )),
        googleIdentityTokenProvider
            .overrideWithValue(FakeGoogleIdentityTokenProvider()),
        profileMeProvider.overrideWith((ref) async => UserProfileData(
              id: testUser().id,
              email: 'owner@example.com',
              registeredAt: DateTime.utc(2026, 7, 1),
              observationCount: 0,
              totalLikesReceived: 0,
              commentCount: 0,
              name: 'A very long contributor name for compact screens',
            )),
      ]);
      addTearDown(container.dispose);
      await container.read(authControllerProvider.notifier).restoreSession();
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: theme, home: const ProfileScreen()),
      ));
      await tester.pumpAndSettle();
    }

    for (final dark in [false, true]) {
      testWidgets(
          'header stickers stay in the chrome; the empty tab adds none'
          '${dark ? ' (dark)' : ''}', (tester) async {
        await mount(tester, dark ? AppTheme.dark : AppTheme.light);
        expect(tester.takeException(), isNull);
        // The empty first tab shows the mascot without stickers of its own.
        expect(find.byType(AppEmptyState), findsOneWidget);
        expect(find.byType(AppMascot), findsOneWidget);
        final stickers = _stickers(tester);
        expect(stickers.length, inInclusiveRange(1, 3));
        // They sit on the header board's top edge, above the name and counts.
        final name = tester.getRect(
            find.text('A very long contributor name for compact screens'));
        for (final sticker in stickers) {
          expect(sticker.overlaps(name), isFalse);
          expect(sticker.bottom, lessThan(name.top + 4));
        }
      });
    }

    testWidgets('the needs-help tab is empty without the mascot',
        (tester) async {
      await mount(tester, AppTheme.light);
      await tester.tap(
          find.byKey(const ValueKey('profile-publications-tab-needs-help')));
      await tester.pumpAndSettle();
      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.byType(AppMascot), findsNothing);
      // Only the header's stickers remain.
      expect(_stickers(tester).length, lessThanOrEqualTo(3));
    });
  });

  testWidgets('an empty screen has at most three stickers', (tester) async {
    _size(tester, const Size(360, 800));
    await tester.pumpWidget(_app(const Scaffold(
      body: AppEmptyState(title: 'Пока нет уведомлений'),
    )));
    await tester.pump();
    expect(find.byType(Sticker).evaluate().length, inInclusiveRange(1, 3));
  });
}
