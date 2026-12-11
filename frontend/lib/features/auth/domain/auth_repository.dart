import 'auth_models.dart';

sealed class SessionRestoreResult {
  const SessionRestoreResult();
}

final class SessionRestoreMissing extends SessionRestoreResult {
  const SessionRestoreMissing();
}

final class SessionRestoreInvalid extends SessionRestoreResult {
  const SessionRestoreInvalid({
    required this.message,
    this.accountDisabled = false,
    this.accountSuspended = false,
  });

  /// For logs only; the user sees a localized notice.
  final String message;

  /// The server refused the session because the account is disabled.
  final bool accountDisabled;

  /// The account is disabled because a moderator suspended it (QA P9).
  final bool accountSuspended;
}

/// The answer to a verification link: a session when the password finished it (AZ-04).
class EmailVerificationResult {
  const EmailVerificationResult({required this.email, this.session});

  final String email;
  final AuthSession? session;
}

final class SessionRestoreFailure extends SessionRestoreResult {
  const SessionRestoreFailure({
    required this.message,
    this.retryable = true,
    this.busy = false,
    this.retryAfter,
  });

  final String message;
  final bool retryable;

  /// The server answered 429 or 503 SERVICE_BUSY: it is up but asked the client to wait.
  final bool busy;

  /// The server's `Retry-After`, when it sent one.
  final Duration? retryAfter;
}

final class SessionRestoreSuccess extends SessionRestoreResult {
  const SessionRestoreSuccess(this.session);

  final AuthSession session;
}

abstract interface class AuthRepository {
  Future<VerificationRequirement> register(RegisterCredentials credentials);
  Future<AuthSession> login(AuthCredentials credentials);

  /// [preferredLanguage] is the language shown at sign-in; the server applies
  /// it only when this sign-in creates a new account.
  Future<AuthSession> loginWithGoogleIdToken(String idToken,
      {String? password, String? preferredLanguage});
  Future<VerificationRequirement> resendVerification(String email);

  /// Accounts with a password must send it; the answer then carries a session (stored here).
  Future<EmailVerificationResult> verifyEmail(String token, {String? password});

  /// Asks for a reset link; returns the development token, if the server sent one.
  Future<String?> requestPasswordReset(String email);

  /// Sets a new password with a reset link; returns the account's email for Login.
  Future<String> confirmPasswordReset(
    String token, {
    required String newPassword,
    required String confirmPassword,
  });

  /// Deletes stored credentials without calling the server (they were revoked there already).
  Future<void> clearLocalSession();
  Future<MushukistanUser> fetchCurrentUser();

  /// Records the user's explicit acceptance of the named (current) document versions.
  Future<MushukistanUser> acceptLegal({
    required String termsVersion,
    required String privacyVersion,
  });
  Future<AuthSession> refreshSession();
  Future<SessionRestoreResult> restoreSession();
  Future<void> logout();
}
