import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../../core/storage/token_store.dart';
import '../../notifications/application/notification_push.dart';
import '../domain/auth_models.dart';
import '../domain/auth_repository.dart';

class MushukistanAuthRepository implements AuthRepository {
  MushukistanAuthRepository({
    required MushukistanApiClient apiClient,
    required AuthTokenStore tokenStore,
  })  : _apiClient = apiClient,
        _tokenStore = tokenStore;

  final MushukistanApiClient _apiClient;
  final AuthTokenStore _tokenStore;

  @override
  Future<AuthSession> login(AuthCredentials credentials) async {
    final revision = _sessionRevision;
    final session = await _apiClient.postJson<AuthSession>(
      'auth/login',
      authenticated: false,
      body: credentials.toJson(),
      decoder: AuthSession.fromJson,
    );
    await _persistSession(session, revision);
    return session;
  }

  @override
  Future<AuthSession> loginWithGoogleIdToken(String idToken,
      {String? password, String? preferredLanguage}) async {
    final revision = _sessionRevision;
    final session = await _apiClient.postJson<AuthSession>(
      'auth/google',
      authenticated: false,
      body: <String, Object?>{
        'id_token': idToken,
        if (password != null) 'password': password,
        if (preferredLanguage != null) 'preferred_language': preferredLanguage,
        // The linked agreement is shown immediately beside the Google CTA.
        // The server still records only the current legal document versions.
        'accept_terms': true,
        'accept_privacy': true,
      },
      decoder: AuthSession.fromJson,
    );
    await _persistSession(session, revision);
    return session;
  }

  @override
  Future<VerificationRequirement> register(
      RegisterCredentials credentials) async {
    return _apiClient.postJson<VerificationRequirement>(
      'auth/register',
      authenticated: false,
      body: credentials.toJson(),
      decoder: VerificationRequirement.fromJson,
    );
  }

  @override
  Future<VerificationRequirement> resendVerification(String email) {
    return _apiClient.postJson<VerificationRequirement>(
      'auth/resend-verification',
      authenticated: false,
      body: <String, Object?>{'email': email},
      decoder: VerificationRequirement.fromJson,
    );
  }

  @override
  Future<EmailVerificationResult> verifyEmail(String token,
      {String? password}) async {
    final revision = _sessionRevision;
    final result = await _apiClient.postJson<EmailVerificationResult>(
      'auth/verify-email',
      authenticated: false,
      body: <String, Object?>{
        'token': token,
        if (password != null) 'password': password,
      },
      decoder: (json) {
        final map = json is Map ? json : const <String, Object?>{};
        final email = map['email'];
        return EmailVerificationResult(
          email: email is String ? email : '',
          session:
              map['access_token'] is String ? AuthSession.fromJson(json) : null,
        );
      },
    );
    final session = result.session;
    if (session != null) {
      await _persistSession(session, revision);
    }
    return result;
  }

  @override
  Future<String?> requestPasswordReset(String email) async {
    return _apiClient.postJson<String?>(
      'auth/password-reset-requests',
      authenticated: false,
      body: <String, Object?>{'email': email},
      decoder: (json) {
        final token = json is Map ? json['dev_reset_token'] : null;
        return token is String && token.isNotEmpty ? token : null;
      },
    );
  }

  @override
  Future<String> confirmPasswordReset(
    String token, {
    required String newPassword,
    required String confirmPassword,
  }) async {
    return _apiClient.postJson<String>(
      'auth/password-reset-confirmations',
      authenticated: false,
      body: <String, Object?>{
        'token': token,
        'new_password': newPassword,
        'confirm_password': confirmPassword,
      },
      decoder: (json) {
        final email = json is Map ? json['email'] : null;
        return email is String ? email : '';
      },
    );
  }

  @override
  Future<void> clearLocalSession() async {
    final guarded = _tokenStore is GuardedAuthTokenStore ? _tokenStore : null;
    guarded?.invalidatePendingWrites();
    await _tokenStore.delete();
  }

  @override
  Future<MushukistanUser> fetchCurrentUser() async {
    return _apiClient.get<MushukistanUser>(
      'users/me',
      decoder: MushukistanUser.fromJson,
    );
  }

  @override
  Future<MushukistanUser> acceptLegal({
    required String termsVersion,
    required String privacyVersion,
  }) {
    return _apiClient.postJson<MushukistanUser>(
      'auth/legal/accept',
      body: <String, Object?>{
        'accept_terms': true,
        'accept_privacy': true,
        'terms_version': termsVersion,
        'privacy_version': privacyVersion,
      },
      decoder: MushukistanUser.fromJson,
    );
  }

  @override
  Future<AuthSession> refreshSession() async {
    final revision = _sessionRevision;
    final refreshToken = await _tokenStore.readRefreshToken();
    if (refreshToken == null || refreshToken.trim().isEmpty) {
      throw const MushukistanApiException(
        kind: ApiFailureKind.unauthorized,
        code: 'INVALID_REFRESH_TOKEN',
        message: 'Invalid or expired session.',
      );
    }
    final session = await _apiClient.postJson<AuthSession>(
      'auth/refresh',
      authenticated: false,
      body: <String, Object?>{'refresh_token': refreshToken},
      decoder: AuthSession.fromJson,
    );
    await _persistSession(session, revision, newSession: false);
    return session;
  }

  @override
  Future<SessionRestoreResult> restoreSession() async {
    final revision = _sessionRevision;
    final token = await _tokenStore.read();
    final refreshToken = await _tokenStore.readRefreshToken();
    if ((token == null || token.trim().isEmpty) &&
        (refreshToken == null || refreshToken.trim().isEmpty)) {
      return const SessionRestoreMissing();
    }

    try {
      if (token != null && token.trim().isNotEmpty) {
        final user = await fetchCurrentUser();
        final restoredToken = await _tokenStore.read();
        return SessionRestoreSuccess(
          AuthSession.restored(accessToken: restoredToken ?? token, user: user),
        );
      }
      final session = await refreshSession();
      return SessionRestoreSuccess(session);
    } on MushukistanApiException catch (error) {
      if (error.code == 'SESSION_CHANGED') {
        return const SessionRestoreMissing();
      }
      if (error.isSessionInvalid) {
        if (refreshToken != null && refreshToken.trim().isNotEmpty) {
          try {
            final session = await refreshSession();
            return SessionRestoreSuccess(session);
          } on MushukistanApiException catch (refreshError) {
            if (refreshError.code == 'SESSION_CHANGED') {
              return const SessionRestoreMissing();
            }
            if (refreshError.isSessionInvalid) {
              await _deleteIfRevision(revision);
              return SessionRestoreInvalid(
                message: _restoreInvalidMessage(refreshError),
                accountDisabled: refreshError.code == 'ACCOUNT_DISABLED',
                accountSuspended: refreshError.isAccountSuspended,
              );
            }
            return _restoreFailure(refreshError);
          }
        } else {
          await _deleteIfRevision(revision);
          return SessionRestoreInvalid(
            message: _restoreInvalidMessage(error),
            accountDisabled: error.code == 'ACCOUNT_DISABLED',
            accountSuspended: error.isAccountSuspended,
          );
        }
      }
      return _restoreFailure(error);
    }
  }

  /// A busy answer (429, 503 SERVICE_BUSY) is temporary by definition: it stays retryable and
  /// carries the server's `Retry-After`, so the reconnect waits at least that long.
  static SessionRestoreFailure _restoreFailure(MushukistanApiException error) {
    return SessionRestoreFailure(
      message: error.userMessage,
      retryable: error.isRetryable || error.isBusy,
      busy: error.isBusy,
      retryAfter: error.isBusy ? error.retryAfter : null,
    );
  }

  @override
  Future<void> logout() async {
    final guarded = _tokenStore is GuardedAuthTokenStore ? _tokenStore : null;
    guarded?.invalidatePendingWrites();
    String? accessToken;
    String? refreshToken;
    try {
      accessToken = await _tokenStore.read();
      refreshToken = await _tokenStore.readRefreshToken();
    } catch (_) {
      // Clear what is available even if a platform credential read fails.
    }
    if (accessToken != null) {
      try {
        final pushToken = await AndroidPushService.tokenForLogout();
        if (pushToken != null) {
          await _apiClient.postJson<void>(
            'notifications/devices/unregister',
            bearerToken: accessToken,
            body: {'platform': 'android', 'token': pushToken},
            decoder: (_) {},
          );
        }
      } catch (_) {
        // Account switching rebinds the token and drops old queued jobs.
      }
    }
    try {
      await AndroidPushService.clearRegisteredToken();
    } catch (_) {
      // A secure-storage failure must not block account logout.
    }
    await _tokenStore.delete();
    if (accessToken == null && refreshToken == null) return;
    try {
      if (accessToken != null) {
        await _revokeSession(accessToken, refreshToken);
        return;
      }
    } on MushukistanApiException catch (error) {
      if (!error.isSessionInvalid || refreshToken == null) return;
    } catch (_) {
      return;
    }
    if (refreshToken == null) return;
    try {
      final renewed = await _apiClient.postJson<AuthSession>(
        'auth/refresh',
        authenticated: false,
        body: <String, Object?>{'refresh_token': refreshToken},
        decoder: AuthSession.fromJson,
      );
      await _revokeSession(renewed.accessToken, refreshToken);
    } catch (_) {
      // Local credentials have already been removed. An unreachable server
      // cannot confirm revocation; an invalid refresh token is unusable.
    }
  }

  Future<void> _revokeSession(String accessToken, String? refreshToken) {
    return _apiClient.postJson<Object?>(
      'auth/logout',
      authenticated: false,
      bearerToken: accessToken,
      body: refreshToken == null
          ? null
          : <String, Object?>{'refresh_token': refreshToken},
      decoder: (_) => null,
    );
  }

  int? get _sessionRevision =>
      _tokenStore is GuardedAuthTokenStore ? _tokenStore.revision : null;

  Future<void> _deleteIfRevision(int? revision) async {
    if (_tokenStore is GuardedAuthTokenStore) {
      await _tokenStore.deleteIfRevision(revision!);
    } else {
      await _tokenStore.delete();
    }
  }

  Future<void> _persistSession(AuthSession session, int? revision,
      {bool newSession = true}) async {
    if (_tokenStore is GuardedAuthTokenStore) {
      final written = await _tokenStore.writeTokensIfRevision(revision!,
          accessToken: session.accessToken,
          refreshToken: session.refreshToken,
          newSession: newSession);
      if (!written) {
        throw const MushukistanApiException(
          kind: ApiFailureKind.unauthorized,
          code: 'SESSION_CHANGED',
          message: 'Session changed during sign-in.',
        );
      }
      return;
    }
    await _tokenStore.writeTokens(
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
    );
  }

  String _restoreInvalidMessage(MushukistanApiException error) {
    if (error.code == 'ACCOUNT_DISABLED') {
      return 'Your account is disabled.';
    }
    return 'Your session expired. Please sign in again.';
  }
}
