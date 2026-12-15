import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/account_security_strings.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/auth_message_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/brand_header.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../application/auth_controller.dart';

/// The reset link's token, kept in memory once it has been taken out of the address bar.
final pendingResetTokenProvider = StateProvider<String?>((ref) => null);

/// Sets a new password with an emailed link (RET-03). The link's token is moved from the address
/// into memory at once, so it does not stay in the address bar or the browser history. On success
/// every device is signed out and Login opens with the address filled in.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.token});

  /// The token from the link's `?token=`; null once it has been moved into memory.
  final String? token;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  bool _invalidLink = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final fromLink = widget.token?.trim();
    if (fromLink != null && fromLink.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Not during the build: Riverpod refuses provider writes while widgets build.
        ref.read(pendingResetTokenProvider.notifier).state = fromLink;
        // Replace the address (no new history entry) so the token leaves the address bar.
        Router.neglect(context, () => context.go('/reset-password'));
      });
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String? get _token {
    final fromLink = widget.token?.trim();
    if (fromLink != null && fromLink.isNotEmpty) return fromLink;
    return ref.read(pendingResetTokenProvider);
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final token = _token;
    if (token == null || token.isEmpty) {
      setState(() => _invalidLink = true);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).confirmPasswordReset(
            token,
            _passwordController.text,
            _confirmController.text,
          );
      ref.read(pendingResetTokenProvider.notifier).state = null;
      if (mounted) context.go('/login');
    } on MushukistanApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'INVALID_RESET_TOKEN') {
          _invalidLink = true;
        } else {
          _error = ref.read(authMessageStringsProvider).apiError(error);
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final security = ref.watch(accountSecurityStringsProvider);
    final messages = ref.watch(authMessageStringsProvider);
    final errorStyle = TextStyle(color: Theme.of(context).colorScheme.error);
    final hasToken =
        (widget.token?.trim().isNotEmpty ?? false) ||
            (ref.watch(pendingResetTokenProvider)?.isNotEmpty ?? false);

    return Scaffold(
      // Same layout as Login: the wordmark and one heading.
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/login'),
      ),
      body: Center(
        child: AppContentWidth(
          maxWidth: 440,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            shrinkWrap: true,
            children: [
              BrandHeader(title: messages.newPasswordTitle),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                framelessOnPhone: true,
                child: _invalidLink || !hasToken
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            messages.invalidResetLink,
                            key: const ValueKey('reset-invalid'),
                            style: errorStyle,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          FilledButton(
                            onPressed: () => context.go('/forgot-password'),
                            child: Text(messages.requestNewLink),
                          ),
                        ],
                      )
                    : Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const ValueKey('reset-password'),
                              controller: _passwordController,
                              enabled: !_saving,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: security.newPassword,
                                suffixIcon: PasswordVisibilityButton(
                                  obscured: _obscure,
                                  strings: strings,
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() => _obscure = !_obscure),
                                ),
                              ),
                              validator: (value) {
                                final length = (value ?? '').length;
                                if (length == 0) return security.required;
                                if (length < 8 || length > 128) {
                                  return security.passwordLength;
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            TextFormField(
                              key: const ValueKey('reset-confirm'),
                              controller: _confirmController,
                              enabled: !_saving,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => unawaited(_submit()),
                              decoration: InputDecoration(
                                labelText: security.confirmPassword,
                              ),
                              validator: (value) =>
                                  value != _passwordController.text
                                      ? security.passwordMismatch
                                      : null,
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: AppSpacing.lg),
                              Text(_error!, style: errorStyle),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            FilledButton(
                              key: const ValueKey('reset-submit'),
                              onPressed:
                                  _saving ? null : () => unawaited(_submit()),
                              child: _saving
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(messages.savePassword),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
