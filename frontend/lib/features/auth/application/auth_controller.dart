import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_environment.dart';
import '../../../core/localization/language_controller.dart';
import '../../../core/network/api_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_store_provider.dart';
import '../../../core/storage/token_store.dart';
import '../../../core/startup/startup_log.dart';
import '../domain/auth_models.dart';
import '../domain/auth_notice.dart';
import '../domain/auth_repository.dart';
import '../infrastructure/auth_repository_impl.dart';
import '../infrastructure/google_sign_in_service.dart';

/// Where the session stands. Only [unauthenticated] means "signed out"; it is entered by an
/// explicit logout, a confirmed invalid/revoked credential, or when no credentials exist.
enum AuthPhase {
  /// Not determined yet.
  initial,

  /// Checking stored credentials with the server.
  restoring,

  /// No usable session: never signed in, explicit logout, or credentials confirmed invalid.
  unauthenticated,
  verificationRequired,
  authenticating,
  authenticated,

  /// Credentials are stored and have **not** been rejected, but the server could not be reached
  /// (offline, timeout, 5xx). The session is neither valid nor lost: it is preserved and
  /// re-checked automatically and on demand. Never treated as a logout.
  sessionUnavailable,

  /// Unexpected local failure while reading credentials; retry is offered.
  failure,
}

class AuthState {
  const AuthState._({
    required this.phase,
    this.user,
    this.notice,
    this.fieldErrors = const <String, String>{},
    this.retryable = false,
    this.prefillEmail,
    this.pendingVerificationEmail,
    this.devVerificationToken,
    this.reconnecting = false,
    this.busyUntil,
  });

  final AuthPhase phase;
  final MushukistanUser? user;

  /// What to tell the user, as a code: screens localize it (`AuthMessageStrings`).
  final AuthNotice? notice;
  final Map<String, String> fieldErrors;
  final bool retryable;

  /// An address for Login to fill in (after a password reset). Never put in a URL.
  final String? prefillEmail;
  final String? pendingVerificationEmail;
  final String? devVerificationToken;

  /// Set while the server has asked the app to wait (429 / 503 SERVICE_BUSY with `Retry-After`)
  /// before the next automatic session check; manual retries are held back until then.
  final DateTime? busyUntil;

  /// Only for [AuthPhase.sessionUnavailable]: a re-check is in flight right now.
  final bool reconnecting;

  bool get isAuthenticated => phase == AuthPhase.authenticated;

  /// True until the startup session check has an answer. Neither signed in nor a guest yet:
  /// UI must not offer sign-in or show account controls in this state.
  bool get isResolving =>
      phase == AuthPhase.initial || phase == AuthPhase.restoring;

  /// True while a stored session exists but the server could not confirm it.
  bool get hasUnconfirmedSession => phase == AuthPhase.sessionUnavailable;
  bool get isBusy =>
      phase == AuthPhase.restoring || phase == AuthPhase.authenticating;
  bool get hasError => notice != null && notice!.isError && !notice!.isEmpty;

  /// A notice that is not an error (for example "password changed").
  bool get hasInfo => notice != null && !notice!.isError && !notice!.isEmpty;
  factory AuthState.initial() => const AuthState._(phase: AuthPhase.initial);

  factory AuthState.restoring() =>
      const AuthState._(phase: AuthPhase.restoring);

  factory AuthState.unauthenticated({
    AuthNotice? notice,
    Map<String, String> fieldErrors = const <String, String>{},
    String? prefillEmail,
  }) {
    return AuthState._(
      phase: AuthPhase.unauthenticated,
      notice: notice,
      fieldErrors: fieldErrors,
      prefillEmail: prefillEmail,
    );
  }

  factory AuthState.authenticating() =>
      const AuthState._(phase: AuthPhase.authenticating);

  factory AuthState.verificationRequired({
    required String email,
    AuthNotice? notice,
    String? devVerificationToken,
  }) {
    return AuthState._(
      phase: AuthPhase.verificationRequired,
      notice: notice,
      pendingVerificationEmail: email,
      devVerificationToken: devVerificationToken,
    );
  }

  factory AuthState.authenticated(MushukistanUser user) {
    return AuthState._(phase: AuthPhase.authenticated, user: user);
  }

  factory AuthState.sessionUnavailable({
    required AuthNotice notice,
    bool retryable = true,
    bool reconnecting = false,
    DateTime? busyUntil,
  }) {
    return AuthState._(
      phase: AuthPhase.sessionUnavailable,
      notice: notice,
      retryable: retryable,
      reconnecting: reconnecting,
      busyUntil: busyUntil,
    );
  }

  factory AuthState.failure({
    required AuthNotice notice,
    bool retryable = true,
  }) {
    return AuthState._(
      phase: AuthPhase.failure,
      notice: notice,
      retryable: retryable,
    );
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return MushukistanAuthRepository(
    apiClient: ref.watch(apiClientProvider),
    tokenStore: ref.watch(tokenStoreProvider),
  );
});

final googleIdentityTokenProvider =
    Provider<GoogleIdentityTokenProvider>((ref) {
  return GoogleSignInService(ref.watch(appEnvironmentProvider));
});

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(
    ref.watch(authRepositoryProvider),
    ref.watch(googleIdentityTokenProvider),
    tokenStore: ref.watch(tokenStoreProvider),
    // Read at sign-in time so a new Google account gets the language on screen.
    preferredLanguage: () => ref.read(appLanguageProvider).code,
  );
});

final currentUserProvider = Provider<MushukistanUser?>((ref) {
  return ref.watch(authControllerProvider.select((state) => state.user));
});

/// Delays before the automatic re-checks of an unconfirmed session. The list is the whole budget:
/// after the last attempt nothing runs in the background any more; the user (Retry button) or an
/// app resume starts a new round. This keeps an outage from turning into endless polling.
const List<Duration> defaultReconnectBackoff = <Duration>[
  Duration(seconds: 3),
  Duration(seconds: 6),
  Duration(seconds: 12),
  Duration(seconds: 24),
  Duration(seconds: 48),
];

class AuthController extends StateNotifier<AuthState> {
  AuthController(
    this._repository,
    this._googleIdentityTokens, {
    Duration restoreTimeout = const Duration(seconds: 20),
    AuthTokenStore? tokenStore,
    List<Duration> reconnectBackoff = defaultReconnectBackoff,
    Duration maxBusyWait = const Duration(seconds: 60),
    DateTime Function() clock = DateTime.now,
    String? Function()? preferredLanguage,
  })  : _restoreTimeout = restoreTimeout,
        _preferredLanguage = preferredLanguage,
        _reconnectBackoff = reconnectBackoff,
        _maxBusyWait = maxBusyWait,
        _clock = clock,
        _tokenStore = tokenStore,
        super(AuthState.restoring()) {
    if (tokenStore is GuardedAuthTokenStore) {
      _credentialInvalidations = tokenStore.invalidations.listen((_) {
        if (!mounted) return;
        // Credentials removed while signed in, and not by this app's own sign-out: the server
        // refused the session (expired, revoked elsewhere). Login says so and keeps the address
        // (E2E-03, APP-09). A sign-out has already left the signed-in state.
        final endedByServer = state.isAuthenticated && !_clearingLocalSession;
        final email = state.user?.email;
        _authEpoch++;
        _cancelReconnect();
        state = endedByServer
            ? AuthState.unauthenticated(
                notice: const AuthNotice(AuthNoticeCode.sessionExpired,
                    isError: true),
                prefillEmail: email,
              )
            : AuthState.unauthenticated();
      });
    }
    unawaited(restoreSession());
  }

  final AuthRepository _repository;
  final GoogleIdentityTokenProvider _googleIdentityTokens;
  final String? Function()? _preferredLanguage;
  final Duration _restoreTimeout;
  final Set<Timer> _restoreTimeoutTimers = <Timer>{};
  final List<Duration> _reconnectBackoff;
  final Duration _maxBusyWait;
  final DateTime Function() _clock;
  final AuthTokenStore? _tokenStore;
  DateTime? _busyUntil;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  Future<void>? _restoreInFlight;
  Future<void>? _logoutInFlight;
  StreamSubscription<void>? _credentialInvalidations;
  int _authEpoch = 0;

  /// True while this controller clears the stored credentials itself (after a password reset).
  bool _clearingLocalSession = false;

  Future<void> restoreSession({bool force = false}) async {
    if (!force && _restoreInFlight != null) {
      return _restoreInFlight!;
    }

    final future = _performRestoreSession();
    _restoreInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_restoreInFlight, future)) {
        _restoreInFlight = null;
      }
    }
  }

  Future<void>? _revalidateInFlight;

  /// Quiet re-check of a signed-in session, e.g. after a long time in the background. The
  /// signed-in UI stays as it is while it runs; only a definitive answer from the server (the
  /// credentials were rejected and could not be refreshed, in which case the repository has
  /// already cleared them) ends the session. Offline, timeouts and server errors change nothing.
  /// No-op unless signed in, and never overlaps a restore or another re-check.
  Future<void> revalidateSession() {
    if (!state.isAuthenticated ||
        _restoreInFlight != null ||
        _logoutInFlight != null) {
      return Future<void>.value();
    }
    final inFlight = _revalidateInFlight;
    if (inFlight != null) return inFlight;
    final future = _performRevalidation();
    _revalidateInFlight = future;
    return future.whenComplete(() {
      if (identical(_revalidateInFlight, future)) _revalidateInFlight = null;
    });
  }

  Future<void> _performRevalidation() async {
    final epoch = _authEpoch;
    final userId = state.user?.id;
    final SessionRestoreResult result;
    try {
      result = await _withRestoreTimeout(_repository.restoreSession());
    } catch (_) {
      return; // Unreachable or unexpected: keep the session as it is.
    }
    if (!mounted || epoch != _authEpoch || state.user?.id != userId) return;
    switch (result) {
      case SessionRestoreSuccess(:final session):
        if (session.user.id == userId) {
          state = AuthState.authenticated(session.user);
        }
      case SessionRestoreInvalid():
        logStartupStage('Session revalidation: credentials rejected');
        _cancelReconnect();
        state = AuthState.unauthenticated(
          notice: _invalidSessionNotice(result),
          prefillEmail: state.user?.email,
        );
      case SessionRestoreMissing():
      case SessionRestoreFailure():
        // Missing: credentials changed underneath (another login or a logout elsewhere), which
        // the token store already reports on its own. Failure: temporary. Neither is a rejection.
        break;
    }
  }

  /// User-initiated (Retry button) or lifecycle-initiated (app resumed) re-check of a stored
  /// session that could not be confirmed. Starts a fresh automatic-retry round. No-op in every
  /// other phase, so it is safe to call from a lifecycle observer.
  ///
  /// While the server's busy wait (`Retry-After`) runs, this does nothing: the scheduled check
  /// runs when the wait ends, so neither the button nor an app resume can hammer a busy server.
  Future<void> retrySession() async {
    if (state.phase != AuthPhase.sessionUnavailable) return;
    final busyUntil = _busyUntil;
    if (busyUntil != null && _clock().isBefore(busyUntil)) return;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    await restoreSession();
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _busyUntil = null;
  }

  /// Schedules the next automatic check. After a busy answer the delay is the longer of the
  /// backoff step and the server's `Retry-After` (capped at [_maxBusyWait]).
  void _scheduleReconnect({bool busy = false, Duration? retryAfter}) {
    _reconnectTimer?.cancel();
    _busyUntil = null;
    if (_reconnectAttempts >= _reconnectBackoff.length) return;
    var delay = _reconnectBackoff[_reconnectAttempts++];
    if (busy) {
      final asked = retryAfter == null
          ? Duration.zero
          : (retryAfter > _maxBusyWait ? _maxBusyWait : retryAfter);
      if (asked > delay) delay = asked;
      _busyUntil = _clock().add(delay);
    }
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _busyUntil = null;
      if (!mounted || state.phase != AuthPhase.sessionUnavailable) return;
      unawaited(restoreSession());
    });
  }

  void _enterSessionUnavailable(
    AuthNotice notice,
    bool retryable, {
    bool busy = false,
    Duration? retryAfter,
  }) {
    if (retryable) {
      _scheduleReconnect(busy: busy, retryAfter: retryAfter);
    } else {
      _busyUntil = null;
    }
    state = AuthState.sessionUnavailable(
      notice: notice,
      retryable: retryable,
      busyUntil: _busyUntil,
    );
  }

  Future<void> _performRestoreSession() async {
    final epoch = _authEpoch;
    logStartupStage('Authentication restore started');
    final wasUnavailable = state.phase == AuthPhase.sessionUnavailable;
    // A re-check of an unconfirmed session keeps the "reconnecting" screen instead of
    // flashing the startup spinner, and never drops back to guest UI in between.
    state = wasUnavailable
        ? AuthState.sessionUnavailable(
            notice: state.notice ?? _sessionCheckFailed,
            retryable: state.retryable,
            reconnecting: true,
          )
        : AuthState.restoring();
    late final SessionRestoreResult result;
    try {
      result = await _withRestoreTimeout(_repository.restoreSession());
    } on TimeoutException {
      if (epoch != _authEpoch) return;
      logStartupStage('Authentication restore timed out; session kept');
      _enterSessionUnavailable(
          const AuthNotice(AuthNoticeCode.sessionCheckTimedOut, isError: true),
          true);
      return;
    } catch (_) {
      if (epoch != _authEpoch) return;
      // An unexpected error says nothing about the credentials themselves. If they are still
      // stored, the session is unconfirmed (not signed out); without any, this is a guest.
      final stored = await _hasStoredCredentials();
      if (epoch != _authEpoch) return;
      if (stored == true) {
        logStartupStage('Authentication restore failed; session kept');
        _enterSessionUnavailable(_sessionCheckFailed, true);
        return;
      }
      _cancelReconnect();
      if (stored == false) {
        logStartupStage('Authentication restore failed: guest');
        state = AuthState.unauthenticated();
        return;
      }
      logStartupStage('Authentication restore failed; retry offered');
      state = AuthState.failure(
        notice: _sessionCheckFailed,
        retryable: true,
      );
      return;
    }
    if (epoch != _authEpoch) return;
    switch (result) {
      case SessionRestoreMissing():
        logStartupStage('Authentication restore completed: guest');
        _cancelReconnect();
        state = AuthState.unauthenticated();
        break;
      case SessionRestoreInvalid():
        logStartupStage('Authentication restore cleared invalid session');
        _cancelReconnect();
        state =
            AuthState.unauthenticated(notice: _invalidSessionNotice(result));
        break;
      case SessionRestoreFailure(
          :final retryable,
          :final busy,
          :final retryAfter,
        ):
        logStartupStage(busy
            ? 'Authentication restore: server busy; session kept'
            : 'Authentication restore unavailable; session kept');
        _enterSessionUnavailable(
          _sessionCheckFailed,
          retryable,
          busy: busy,
          retryAfter: retryAfter,
        );
        break;
      case SessionRestoreSuccess(:final session):
        logStartupStage('Authentication restore completed: authenticated');
        _cancelReconnect();
        state = AuthState.authenticated(session.user);
        break;
    }
  }

  /// Whether an access or refresh token is stored; null when it cannot be determined (no store
  /// given, or the store itself failed). Only reads: never clears or changes credentials.
  Future<bool?> _hasStoredCredentials() async {
    final store = _tokenStore;
    if (store == null) return null;
    try {
      final access = await store.read();
      final refresh = await store.readRefreshToken();
      return (access != null && access.trim().isNotEmpty) ||
          (refresh != null && refresh.trim().isNotEmpty);
    } catch (_) {
      return null;
    }
  }

  Future<T> _withRestoreTimeout<T>(Future<T> future) {
    final completer = Completer<T>();
    late final Timer timer;
    timer = Timer(_restoreTimeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Session restore timed out.', _restoreTimeout),
        );
      }
    });
    _restoreTimeoutTimers.add(timer);

    future.then((value) {
      if (!completer.isCompleted) {
        completer.complete(value);
      }
    }).catchError((Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    }).whenComplete(() {
      timer.cancel();
      _restoreTimeoutTimers.remove(timer);
    });

    return completer.future.whenComplete(() {
      timer.cancel();
      _restoreTimeoutTimers.remove(timer);
    });
  }

  Future<void> login(AuthCredentials credentials) async {
    if (_logoutInFlight != null) return;
    _authEpoch++;
    _cancelReconnect();
    final epoch = _authEpoch;
    state = AuthState.authenticating();
    try {
      final session = await _repository.login(credentials);
      if (epoch != _authEpoch) return;
      state = AuthState.authenticated(session.user);
    } on MushukistanApiException catch (error) {
      if (epoch != _authEpoch) return;
      if (error.code == 'EMAIL_NOT_VERIFIED') {
        state = AuthState.verificationRequired(
          email: credentials.email.trim(),
          notice: AuthNotice.fromApi(error),
        );
      } else {
        state = AuthState.unauthenticated(
          notice: AuthNotice.fromApi(error),
          fieldErrors: _fieldErrorsFromDetails(error.details),
        );
      }
      rethrow;
    } catch (_) {
      // APP-08: anything else (a parse or storage failure) must not leave the form busy.
      if (epoch != _authEpoch) rethrow;
      state = AuthState.unauthenticated(notice: _unexpectedFailure);
      rethrow;
    }
  }

  Future<void> register(RegisterCredentials credentials) async {
    state = AuthState.authenticating();
    try {
      final verification = await _repository.register(credentials);
      state = AuthState.verificationRequired(
        email: verification.email,
        notice: const AuthNotice(AuthNoticeCode.registered),
        devVerificationToken: verification.devVerificationToken,
      );
    } on MushukistanApiException catch (error) {
      state = AuthState.unauthenticated(
        notice: AuthNotice.fromApi(error),
        fieldErrors: _fieldErrorsFromDetails(error.details),
      );
      rethrow;
    } catch (_) {
      state = AuthState.unauthenticated(notice: _unexpectedFailure);
      rethrow;
    }
  }

  /// [describeFailure] turns a Google flow failure into the localized message
  /// shown on Login; without it the failure's own notice code is used. Cancelling the
  /// Google sheet is not an error: it leaves no message (and clears an old one).
  Future<void> loginWithGoogle({
    Future<void> Function(String token)? onPasswordRequired,
    String Function(GoogleSignInFailure failure)? describeFailure,
  }) async {
    if (state.isBusy) return;
    state = AuthState.authenticating();
    var idToken = '';
    try {
      idToken = await _googleIdentityTokens.authenticate();
      await loginWithGoogleIdToken(idToken);
    } on GoogleSignInFlowException catch (error) {
      if (error.failure == GoogleSignInFailure.cancelled) {
        state = AuthState.unauthenticated();
        return;
      }
      final described = describeFailure?.call(error.failure);
      state = AuthState.unauthenticated(
        notice: described != null
            ? AuthNotice.localized(described)
            : _googleFailureNotice(error.failure),
      );
      rethrow;
    } on MushukistanApiException catch (error) {
      state = AuthState.unauthenticated(notice: AuthNotice.fromApi(error));
      if (error.code == 'GOOGLE_PASSWORD_REQUIRED' &&
          onPasswordRequired != null) {
        await onPasswordRequired(idToken);
        return;
      }
      rethrow;
    } catch (_) {
      // Unless the ID-token sign-in already said what went wrong.
      if (state.phase == AuthPhase.authenticating) {
        final described = describeFailure?.call(GoogleSignInFailure.failed);
        state = AuthState.unauthenticated(
          notice: described != null
              ? AuthNotice.localized(described)
              : _googleFailureNotice(GoogleSignInFailure.failed),
        );
      }
      rethrow;
    }
  }

  Future<void> loginWithGoogleIdToken(String idToken,
      {String? password}) async {
    if (_logoutInFlight != null) return;
    _authEpoch++;
    _cancelReconnect();
    final epoch = _authEpoch;
    state = AuthState.authenticating();
    try {
      final session = await _repository.loginWithGoogleIdToken(idToken,
          password: password, preferredLanguage: _preferredLanguage?.call());
      if (epoch != _authEpoch) return;
      state = AuthState.authenticated(session.user);
    } on MushukistanApiException catch (error) {
      if (epoch != _authEpoch) return;
      state = AuthState.unauthenticated(notice: AuthNotice.fromApi(error));
      rethrow;
    } catch (_) {
      if (epoch != _authEpoch) rethrow;
      state = AuthState.unauthenticated(notice: _unexpectedFailure);
      rethrow;
    }
  }

  Future<void> resendVerification([String? email]) async {
    final targetEmail = email?.trim().isNotEmpty == true
        ? email!.trim()
        : state.pendingVerificationEmail;
    if (targetEmail == null || targetEmail.isEmpty) {
      state = AuthState.unauthenticated(
        notice: const AuthNotice(AuthNoticeCode.emailRequired, isError: true),
      );
      return;
    }

    try {
      final verification = await _repository.resendVerification(targetEmail);
      state = AuthState.verificationRequired(
        email: verification.email,
        notice: const AuthNotice(AuthNoticeCode.verificationResent),
        devVerificationToken: verification.devVerificationToken,
      );
    } on MushukistanApiException catch (error) {
      state = AuthState.verificationRequired(
        email: targetEmail,
        notice: AuthNotice.fromApi(error),
        devVerificationToken: state.devVerificationToken,
      );
      rethrow;
    }
  }

  /// Verifies the address of an email link (AZ-04). An account with a password must give it and
  /// is then signed in; a Google-created account is verified by the token alone and is told to
  /// sign in with Google. Errors are thrown to the verify page, which shows them itself.
  Future<EmailVerificationOutcome> verifyEmail(String token,
      {String? password}) async {
    if (_logoutInFlight != null) {
      throw const MushukistanApiException(
        kind: ApiFailureKind.unknown,
        code: 'SESSION_CHANGED',
        message: 'Session changed.',
      );
    }
    _authEpoch++;
    _cancelReconnect();
    final epoch = _authEpoch;
    final result = await _repository.verifyEmail(token, password: password);
    final session = result.session;
    if (epoch != _authEpoch) return EmailVerificationOutcome.verified;
    if (session != null) {
      state = AuthState.authenticated(session.user);
      return EmailVerificationOutcome.signedIn;
    }
    state = AuthState.unauthenticated(
      notice: const AuthNotice(AuthNoticeCode.emailVerifiedUseGoogle),
    );
    return EmailVerificationOutcome.verified;
  }

  /// Asks for a reset link. The server answers the same for every address, so the result is
  /// always the "check your inbox" notice; errors (rate limit, network) are thrown.
  Future<String?> requestPasswordReset(String email) async {
    return _repository.requestPasswordReset(email.trim());
  }

  /// Sets a new password with a reset link. The server signs out every device, so credentials
  /// stored here (a signed-in web tab) are cleared, and Login opens with the address filled in.
  Future<void> confirmPasswordReset(
      String token, String newPassword, String confirmPassword) async {
    final email = await _repository.confirmPasswordReset(
      token,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    _authEpoch++;
    _cancelReconnect();
    _clearingLocalSession = true;
    try {
      await _repository.clearLocalSession();
    } catch (_) {
      // The server already revoked these credentials; a failed local delete only means the
      // next request is answered 401.
    } finally {
      _clearingLocalSession = false;
    }
    state = AuthState.unauthenticated(
      notice: const AuthNotice(AuthNoticeCode.passwordResetDone),
      prefillEmail: email,
    );
  }

  Future<void> logout() {
    if (_logoutInFlight case final inFlight?) return inFlight;
    _authEpoch++;
    _cancelReconnect();
    state = AuthState.unauthenticated();
    final future = _repository.logout();
    _logoutInFlight = future;
    return future.whenComplete(() {
      if (identical(_logoutInFlight, future)) _logoutInFlight = null;
    });
  }

  /// Explicit acceptance of the documents named by the current user. Nothing is recorded unless
  /// this is called from a user action; the session itself is never touched.
  Future<void> acceptLegal() async {
    final user = state.user;
    final terms = user?.currentTermsVersion;
    final privacy = user?.currentPrivacyVersion;
    if (!state.isAuthenticated ||
        user == null ||
        terms == null ||
        privacy == null) {
      return;
    }
    final epoch = _authEpoch;
    try {
      await _repository.acceptLegal(
          termsVersion: terms, privacyVersion: privacy);
    } on MushukistanApiException catch (error) {
      if (error.code == 'LEGAL_VERSION_MISMATCH') {
        // The documents changed since this screen loaded: pick up the new versions.
        try {
          await _refreshCurrentUser(user.id, epoch);
        } catch (_) {
          // The original error is what the caller needs to see.
        }
      }
      rethrow;
    }
    await _refreshCurrentUser(user.id, epoch);
  }

  Future<void> _refreshCurrentUser(String userId, int epoch) async {
    final fresh = await _repository.fetchCurrentUser();
    // Ignore the result if the user logged out or switched accounts meanwhile.
    if (epoch != _authEpoch || state.user?.id != userId || fresh.id != userId) {
      return;
    }
    state = AuthState.authenticated(fresh);
  }

  /// Keeps the signed-in user in step after the profile photo changed, so
  /// nothing reading [currentUserProvider] shows the old photo.
  void updateCurrentUserAvatar(String? avatarUrl) {
    final user = state.user;
    if (!state.isAuthenticated || user == null) return;
    state = AuthState.authenticated(user.withAvatarUrl(avatarUrl));
  }

  /// Leaves "check your email" for Login, with the address that waits for verification filled
  /// in (RET-08): after opening the link elsewhere, only the password is left to type.
  void returnToLogin() {
    state =
        AuthState.unauthenticated(prefillEmail: state.pendingVerificationEmail);
  }

  /// Shows an already localized [message] on Login (an empty one clears the notice).
  void showUnauthenticatedMessage(String message) {
    state = AuthState.unauthenticated(notice: AuthNotice.localized(message));
  }

  static const AuthNotice _sessionCheckFailed =
      AuthNotice(AuthNoticeCode.sessionCheckFailed, isError: true);

  /// A failure that is not an API answer: shown as the generic "something went wrong".
  static const AuthNotice _unexpectedFailure =
      AuthNotice(AuthNoticeCode.apiError, isError: true);

  AuthNotice _invalidSessionNotice(SessionRestoreInvalid result) => AuthNotice(
        result.accountSuspended
            ? AuthNoticeCode.accountSuspended
            : result.accountDisabled
                ? AuthNoticeCode.accountDisabled
                : AuthNoticeCode.sessionExpired,
        isError: true,
      );

  Map<String, String> _fieldErrorsFromDetails(Object? details) {
    if (details is! Map) {
      return const <String, String>{};
    }
    final result = <String, String>{};
    for (final entry in details.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (value is String) {
        result[key] = value;
      } else if (value is Iterable) {
        result[key] = value.map((item) => item.toString()).join(', ');
      } else if (value != null) {
        result[key] = value.toString();
      }
    }
    return result;
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    unawaited(_credentialInvalidations?.cancel());
    for (final timer in _restoreTimeoutTimers) {
      timer.cancel();
    }
    _restoreTimeoutTimers.clear();
    super.dispose();
  }
}

/// How a verification link ended: signed in (account with a password) or only verified
/// (Google-created account, which signs in with Google).
enum EmailVerificationOutcome { signedIn, verified }

AuthNotice _googleFailureNotice(GoogleSignInFailure failure) => AuthNotice(
      switch (failure) {
        GoogleSignInFailure.notConfigured => AuthNoticeCode.googleNotConfigured,
        GoogleSignInFailure.unavailable => AuthNoticeCode.googleUnavailable,
        _ => AuthNoticeCode.googleFailed,
      },
      isError: true,
    );
