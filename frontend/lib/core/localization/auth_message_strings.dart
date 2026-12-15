import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/auth_notice.dart';
import '../network/api_error.dart';
import 'app_strings.dart';
import 'language_controller.dart';

final authMessageStringsProvider = Provider<AuthMessageStrings>((ref) {
  return AuthMessageStrings.forLanguage(
    ref.watch(appLanguageProvider),
    ref.watch(appStringsProvider),
    // A reset link opens in the browser; on an Android phone the user then signs in to the app.
    androidBrowser: kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  );
});

/// Auth messages (E2E-01) and the password reset screens (RET-03) in ru/uz/en. Every server error
/// is turned into text by its code: the server's English `message` is never shown. English keeps
/// the wording the app showed before; Uzbek uses ʻ (U+02BB) and ʼ (U+02BC).
class AuthMessageStrings {
  const AuthMessageStrings._(this._language, this._app, this._androidBrowser);

  factory AuthMessageStrings.forLanguage(AppLanguage language, AppStrings app,
          {bool androidBrowser = false}) =>
      AuthMessageStrings._(language, app, androidBrowser);

  final AppLanguage _language;
  final AppStrings _app;
  final bool _androidBrowser;

  String _pick({required String en, required String ru, required String uz}) =>
      switch (_language) {
        AppLanguage.russian => ru,
        AppLanguage.uzbek => uz,
        AppLanguage.english => en,
      };

  // --- Notices --------------------------------------------------------------------------------

  String get registered => _pick(
        en: 'If an account can be registered with this email, check your inbox '
            'for next steps. If you already have an account, sign in.',
        ru: 'Мы отправили письмо со ссылкой для подтверждения, если этот адрес можно '
            'зарегистрировать. Уже есть аккаунт? Войдите или восстановите пароль.',
        uz: 'Agar bu manzil bilan roʻyxatdan oʻtish mumkin boʻlsa, tasdiqlash havolasi bilan '
            'xat yubordik. Hisobingiz bormi? Kiring yoki parolni tiklang.',
      );

  String get verificationResent => _pick(
        en: 'If an unverified account uses this address, check your inbox for '
            'a verification link.',
        ru: 'Если для этого адреса нужно подтверждение, мы отправили новое письмо.',
        uz: 'Agar bu manzilni tasdiqlash kerak boʻlsa, yangi xat yubordik.',
      );

  String get emailVerified => _pick(
        en: 'Email verified. You can sign in now.',
        ru: 'Почта подтверждена. Теперь войдите.',
        uz: 'Email tasdiqlandi. Endi kiring.',
      );

  /// After the link and the password verified the address and signed in (RET-08, UX-23).
  String get emailVerifiedSignedIn => _pick(
        en: 'Email confirmed. You are signed in.',
        ru: 'Почта подтверждена. Вы вошли в аккаунт.',
        uz: 'Email tasdiqlandi. Siz hisobingizga kirdingiz.',
      );

  String get emailVerifiedUseGoogle => _pick(
        en: 'Email verified. Sign in with Google.',
        ru: 'Почта подтверждена. Войдите через Google.',
        uz: 'Email tasdiqlandi. Google orqali kiring.',
      );

  String get passwordResetRequested => _pick(
        en: 'If an account uses this address, we sent an email with a link to reset your '
            'password. Check your inbox and spam folder.',
        ru: 'Если аккаунт с таким адресом есть, мы отправили письмо со ссылкой для сброса '
            'пароля. Проверьте почту и папку «Спам».',
        uz: 'Agar bu manzilga bogʻlangan hisob boʻlsa, parolni tiklash havolasi bilan xat '
            'yubordik. Pochtangizni va «Spam» jildini tekshiring.',
      );

  String get passwordResetDone => _pick(
        en: 'Password changed. Sign in with your new password.',
        ru: 'Пароль изменён. Войдите с новым паролем.',
        uz: 'Parol oʻzgartirildi. Yangi parol bilan kiring.',
      );

  String get passwordResetDoneAndroid => _pick(
        en: 'Password changed. Sign in to the app with your new password.',
        ru: 'Пароль изменён. Войдите в приложении с новым паролем.',
        uz: 'Parol oʻzgartirildi. Ilovaga yangi parol bilan kiring.',
      );

  String get signedOutEverywhere => _pick(
        en: 'You have been signed out on all devices.',
        ru: 'Мы вышли из аккаунта на всех устройствах.',
        uz: 'Barcha qurilmalarda hisobdan chiqildi.',
      );

  String get sessionCheckTimedOut => _pick(
        en: 'Session check timed out. Please try again.',
        ru: 'Проверка сессии заняла слишком много времени. Попробуйте ещё раз.',
        uz: 'Sessiyani tekshirish juda uzoq davom etdi. Qayta urinib koʻring.',
      );

  String get sessionExpired => _pick(
        en: 'Your session expired. Please sign in again.',
        ru: 'Сессия истекла. Войдите снова.',
        uz: 'Sessiya muddati tugadi. Qaytadan kiring.',
      );

  /// QA P9: a suspended user learns why and where to appeal (the contact of the Terms).
  String get accountSuspended => _pick(
        en: 'A moderator suspended this account for breaking the community rules. '
            'If you think this is a mistake, write to sardor.datascience@gmail.com.',
        ru: 'Модератор заблокировал этот аккаунт за нарушение правил сообщества. '
            'Если это ошибка, напишите на sardor.datascience@gmail.com.',
        uz: 'Moderator bu hisobni hamjamiyat qoidalarini buzgani uchun blokladi. '
            'Agar bu xato boʻlsa, sardor.datascience@gmail.com manziliga yozing.',
      );

  String get accountDisabled => _pick(
        en: 'Account is disabled.',
        ru: 'Этот аккаунт недоступен.',
        uz: 'Bu hisobdan foydalanib boʻlmaydi.',
      );

  String tooManyAttempts(Duration? retryAfter) {
    final seconds = retryAfter == null || retryAfter.inSeconds < 1
        ? 60
        : retryAfter.inSeconds;
    return _pick(
      en: 'Too many attempts. Try again in $seconds s.',
      ru: 'Слишком много попыток. Попробуйте через $seconds сек.',
      uz: 'Juda koʻp urinish. $seconds soniyadan keyin qayta urinib koʻring.',
    );
  }

  /// The text of [notice] in the current language; null when there is nothing to show.
  String? notice(AuthNotice? notice) {
    if (notice == null || notice.isEmpty) return null;
    return switch (notice.code) {
      AuthNoticeCode.registered => registered,
      AuthNoticeCode.verificationResent => verificationResent,
      AuthNoticeCode.emailVerified => emailVerified,
      AuthNoticeCode.emailVerifiedUseGoogle => emailVerifiedUseGoogle,
      AuthNoticeCode.passwordResetRequested => passwordResetRequested,
      AuthNoticeCode.passwordResetDone =>
        '${_androidBrowser ? passwordResetDoneAndroid : passwordResetDone}\n'
            '$signedOutEverywhere',
      AuthNoticeCode.emailRequired => _app.emailRequired,
      AuthNoticeCode.sessionCheckFailed => _app.sessionCheckFailed,
      AuthNoticeCode.sessionCheckTimedOut => sessionCheckTimedOut,
      AuthNoticeCode.sessionExpired => sessionExpired,
      AuthNoticeCode.accountDisabled => accountDisabled,
      AuthNoticeCode.accountSuspended => accountSuspended,
      AuthNoticeCode.googleNotConfigured => _app.googleSignInNotConfigured,
      AuthNoticeCode.googleUnavailable => _app.googleSignInUnavailable,
      AuthNoticeCode.googleFailed => _app.googleSignInFailed,
      AuthNoticeCode.apiError => _apiCodeText(
          notice.apiCode ?? '',
          statusCode: notice.statusCode,
          retryAfter: notice.retryAfter,
        ),
      AuthNoticeCode.localizedText => notice.text,
    };
  }

  /// Localized text for a failed API call, chosen by its code and status only.
  String apiError(MushukistanApiException error) => error.isAccountSuspended
      ? accountSuspended
      : _apiCodeText(
          error.code,
          statusCode: error.statusCode,
          retryAfter: error.retryAfter,
        );

  String _apiCodeText(String code, {int? statusCode, Duration? retryAfter}) {
    if (statusCode == 429 || code == 'RATE_LIMITED' || code == 'SERVICE_BUSY') {
      return tooManyAttempts(retryAfter);
    }
    switch (code) {
      case 'INVALID_CREDENTIALS':
        return _pick(
          en: 'Email or password is incorrect.',
          ru: 'Неверная почта или пароль.',
          uz: 'Email yoki parol notoʻgʻri.',
        );
      case 'EMAIL_NOT_VERIFIED':
        return _pick(
          en: 'Please confirm your email before signing in.',
          ru: 'Сначала подтвердите почту: ссылка в письме, которое мы отправили.',
          uz: 'Avval emailingizni tasdiqlang: havola biz yuborgan xatda.',
        );
      case 'ACCOUNT_DISABLED':
        return accountDisabled;
      case 'EMAIL_ALREADY_EXISTS':
        return _pick(
          en: 'If you already have an account, sign in. Otherwise, check your inbox.',
          ru: 'Если у вас уже есть аккаунт, войдите. Если нет, проверьте почту.',
          uz: 'Agar hisobingiz boʻlsa, kiring. Aks holda pochtangizni tekshiring.',
        );
      case 'GOOGLE_IDENTITY_CONFLICT':
        return _pick(
          en: 'That Google account can’t be used here. Try the Google account '
              'previously used for this Mushukistan account or contact support.',
          ru: 'Этот аккаунт Google здесь не подходит. Войдите тем аккаунтом Google, '
              'который уже связан с Mushukistan, или напишите в поддержку.',
          uz: 'Bu Google hisobidan bu yerda foydalanib boʻlmaydi. Mushukistan bilan '
              'bogʻlangan Google hisobi orqali kiring yoki yordamga yozing.',
        );
      case 'GOOGLE_PASSWORD_REQUIRED':
        return _pick(
          en: 'Confirm your Mushukistan password to continue.',
          ru: 'Чтобы продолжить, введите пароль от Mushukistan.',
          uz: 'Davom etish uchun Mushukistan parolingizni kiriting.',
        );
      case 'GOOGLE_ACCOUNT_UNVERIFIED':
        return _pick(
          en: 'Sign in with email and password to finish email verification first. '
              'If you did not create this account, contact support.',
          ru: 'Сначала подтвердите почту, войдя по почте и паролю. Не помните пароль? '
              'Восстановите его.',
          uz: 'Avval email va parol bilan kirib, emailni tasdiqlang. Parolni unutdingizmi? '
              'Uni tiklang.',
        );
      case 'LEGAL_ACCEPTANCE_REQUIRED':
        return _pick(
          en: 'Review the Terms of Service and Privacy Policy to continue.',
          ru: 'Чтобы продолжить, примите Условия использования и Политику '
              'конфиденциальности.',
          uz: 'Davom etish uchun Foydalanish shartlari va Maxfiylik siyosatini qabul qiling.',
        );
      case 'LEGAL_VERSION_MISMATCH':
        return _pick(
          en: 'The documents changed. Review the current versions and accept again.',
          ru: 'Документы обновились. Просмотрите новые версии и примите их снова.',
          uz: 'Hujjatlar yangilandi. Yangi versiyalarni koʻrib chiqing va qayta qabul qiling.',
        );
      case 'INVALID_VERIFICATION_TOKEN':
      case 'USER_NOT_FOUND':
        return _app.couldNotVerifyEmailLink;
      case 'PASSWORD_REQUIRED':
        return verifyPrompt;
      case 'INVALID_RESET_TOKEN':
        return invalidResetLink;
      case 'EMAIL_DELIVERY_FAILED':
      case 'EMAIL_NOT_CONFIGURED':
        return _pick(
          en: 'Email verification could not be sent.',
          ru: 'Не удалось отправить письмо. Попробуйте позже.',
          uz: 'Xatni yuborib boʻlmadi. Keyinroq urinib koʻring.',
        );
      case 'VALIDATION_ERROR':
        return _pick(
          en: 'Validation failed.',
          ru: 'Проверьте введённые данные.',
          uz: 'Kiritilgan maʼlumotlarni tekshiring.',
        );
      case 'NETWORK_ERROR':
        return _app.sessionUnavailableTitle;
    }
    if (code.startsWith('GOOGLE_') || code == 'INVALID_GOOGLE_TOKEN') {
      return _pick(
        en: 'Could not verify this Google account. Try again.',
        ru: 'Не удалось проверить аккаунт Google. Попробуйте ещё раз.',
        uz: 'Google hisobini tekshirib boʻlmadi. Qayta urinib koʻring.',
      );
    }
    if (statusCode != null && statusCode >= 500) {
      return _app.sessionUnavailableTitle;
    }
    return _pick(
      en: 'Request failed.',
      ru: 'Что-то пошло не так. Попробуйте ещё раз.',
      uz: 'Nimadir xato ketdi. Qayta urinib koʻring.',
    );
  }

  // --- Password reset and verification screens (Appendix A) -------------------------------------

  String get forgotPassword => _pick(
        en: 'Forgot password?',
        ru: 'Забыли пароль?',
        uz: 'Parolni unutdingizmi?',
      );

  String get forgotPasswordTitle => _pick(
        en: 'Reset password',
        ru: 'Восстановление пароля',
        uz: 'Parolni tiklash',
      );

  String get sendLink => _pick(
        en: 'Send link',
        ru: 'Отправить ссылку',
        uz: 'Havolani yuborish',
      );

  String sendAgainIn(int seconds) => _pick(
        en: 'Send again in $seconds s',
        ru: 'Отправить ещё раз через $seconds сек.',
        uz: '$seconds soniyadan keyin qayta yuborish',
      );

  String get newPasswordTitle => _pick(
        en: 'New password',
        ru: 'Новый пароль',
        uz: 'Yangi parol',
      );

  String get savePassword => _pick(
        en: 'Save password',
        ru: 'Сохранить пароль',
        uz: 'Parolni saqlash',
      );

  String get invalidResetLink => _pick(
        en: 'This link is invalid or has expired. Request a new one.',
        ru: 'Ссылка недействительна или устарела. Запросите новую.',
        uz: 'Havola yaroqsiz yoki eskirgan. Yangisini soʻrang.',
      );

  String get requestNewLink => _pick(
        en: 'Request a new link',
        ru: 'Запросить новую ссылку',
        uz: 'Yangi havola soʻrash',
      );

  String get verifyPrompt => _pick(
        en: 'Enter your password to finish verification.',
        ru: 'Введите пароль, чтобы завершить подтверждение.',
        uz: 'Tasdiqlashni yakunlash uchun parolingizni kiriting.',
      );

  String get verifyAndSignIn => _pick(
        en: 'Verify and sign in',
        ru: 'Подтвердить и войти',
        uz: 'Tasdiqlash va kirish',
      );
}
