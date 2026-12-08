import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/token_store.dart';
import '../../../core/storage/token_store_provider.dart';

final accountSecurityRepositoryProvider =
    Provider<AccountSecurityRepository>((ref) {
  return AccountSecurityRepository(
    ref.watch(apiClientProvider),
    tokenStore: ref.watch(tokenStoreProvider),
  );
});

class SignInMethods {
  const SignInMethods({required this.hasPassword, required this.emailVerified});

  final bool hasPassword;
  final bool emailVerified;

  factory SignInMethods.fromJson(Object? json) {
    final map = (json as Map).cast<String, Object?>();
    return SignInMethods(
      hasPassword: map['has_password'] == true,
      emailVerified: map['email_verified'] == true,
    );
  }
}

class AccountSecurityRepository {
  const AccountSecurityRepository(this._client, {AuthTokenStore? tokenStore})
      : _tokenStore = tokenStore;

  final MushukistanApiClient _client;
  final AuthTokenStore? _tokenStore;

  Future<SignInMethods> getMethods() => _client
      .get<SignInMethods>('auth/methods', decoder: SignInMethods.fromJson);

  /// The server signs out every other device (AZ-06); this device's refresh token is sent so
  /// it stays signed in.
  Future<void> changePassword(
      String current, String password, String confirmation) async {
    String? refreshToken;
    try {
      refreshToken = await _tokenStore?.readRefreshToken();
    } catch (_) {
      // Without the token the server signs out this device too; the user signs in again.
    }
    await _client.postJson<Object?>(
      'auth/change-password',
      body: {
        'current_password': current,
        'new_password': password,
        'confirm_password': confirmation,
        if (refreshToken != null && refreshToken.trim().isNotEmpty)
          'refresh_token': refreshToken,
      },
      decoder: (_) => null,
    );
  }
}
