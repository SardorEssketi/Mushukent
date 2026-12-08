import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/auth_message_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_notice.dart';

AuthMessageStrings _strings(AppLanguage language, {bool androidBrowser = false}) =>
    AuthMessageStrings.forLanguage(
      language,
      AppStrings.forLanguage(language),
      androidBrowser: androidBrowser,
    );

MushukistanApiException _error(String code, {int? status, Duration? retryAfter}) =>
    MushukistanApiException(
      kind: ApiFailureKind.unknown,
      statusCode: status,
      code: code,
      message: 'English server text that must not be shown',
      retryAfter: retryAfter,
    );

void main() {
  test('server error codes are shown in the app language, not the server text', () {
    final ru = _strings(AppLanguage.russian);
    expect(ru.apiError(_error('INVALID_CREDENTIALS')), 'Неверная почта или пароль.');
    expect(ru.apiError(_error('INVALID_GOOGLE_TOKEN')),
        'Не удалось проверить аккаунт Google. Попробуйте ещё раз.');
    expect(ru.apiError(_error('SOMETHING_NEW')), isNot(contains('English')));
    expect(_strings(AppLanguage.english).apiError(_error('SOMETHING_NEW')),
        isNot(contains('English')));
  });

  test('a rate limit names the wait time', () {
    final error = _error('RATE_LIMITED', status: 429, retryAfter: const Duration(seconds: 30));
    expect(_strings(AppLanguage.english).apiError(error),
        'Too many attempts. Try again in 30 s.');
    expect(_strings(AppLanguage.russian).apiError(error),
        'Слишком много попыток. Попробуйте через 30 сек.');
    expect(_strings(AppLanguage.english).apiError(_error('RATE_LIMITED', status: 429)),
        'Too many attempts. Try again in 60 s.');
  });

  test('the reset-done notice adds the sign-out line, with the app variant on Android web', () {
    const notice = AuthNotice(AuthNoticeCode.passwordResetDone);
    expect(_strings(AppLanguage.russian).notice(notice),
        'Пароль изменён. Войдите с новым паролем.\nМы вышли из аккаунта на всех устройствах.');
    expect(_strings(AppLanguage.russian, androidBrowser: true).notice(notice),
        startsWith('Пароль изменён. Войдите в приложении с новым паролем.'));
  });

  test('an empty notice has no text', () {
    expect(_strings(AppLanguage.english).notice(null), isNull);
  });

  test('new Uzbek texts use the modifier letters for oʻ, gʻ and the tutuq', () {
    final uz = _strings(AppLanguage.uzbek);
    final texts = [
      uz.forgotPassword,
      uz.forgotPasswordTitle,
      uz.sendLink,
      uz.sendAgainIn(5),
      uz.newPasswordTitle,
      uz.savePassword,
      uz.invalidResetLink,
      uz.requestNewLink,
      uz.verifyPrompt,
      uz.verifyAndSignIn,
      uz.passwordResetRequested,
      uz.passwordResetDone,
      uz.signedOutEverywhere,
      uz.apiError(_error('INVALID_CREDENTIALS')),
    ];
    for (final text in texts) {
      expect(text, isNot(matches(RegExp("[oOgG]['‘’`]"))), reason: text);
      expect(text, isNot(contains("'")), reason: text);
    }
  });
}
