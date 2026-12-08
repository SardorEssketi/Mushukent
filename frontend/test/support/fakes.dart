import 'dart:async';

import 'package:dio/dio.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';
import 'package:mushukistan_frontend/core/storage/token_store.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_models.dart';
import 'package:mushukistan_frontend/features/auth/domain/auth_repository.dart';
import 'package:mushukistan_frontend/features/auth/infrastructure/google_sign_in_service.dart';

class ApiCall {
  ApiCall({
    required this.method,
    required this.path,
    required this.authenticated,
    this.bearerToken,
    this.body,
    this.queryParameters,
    this.headers,
  });

  final String method;
  final String path;
  final bool authenticated;
  final String? bearerToken;
  final Object? body;
  final Map<String, dynamic>? queryParameters;
  final Map<String, String>? headers;
}

class FakeApiClient implements MushukistanApiClient {
  final calls = <ApiCall>[];
  final handlers = <String, FutureOr<Object?> Function(ApiCall call)>{};

  @override
  Uri? get baseUri => null;

  void setHandler(
    String method,
    String path,
    FutureOr<Object?> Function(ApiCall call) handler,
  ) {
    handlers['$method $path'] = handler;
  }

  Future<T> _handle<T>(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    required bool authenticated,
    String? bearerToken,
    Map<String, String>? headers,
  }) async {
    final call = ApiCall(
      method: method,
      path: path,
      authenticated: authenticated,
      bearerToken: bearerToken,
      body: body,
      queryParameters: queryParameters,
      headers: headers,
    );
    calls.add(call);
    final handler = handlers['$method $path'];
    if (handler == null) {
      throw StateError('No fake handler registered for $method $path');
    }
    final payload = await handler(call);
    return decoder(payload);
  }

  @override
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
  }) {
    return _handle<T>(
      'GET',
      path,
      queryParameters: queryParameters,
      decoder: decoder,
      authenticated: authenticated,
    );
  }

  @override
  Future<T> patchJson<T>(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
  }) {
    return _handle<T>(
      'PATCH',
      path,
      body: body,
      queryParameters: queryParameters,
      decoder: decoder,
      authenticated: authenticated,
    );
  }

  @override
  Future<T> postJson<T>(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
    String? bearerToken,
    Map<String, String>? headers,
  }) {
    return _handle<T>(
      'POST',
      path,
      body: body,
      queryParameters: queryParameters,
      decoder: decoder,
      authenticated: authenticated,
      bearerToken: bearerToken,
      headers: headers,
    );
  }

  @override
  Future<T> postMultipart<T>(
    String path, {
    required FormData formData,
    String? publicationId,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
  }) {
    return _handle<T>(
      'POST',
      path,
      body: formData,
      queryParameters: queryParameters,
      decoder: decoder,
      authenticated: authenticated,
    );
  }

  @override
  Future<T> patchMultipart<T>(
    String path, {
    required FormData formData,
    Map<String, dynamic>? queryParameters,
    required T Function(Object? json) decoder,
    bool authenticated = true,
  }) {
    return _handle<T>(
      'PATCH',
      path,
      body: formData,
      queryParameters: queryParameters,
      decoder: decoder,
      authenticated: authenticated,
    );
  }

  @override
  Future<void> delete(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) async {
    await _handle<Object?>(
      'DELETE',
      path,
      queryParameters: queryParameters,
      decoder: (_) => null,
      authenticated: authenticated,
    );
  }
}

class FakeAuthTokenStore implements AuthTokenStore {
  FakeAuthTokenStore([this.initialToken, this.initialRefreshToken]);

  String? initialToken;
  String? initialRefreshToken;
  String? currentToken;
  String? currentRefreshToken;

  @override
  Future<void> delete() async {
    currentToken = null;
    currentRefreshToken = null;
    initialToken = null;
    initialRefreshToken = null;
  }

  @override
  Future<String?> read() async {
    return currentToken ?? initialToken;
  }

  @override
  Future<String?> readRefreshToken() async {
    return currentRefreshToken ?? initialRefreshToken;
  }

  @override
  Future<void> write(String token) async {
    currentToken = token;
    initialToken = token;
  }

  @override
  Future<void> writeTokens({
    required String accessToken,
    required String? refreshToken,
  }) async {
    currentToken = accessToken;
    initialToken = accessToken;
    currentRefreshToken = refreshToken;
    initialRefreshToken = refreshToken;
  }
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.registerResult,
    this.loginResult,
    this.restoreResult = const SessionRestoreMissing(),
    this.currentUser,
  });

  RegisterCredentials? lastRegisterCredentials;
  AuthCredentials? lastLoginCredentials;
  bool logoutCalled = false;
  Completer<void>? logoutCompleter;
  int restoreCalls = 0;
  int loginCalls = 0;
  int registerCalls = 0;
  Object? loginError;
  Object? registerError;
  Object? resendVerificationError;
  Object? verifyEmailError;
  Object? restoreError;
  Completer<AuthSession>? loginCompleter;
  Completer<VerificationRequirement>? registerCompleter;
  Completer<SessionRestoreResult>? restoreCompleter;
  AuthSession? refreshResult;
  Object? refreshError;
  int refreshCalls = 0;

  final VerificationRequirement? registerResult;
  AuthSession? loginResult;
  SessionRestoreResult restoreResult;
  final MushukistanUser? currentUser;
  String? lastResendVerificationEmail;
  String? lastVerifyEmailToken;
  String? lastGoogleIdToken;
  String? lastGooglePassword;
  String? lastGooglePreferredLanguage;

  @override
  Future<AuthSession> login(AuthCredentials credentials) async {
    loginCalls += 1;
    lastLoginCredentials = credentials;
    final pending = loginCompleter;
    if (pending != null) {
      return pending.future;
    }
    if (loginError != null) {
      throw loginError!;
    }
    final result = loginResult;
    if (result == null) {
      throw StateError('No fake login result configured.');
    }
    return result;
  }

  @override
  Future<VerificationRequirement> register(
      RegisterCredentials credentials) async {
    registerCalls += 1;
    lastRegisterCredentials = credentials;
    final pending = registerCompleter;
    if (pending != null) {
      return pending.future;
    }
    if (registerError != null) {
      throw registerError!;
    }
    final result = registerResult;
    if (result == null) {
      throw StateError('No fake register result configured.');
    }
    return result;
  }

  @override
  Future<AuthSession> loginWithGoogleIdToken(String idToken,
      {String? password, String? preferredLanguage}) async {
    lastGoogleIdToken = idToken;
    lastGooglePassword = password;
    lastGooglePreferredLanguage = preferredLanguage;
    if (loginError != null) {
      throw loginError!;
    }
    final result = loginResult;
    if (result == null) {
      throw StateError('No fake login result configured.');
    }
    return result;
  }

  @override
  Future<VerificationRequirement> resendVerification(String email) async {
    lastResendVerificationEmail = email;
    if (resendVerificationError != null) {
      throw resendVerificationError!;
    }
    return registerResult ??
        VerificationRequirement(
          email: email,
          devVerificationToken: 'dev-token',
        );
  }

  /// When set, a verification with a password signs in with this session.
  AuthSession? verifySession;
  String? lastVerifyPassword;
  String? lastPasswordResetEmail;
  Object? passwordResetError;
  String? lastResetToken;
  String? lastResetPassword;
  Object? confirmResetError;
  String confirmResetEmail = 'reset@example.com';
  int clearLocalSessionCalls = 0;

  @override
  Future<EmailVerificationResult> verifyEmail(String token,
      {String? password}) async {
    lastVerifyEmailToken = token;
    lastVerifyPassword = password;
    if (verifyEmailError != null) {
      throw verifyEmailError!;
    }
    final session = password == null ? null : verifySession;
    return EmailVerificationResult(
      email: session?.user.email ?? '',
      session: session,
    );
  }

  @override
  Future<String?> requestPasswordReset(String email) async {
    lastPasswordResetEmail = email;
    if (passwordResetError != null) {
      throw passwordResetError!;
    }
    return null;
  }

  @override
  Future<String> confirmPasswordReset(
    String token, {
    required String newPassword,
    required String confirmPassword,
  }) async {
    lastResetToken = token;
    lastResetPassword = newPassword;
    if (confirmResetError != null) {
      throw confirmResetError!;
    }
    return confirmResetEmail;
  }

  @override
  Future<void> clearLocalSession() async {
    clearLocalSessionCalls += 1;
  }

  @override
  Future<MushukistanUser> fetchCurrentUser() async {
    final user = _acceptedUser ?? currentUser ?? loginResult?.user;
    if (user == null) {
      throw StateError('No fake current user configured.');
    }
    return user;
  }

  MushukistanUser? _acceptedUser;
  int acceptLegalCalls = 0;
  Object? acceptLegalError;
  MushukistanUser? acceptLegalResult;
  String? lastAcceptedTermsVersion;
  String? lastAcceptedPrivacyVersion;

  @override
  Future<MushukistanUser> acceptLegal({
    required String termsVersion,
    required String privacyVersion,
  }) async {
    acceptLegalCalls += 1;
    lastAcceptedTermsVersion = termsVersion;
    lastAcceptedPrivacyVersion = privacyVersion;
    if (acceptLegalError != null) throw acceptLegalError!;
    final result = acceptLegalResult ?? testUser();
    _acceptedUser = result;
    return result;
  }

  @override
  Future<AuthSession> refreshSession() async {
    refreshCalls += 1;
    if (refreshError != null) {
      throw refreshError!;
    }
    final result = refreshResult ?? loginResult;
    if (result == null) {
      throw StateError('No fake refresh result configured.');
    }
    return result;
  }

  @override
  Future<SessionRestoreResult> restoreSession() async {
    restoreCalls += 1;
    final pending = restoreCompleter;
    if (pending != null) {
      return pending.future;
    }
    if (restoreError != null) {
      throw restoreError!;
    }
    return restoreResult;
  }

  @override
  Future<void> logout() async {
    logoutCalled = true;
    if (logoutCompleter case final pending?) await pending.future;
  }
}

class FakeGoogleIdentityTokenProvider implements GoogleIdentityTokenProvider {
  FakeGoogleIdentityTokenProvider({
    this.idToken = 'google-id-token',
    this.error,
  });

  final String idToken;
  final Object? error;
  int calls = 0;

  @override
  Future<String> authenticate() async {
    calls += 1;
    if (error != null) {
      throw error!;
    }
    return idToken;
  }
}

MushukistanUser testUser({
  String id = '11111111-1111-4111-8111-111111111111',
  String? email = 'user@example.com',
  String? name = 'Sardor',
  String? avatarUrl,
  String? bio = 'Cat lover',
  DateTime? registeredAt,
  int observationCount = 12,
  int totalLikesReceived = 45,
  int commentCount = 17,
  bool allowPublicActivityView = true,
  bool isModerator = false,
  String preferredLanguage = 'en',
  bool legalAcceptanceRequired = false,
}) {
  return MushukistanUser(
    id: id,
    email: email,
    name: name,
    avatarUrl: avatarUrl,
    bio: bio,
    registeredAt: registeredAt ?? DateTime.utc(2026, 7, 1, 10),
    observationCount: observationCount,
    totalLikesReceived: totalLikesReceived,
    commentCount: commentCount,
    allowPublicActivityView: allowPublicActivityView,
    isModerator: isModerator,
    preferredLanguage: preferredLanguage,
    legalAcceptanceRequired: legalAcceptanceRequired,
    currentTermsVersion: '2026-10-15',
    currentPrivacyVersion: '2026-10-30',
  );
}
