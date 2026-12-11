import '../../../core/network/api_error.dart';

/// What the auth flow wants to tell the user. The controller never builds user text: screens
/// turn a notice into words through `AuthMessageStrings` in the current language, so a server's
/// English `message` is never shown (E2E-01).
enum AuthNoticeCode {
  registered,
  verificationResent,
  emailVerified,
  emailVerifiedUseGoogle,
  passwordResetRequested,
  passwordResetDone,
  emailRequired,
  sessionCheckFailed,
  sessionCheckTimedOut,
  sessionExpired,
  accountDisabled,

  /// A moderator suspended the account (QA P9): why, and where to appeal.
  accountSuspended,
  googleNotConfigured,
  googleUnavailable,
  googleFailed,

  /// A failed API call: the text comes from [AuthNotice.apiCode] and the HTTP status.
  apiError,

  /// Text that is already localized by the caller (for example a Google button failure).
  localizedText,
}

class AuthNotice {
  const AuthNotice(
    this.code, {
    this.isError = false,
    this.apiCode,
    this.statusCode,
    this.retryAfter,
    this.text,
  });

  factory AuthNotice.fromApi(MushukistanApiException error) =>
      error.isAccountSuspended
          ? const AuthNotice(AuthNoticeCode.accountSuspended, isError: true)
          : AuthNotice(
              AuthNoticeCode.apiError,
              isError: true,
              apiCode: error.code,
              statusCode: error.statusCode,
              retryAfter: error.retryAfter,
            );

  factory AuthNotice.localized(String text, {bool isError = true}) =>
      AuthNotice(AuthNoticeCode.localizedText, isError: isError, text: text);

  final AuthNoticeCode code;
  final bool isError;
  final String? apiCode;
  final int? statusCode;
  final Duration? retryAfter;
  final String? text;

  /// True when the notice carries nothing to show (an empty localized text).
  bool get isEmpty =>
      code == AuthNoticeCode.localizedText && (text?.trim().isEmpty ?? true);
}
