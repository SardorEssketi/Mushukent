import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/auth_message_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/brand_header.dart';
import '../../application/auth_controller.dart';

/// Asks for a password reset link (RET-03). The answer is the same for every address, so the page
/// always says "if an account uses this address, we sent a link"; another request is possible
/// after 60 seconds.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail});

  /// The address typed on Login, handed over in memory (never in the URL).
  final String? initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static const _cooldown = 60;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController =
      TextEditingController(text: widget.initialEmail ?? '');
  bool _sending = false;
  bool _sent = false;
  String? _error;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _cooldownSeconds -= 1;
        if (_cooldownSeconds <= 0) {
          _cooldownSeconds = 0;
          timer.cancel();
        }
      });
    });
  }

  Future<void> _submit() async {
    if (_sending || _cooldownSeconds > 0) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .requestPasswordReset(_emailController.text);
      if (!mounted) return;
      setState(() => _sent = true);
      _startCooldown(_cooldown);
    } on MushukistanApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = ref.read(authMessageStringsProvider).apiError(error));
      if (error.isBusy) {
        final wait = error.retryAfter?.inSeconds ?? _cooldown;
        _startCooldown(wait < 1 ? _cooldown : wait);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final messages = ref.watch(authMessageStringsProvider);
    final errorStyle = TextStyle(color: Theme.of(context).colorScheme.error);

    return Scaffold(
      // Same layout as Login: the wordmark, one heading, and what happens next.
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
              BrandHeader(
                title: messages.forgotPasswordTitle,
                subtitle: strings.forgotPasswordIntro,
              ),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                framelessOnPhone: true,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: const ValueKey('forgot-email'),
                        controller: _emailController,
                        enabled: !_sending,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => unawaited(_submit()),
                        decoration: InputDecoration(
                          labelText: strings.email,
                          hintText: strings.emailHint,
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (email.isEmpty) return strings.emailRequired;
                          if (!email.contains('@')) return strings.invalidEmail;
                          return null;
                        },
                      ),
                      if (_sent) ...[
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          messages.passwordResetRequested,
                          key: const ValueKey('forgot-sent'),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.lg),
                        Text(_error!, style: errorStyle),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      FilledButton(
                        key: const ValueKey('forgot-submit'),
                        onPressed: _sending || _cooldownSeconds > 0
                            ? null
                            : () => unawaited(_submit()),
                        child: _sending
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                _cooldownSeconds > 0
                                    ? messages.sendAgainIn(_cooldownSeconds)
                                    : messages.sendLink,
                              ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextButton(
                        onPressed: () => context.go('/login'),
                        child: Text(strings.backToLogin),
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
