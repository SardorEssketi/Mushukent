import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/navigation/back_to_feed_scope.dart';
import '../../../../core/localization/auth_message_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../application/auth_controller.dart';

/// "Check your inbox" after sign-up, and the page an email verification link opens.
///
/// A link first tries the token alone: that verifies an account without a password (created with
/// Google), which then signs in with Google. An account with a password answers
/// `PASSWORD_REQUIRED` and the page asks for the password, which verifies the address and signs
/// the user in (AZ-04: a person who did not register cannot finish someone else's registration).
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({
    super.key,
    this.token,
  });

  final String? token;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

enum _LinkStep {
  checking,
  needsPassword,
  submitting,
  verifiedUseGoogle,
  failed
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  _LinkStep _step = _LinkStep.checking;
  String? _linkError;
  Timer? _resendCooldownTimer;
  int _resendCooldownSeconds = 0;

  bool get _hasToken => widget.token?.trim().isNotEmpty == true;
  String get _token => widget.token!.trim();

  @override
  void dispose() {
    _resendCooldownTimer?.cancel();
    _passwordController.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _resendCooldownTimer?.cancel();
    setState(() {
      _resendCooldownSeconds = 60;
    });
    _resendCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldownSeconds <= 1) {
        timer.cancel();
        setState(() {
          _resendCooldownSeconds = 0;
        });
        return;
      }
      setState(() {
        _resendCooldownSeconds -= 1;
      });
    });
  }

  Future<void> _resendVerification(String email) async {
    if (_resendCooldownSeconds > 0) {
      return;
    }
    _startResendCooldown();
    try {
      await ref.read(authControllerProvider.notifier).resendVerification(email);
    } on Object {
      // Surface handled by auth state.
    }
  }

  @override
  void initState() {
    super.initState();
    if (_hasToken) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_verify());
      });
    }
  }

  /// Without [password] this is the first, token-only attempt.
  Future<void> _verify({String? password}) async {
    setState(() {
      _step = password == null ? _LinkStep.checking : _LinkStep.submitting;
      _linkError = null;
    });
    // The app's messenger outlives this page, which the router replaces once signed in.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final messages = ref.read(authMessageStringsProvider);
    try {
      final outcome = await ref
          .read(authControllerProvider.notifier)
          .verifyEmail(_token, password: password);
      if (outcome == EmailVerificationOutcome.signedIn) {
        // Signed in: the router lands the user (the Feed, or where they were going), and this
        // says what happened there (UX-23).
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
              SnackBar(content: Text(messages.emailVerifiedSignedIn)));
        return;
      }
      if (!mounted) return;
      setState(() => _step = _LinkStep.verifiedUseGoogle);
    } on MushukistanApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'PASSWORD_REQUIRED') {
          _step = _LinkStep.needsPassword;
        } else if (error.code == 'INVALID_CREDENTIALS' && password != null) {
          _step = _LinkStep.needsPassword;
          _linkError = messages.apiError(error);
        } else {
          _step = _LinkStep.failed;
          _linkError = messages.apiError(error);
        }
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _step = _LinkStep.failed;
        _linkError = ref.read(appStringsProvider).couldNotVerifyEmailLink;
      });
    }
  }

  void _submitPassword() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    unawaited(_verify(password: _passwordController.text));
  }

  void _goBackToLogin(BuildContext context) {
    ref.read(authControllerProvider.notifier).returnToLogin();
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final strings = ref.watch(appStringsProvider);
    final messages = ref.watch(authMessageStringsProvider);
    final email = authState.pendingVerificationEmail;

    if (_hasToken) {
      return _buildLinkPage(context, strings, messages);
    }

    return Scaffold(
      appBar: AppBar(
        leading: const BackToFeedButton(),
        title: Text(strings.verifyEmail),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              Text(
                strings.confirmYourEmail,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Text(
                messages.notice(authState.notice) ??
                    (email == null || email.isEmpty
                        ? strings.verifyEmailWithoutAddress
                        : strings.verifyEmailWithAddress.replaceAll(
                            '{email}',
                            email,
                          )),
                style: authState.hasError
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
              const SizedBox(height: 16),
              Text(
                strings.devVerificationHelp,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              if (authState.devVerificationToken != null) ...[
                FilledButton(
                  // Development only: opens the same page an email link opens.
                  onPressed: () => context.go(
                    Uri(
                      path: '/verify-email',
                      queryParameters: {
                        'token': authState.devVerificationToken!,
                      },
                    ).toString(),
                  ),
                  child: Text(strings.verifyNow),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton.tonal(
                onPressed:
                    email == null || email.isEmpty || _resendCooldownSeconds > 0
                        ? null
                        : () {
                            unawaited(_resendVerification(email));
                          },
                child: Text(
                  _resendCooldownSeconds > 0
                      ? '${strings.resendVerification} ($_resendCooldownSeconds)'
                      : strings.resendVerification,
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _goBackToLogin(context),
                child: Text(strings.backToLogin),
              ),
              TextButton(
                key: const ValueKey('verify-forgot-password'),
                onPressed: () => context.go('/forgot-password', extra: email),
                child: Text(messages.forgotPassword),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLinkPage(
    BuildContext context,
    AppStrings strings,
    AuthMessageStrings messages,
  ) {
    final address = emailFromVerificationToken(_token);
    final busy = _step == _LinkStep.checking || _step == _LinkStep.submitting;
    final errorStyle = TextStyle(color: Theme.of(context).colorScheme.error);
    return Scaffold(
      appBar: AppBar(
        leading: const BackToFeedButton(),
        title: Text(strings.verifyEmail),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              Text(
                strings.confirmYourEmail,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (address != null) ...[
                const SizedBox(height: 8),
                Text(address, key: const ValueKey('verify-address')),
              ],
              const SizedBox(height: 16),
              if (_step == _LinkStep.checking) ...[
                Text(strings.confirmingEmail),
                const SizedBox(height: 24),
                const Center(child: CircularProgressIndicator()),
              ] else if (_step == _LinkStep.verifiedUseGoogle) ...[
                Text(messages.emailVerifiedUseGoogle),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => context.go('/login'),
                  child: Text(strings.continueToLogin),
                ),
              ] else if (_step == _LinkStep.failed) ...[
                Text(_linkError!, style: errorStyle),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => unawaited(_verify()),
                  child: Text(strings.retry),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => _goBackToLogin(context),
                  child: Text(strings.backToLogin),
                ),
              ] else ...[
                Text(messages.verifyPrompt),
                const SizedBox(height: 16),
                Form(
                  key: _formKey,
                  child: TextFormField(
                    key: const ValueKey('verify-password'),
                    controller: _passwordController,
                    enabled: !busy,
                    obscureText: _obscurePassword,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submitPassword(),
                    decoration: InputDecoration(
                      labelText: strings.password,
                      suffixIcon: PasswordVisibilityButton(
                        obscured: _obscurePassword,
                        strings: strings,
                        onPressed: busy
                            ? null
                            : () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                      ),
                    ),
                    validator: (value) =>
                        (value ?? '').isEmpty ? strings.passwordRequired : null,
                  ),
                ),
                if (_linkError != null) ...[
                  const SizedBox(height: 12),
                  Text(_linkError!, style: errorStyle),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('verify-submit'),
                  onPressed: busy ? null : _submitPassword,
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(messages.verifyAndSignIn),
                ),
                const SizedBox(height: 12),
                TextButton(
                  // A reset also verifies the address.
                  onPressed: busy
                      ? null
                      : () => context.go('/forgot-password', extra: address),
                  child: Text(messages.forgotPassword),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The address a verification token was issued for, for display only (the server checks
/// everything). Null when the token is not a readable JWT.
String? emailFromVerificationToken(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final payload =
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
    final claims = jsonDecode(payload);
    final email = claims is Map ? claims['email'] : null;
    return email is String && email.contains('@') ? email : null;
  } catch (_) {
    return null;
  }
}
