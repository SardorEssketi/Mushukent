import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/auth_message_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_notice.dart';
import 'package:mushukistan_frontend/features/moderation/presentation/widgets/removal_reason.dart';

import '../../support/fakes.dart';

/// QA P9: a moderator says why a publication was removed; a suspended user is told why.
void main() {
  test('a report reason maps to its category in any language', () {
    expect(RemovalReason.fromReportReason('Спам'), RemovalReason.spam);
    expect(RemovalReason.fromReportReason('Spam'), RemovalReason.spam);
    expect(RemovalReason.fromReportReason('Nomaqbul kontent'),
        RemovalReason.inappropriate);
    expect(RemovalReason.fromReportReason('He keeps posting my address'),
        RemovalReason.other);
    expect(RemovalReason.fromReportReason(null), isNull);
    expect(RemovalReason.fromCode('harassment'), RemovalReason.harassment);
    expect(RemovalReason.fromCode('nonsense'), isNull);
  });

  Future<RemovalChoice?> Function() mountDialog(
    WidgetTester tester, {
    required bool asModerator,
    RemovalReason? initialReason,
  }) {
    RemovalChoice? result;
    var done = false;
    return () async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmRemoval(
                  context,
                  asModerator: asModerator,
                  title: 'Remove',
                  message: 'Remove this?',
                  cancelLabel: 'Cancel',
                  deleteLabel: 'Delete',
                  initialReason: initialReason,
                );
                done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return done ? result : null;
    };
  }

  testWidgets('a moderator must pick a reason before Delete works',
      (tester) async {
    await mountDialog(tester, asModerator: true)();
    expect(find.text('Reason for removal'), findsOneWidget);
    expect(find.text('The author will see this reason.'), findsOneWidget);
    final delete = find.widgetWithText(FilledButton, 'Delete');
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('removal-reason-harassment')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(delete).onPressed, isNotNull);
  });

  testWidgets('the report category is preselected and returned',
      (tester) async {
    RemovalChoice? choice;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await confirmRemoval(
              context,
              asModerator: true,
              title: 'Remove',
              message: 'Remove this?',
              cancelLabel: 'Cancel',
              deleteLabel: 'Delete',
              initialReason: RemovalReason.spam,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(choice?.reason, RemovalReason.spam);
  });

  testWidgets('the owner deleting their own post is not asked for a reason',
      (tester) async {
    await mountDialog(tester, asModerator: false)();
    expect(find.text('Reason for removal'), findsNothing);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete'))
            .onPressed,
        isNotNull);
  });

  test('a suspended account is told why, a deleted one is not', () {
    const suspended = MushukistanApiException(
      kind: ApiFailureKind.forbidden,
      statusCode: 403,
      code: 'ACCOUNT_DISABLED',
      message: 'Account is disabled.',
      details: {'reason': 'suspended'},
    );
    const disabled = MushukistanApiException(
      kind: ApiFailureKind.forbidden,
      statusCode: 403,
      code: 'ACCOUNT_DISABLED',
      message: 'Account is disabled.',
    );
    expect(suspended.isAccountSuspended, isTrue);
    expect(disabled.isAccountSuspended, isFalse);
    final ru = AuthMessageStrings.forLanguage(
        AppLanguage.russian, AppStrings.forLanguage(AppLanguage.russian));
    expect(ru.apiError(suspended), startsWith('Модератор заблокировал'));
    expect(ru.apiError(suspended), contains('напишите на'));
    expect(ru.apiError(disabled), 'Этот аккаунт недоступен.');
    expect(AuthNotice.fromApi(suspended).code, AuthNoticeCode.accountSuspended);
    expect(ru.notice(AuthNotice.fromApi(suspended)), ru.accountSuspended);
    final uz = AuthMessageStrings.forLanguage(
        AppLanguage.uzbek, AppStrings.forLanguage(AppLanguage.uzbek));
    expect(uz.accountSuspended, contains('ʻ'));
  });

  test('deletions send the reason only when there is one', () async {
    final client = FakeApiClient();
    for (final path in [
      'lost-pets/l1',
      'adoption-posts/a1',
      'forum/topics/t1',
      'moderation/posts/p1',
    ]) {
      client.setHandler('DELETE', path, (_) => null);
    }
    final api = MushukistanApi(client: client);
    await api.deleteLostPet('l1', removalReason: 'spam');
    await api.deleteAdoptionPost('a1');
    await api.deleteForumTopic('t1', removalReason: 'harassment');
    await api.deleteModerationPost('p1', removalReason: 'other');
    expect(client.calls.map((call) => call.queryParameters).toList(), [
      {'removal_reason': 'spam'},
      null,
      {'removal_reason': 'harassment'},
      {'removal_reason': 'other'},
    ]);
  });
}
