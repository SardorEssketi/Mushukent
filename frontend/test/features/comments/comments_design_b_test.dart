import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/comments/presentation/screens/comments_screen.dart';

import '../../support/fakes.dart';

/// Design B comment list: 32px avatar, bold name with a muted time, hairlines
/// between discussions, and a pill field with a round ink send button.

Map<String, Object?> _comment(
  String id, {
  String? parent,
  String name = 'Author',
  String? editedAt,
  String? content,
}) =>
    {
      'id': id,
      'post_id': 'post-1',
      'lost_pet_id': null,
      'adoption_post_id': null,
      'parent_comment_id': parent,
      'user': {'id': 'user-$id', 'name': name},
      'content': content ?? 'Comment $id',
      'created_at': '2026-09-20T10:00:00Z',
      'edited_at': editedAt,
      'edit_until': '2026-09-20T10:30:00Z',
    };

Future<void> _pump(
  WidgetTester tester,
  List<Object?> comments, {
  double width = 360,
  AppLanguage language = AppLanguage.english,
  ThemeData? theme,
  double textScale = 1,
  Key? key,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = FakeApiClient()
    ..setHandler('GET', 'posts/post-1/comments',
        (_) => {'items': comments, 'limit': 20});
  await tester.pumpWidget(ProviderScope(
    key: key,
    overrides: [
      mushukistanApiProvider.overrideWithValue(MushukistanApi(client: client)),
      appLanguageProvider.overrideWith((ref) => language),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository(
        restoreResult: SessionRestoreSuccess(AuthSession.restored(
          accessToken: 'test-token',
          user: testUser(),
        )),
      )),
      googleIdentityTokenProvider.overrideWithValue(
        FakeGoogleIdentityTokenProvider(),
      ),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: const Scaffold(
          body: SingleChildScrollView(
            child: PostCommentsSection(
              postId: 'post-1',
              padding: EdgeInsets.all(16),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final thread = [
    _comment('1',
        name: 'Abdurakhmonova Gulnorakhon Shavkatovna-Tashkentskaya',
        editedAt: '2026-09-20T10:05:00Z',
        content: 'A long comment about the cat near the bakery. ' * 4),
    _comment('2', parent: '1', name: 'Timur'),
    _comment('3', parent: '2', name: 'Kamila'),
    _comment('4', name: 'Dilnoza'),
  ];

  testWidgets(
      'the thread fits 320 and 360dp in each language and theme, also at large text',
      (tester) async {
    for (final width in [320.0, 360.0]) {
      for (final language in AppLanguage.values) {
        for (final dark in [false, true]) {
          for (final textScale in [1.0, 1.3]) {
            final reason = '$width ${language.code} dark=$dark x$textScale';
            await _pump(
              tester,
              thread,
              width: width,
              language: language,
              theme: dark ? AppTheme.dark : AppTheme.light,
              textScale: textScale,
              key: ValueKey(reason),
            );
            expect(tester.takeException(), isNull, reason: reason);
            expect(find.text('Comment 4'), findsOneWidget, reason: reason);
          }
        }
      }
    }
  });

  testWidgets('comments are rows with 32px avatars and hairlines, not cards',
      (tester) async {
    await _pump(tester, thread);
    expect(find.byType(Card), findsNothing);
    final avatars = find.byType(CircleAvatar);
    expect(avatars, findsNWidgets(4));
    expect(tester.getSize(avatars.first), const Size.square(32));
    // The initial stands in for a missing photo.
    expect(find.descendant(of: avatars.last, matching: find.text('D')),
        findsOneWidget);
    // One hairline between the two discussions; replies are not separated.
    final dividers = tester.widgetList<Divider>(find.byType(Divider)).toList();
    expect(dividers, hasLength(1));
    expect(dividers.single.thickness, 1);
    expect(dividers.single.color, AppTheme.light.colorScheme.outlineVariant);
    // A reply is indented under its parent.
    expect(tester.getTopLeft(find.text('Comment 2')).dx,
        greaterThan(tester.getTopLeft(find.text('Comment 4')).dx));
  });

  testWidgets('the composer is a 44px pill with a round ink send button',
      (tester) async {
    await _pump(tester, const []);
    final scheme = AppTheme.light.colorScheme;
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.fillColor, scheme.surfaceContainer);
    final border = field.decoration?.enabledBorder as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(22));
    expect(border.borderSide, BorderSide.none);
    expect(tester.getSize(find.byType(TextField)).height, 44);

    final send = find.ancestor(
        of: find.byIcon(Icons.send_rounded), matching: find.byType(IconButton));
    expect(tester.getSize(send), const Size.square(44));
    expect(find.byTooltip('Post comment'), findsOneWidget);
    final style = tester.widget<IconButton>(send).style!;
    expect(style.backgroundColor?.resolve({}), scheme.primary);
    expect(style.foregroundColor?.resolve({}), scheme.onPrimary);
    // The button sits beside the field, on its right.
    expect(tester.getTopLeft(send).dx,
        greaterThan(tester.getTopRight(find.byType(TextField)).dx));
  });
}
