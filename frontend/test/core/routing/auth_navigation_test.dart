import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/routing/auth_navigation.dart';

void main() {
  test('post-auth redirects accept only safe internal product routes', () {
    expect(validatedPostAuthRedirect('/posts/post-1?reply=comment-1'),
        '/posts/post-1?reply=comment-1');
    expect(validatedPostAuthRedirect('https://evil.example/'), isNull);
    expect(validatedPostAuthRedirect('//evil.example/'), isNull);
    expect(validatedPostAuthRedirect('/login'), isNull);
    expect(validatedPostAuthRedirect('/moderation/reports'),
        '/moderation/reports');
  });

  test('authentication requirement preserves path and query', () {
    final location = authenticationRequiredLocation(
      Uri.parse('/report?type=post&id=post-1'),
    );
    final uri = Uri.parse(location);

    expect(uri.path, '/auth-required');
    expect(uri.queryParameters['redirect'], '/report?type=post&id=post-1');
  });

  // PLAN_BATCH3B 0.4: the gate says what the guest was about to do.
  test('the gate URL carries the reason, and each reason has its text', () {
    final uri = Uri.parse(authenticationRequiredLocation(Uri.parse('/feed'),
        reason: AuthGateReason.like));
    expect(uri.queryParameters['reason'], 'like');
    expect(parseAuthGateReason(uri.queryParameters['reason']),
        AuthGateReason.like);
    expect(parseAuthGateReason('steal'), isNull);
    expect(
        Uri.parse(authenticationRequiredLocation(Uri.parse('/feed')))
            .queryParameters
            .containsKey('reason'),
        isFalse);

    final ru = AppStrings.forLanguage(AppLanguage.russian);
    expect(
      {
        for (final reason in AuthGateReason.values)
          reason: ru.signInRequiredFor(reason)
      },
      {
        AuthGateReason.like: 'Войдите, чтобы поставить лайк',
        AuthGateReason.reply: 'Войдите, чтобы ответить',
        AuthGateReason.comment: 'Войдите, чтобы написать комментарий',
        AuthGateReason.newTopic: 'Войдите, чтобы создать тему',
        AuthGateReason.contact: 'Войдите, чтобы увидеть контакт',
        AuthGateReason.block: 'Войдите, чтобы заблокировать пользователя',
        AuthGateReason.friend: 'Войдите, чтобы добавить в друзья',
      },
    );
    expect(ru.signInRequiredFor(null), ru.signInRequiredMessage);
    for (final language in AppLanguage.values) {
      final strings = AppStrings.forLanguage(language);
      for (final reason in AuthGateReason.values) {
        expect(strings.signInRequiredFor(reason), isNot(contains("'")));
      }
    }
  });
}
