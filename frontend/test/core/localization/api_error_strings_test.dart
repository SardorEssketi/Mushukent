import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';

/// QA P2 / APP-02: a failed request showed the server's English message in the Russian and Uzbek
/// app. [AppStrings.apiError] picks the text by error code instead.
void main() {
  MushukistanApiException error(String code,
          {ApiFailureKind kind = ApiFailureKind.validation, int? status}) =>
      MushukistanApiException(
        kind: kind,
        statusCode: status,
        code: code,
        message: 'English text from the server.',
      );

  final ru = AppStrings.forLanguage(AppLanguage.russian);
  final uz = AppStrings.forLanguage(AppLanguage.uzbek);
  final en = AppStrings.forLanguage(AppLanguage.english);

  test('content codes are localized', () {
    expect(ru.apiError(error('POST_NOT_FOUND', status: 404)),
        'Это удалено или больше недоступно.');
    expect(uz.apiError(error('COMMENT_EDIT_WINDOW_EXPIRED')),
        'Bu izohni tahrirlash vaqti tugagan.');
    expect(en.apiError(error('LOST_PET_NOT_ACTIVE')),
        'This listing is already closed.');
  });

  test('sign-in codes use the sign-in texts', () {
    for (final code in ['INVALID_CREDENTIALS', 'EMAIL_NOT_VERIFIED']) {
      final text = ru.apiError(error(code, status: 401));
      expect(text, isNot(contains('English text')));
      expect(RegExp('[а-яА-Я]').hasMatch(text), isTrue, reason: code);
    }
  });

  test('a network failure says there is no connection', () {
    expect(ru.apiError(error('NETWORK_ERROR', kind: ApiFailureKind.network)),
        ru.noConnection);
  });

  test('an unknown code never shows the server text', () {
    for (final strings in [ru, uz, en]) {
      expect(strings.apiError(error('SOMETHING_NEW', status: 400)),
          isNot(contains('English text')));
    }
  });

  test('new Uzbek texts use the modifier letter turned comma', () {
    final text = uz.apiError(error('POST_NOT_FOUND', status: 404));
    expect(text, contains('\u02BB'));
    expect(text.contains("'"), isFalse);
  });
}
