import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';

/// QA P16: the consent sentences read as Russian and Uzbek sentences, and the sign-in title does
/// not greet people who have no account yet.
void main() {
  String sentence(String lead, String a, String and, String b, String tail) =>
      '$lead$a$and$b$tail';

  test('Russian consent links agree with the verb', () {
    final ru = AppStrings.forLanguage(AppLanguage.russian);
    expect(
      sentence(ru.googleLegalLeading, ru.googleConsentTermsLink, ru.agreementBetween,
          ru.googleConsentPrivacyLink, ru.googleLegalTrailing),
      'Продолжая с Google, вы соглашаетесь с Условиями использования и '
      'Политикой конфиденциальности.',
    );
    expect(
      sentence(ru.registrationLegalLeading, ru.termsOfService, ru.agreementBetween,
          ru.registrationConsentPrivacyLink, ru.registrationLegalTrailing),
      'Я принимаю Условия использования и Политику конфиденциальности.',
    );
    expect(ru.orRegisterWithEmail, 'или зарегистрируйтесь по почте');
    expect(ru.signInTitle, 'Вход');
  });

  test('the Uzbek Google consent is one sentence without glued words', () {
    final uz = AppStrings.forLanguage(AppLanguage.uzbek);
    expect(
      sentence(uz.googleLegalLeading, uz.googleConsentTermsLink, uz.agreementBetween,
          uz.googleConsentPrivacyLink, uz.googleLegalTrailing),
      'Google bilan davom etish orqali Foydalanish shartlari va Maxfiylik '
      'siyosatiga rozilik bildirasiz.',
    );
  });

  test('English keeps the titles', () {
    final en = AppStrings.forLanguage(AppLanguage.english);
    expect(en.googleConsentTermsLink, 'Terms of Service');
    expect(en.googleConsentPrivacyLink, 'Privacy Policy');
    expect(en.signInTitle, 'Sign in');
  });
}
