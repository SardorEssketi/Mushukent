import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/navigation/back_to_feed_scope.dart';
import '../../../../core/localization/auth_message_strings.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/brand_header.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../application/auth_controller.dart';
import '../../domain/auth_models.dart';
import '../widgets/google_sign_in_action.dart';
import '../widgets/legal_consent_text.dart';
import '../../../../core/localization/language_picker_button.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    // After a password reset Login opens with the account's address filled in.
    final prefill = ref.read(authControllerProvider).prefillEmail;
    if (prefill != null && prefill.isNotEmpty) {
      _emailController.text = prefill;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final controller = ref.read(authControllerProvider.notifier);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    try {
      await controller.login(
        AuthCredentials(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        ),
      );
    } on Object {
      // Surface handled by auth state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final strings = ref.watch(appStringsProvider);
    final messages = ref.watch(authMessageStringsProvider);
    final isLoading = authState.isBusy;
    final redirect = GoRouterState.of(context).uri.queryParameters['redirect'];

    return Scaffold(
      appBar: AppBar(
        // One heading only: the wordmark and «Войти в Mushukistan» below.
        leading: const BackToFeedButton(),
        actions: const [LanguagePickerButton()],
      ),
      body: Center(
        child: AppContentWidth(
          maxWidth: 440,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            shrinkWrap: true,
            children: [
              BrandHeader(title: strings.signInToMushukistan),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                framelessOnPhone: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LegalAgreementText(
                      prefixText: strings.googleLegalLeading,
                      betweenText: strings.agreementBetween,
                      firstLinkText: strings.googleConsentTermsLink,
                      secondLinkText: strings.googleConsentPrivacyLink,
                      suffixText: strings.googleLegalTrailing,
                      enabled: !isLoading,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    GoogleSignInAction(enabled: !isLoading),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                          ),
                          child: Text(
                            strings.orContinueWithEmail,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _emailController,
                            enabled: !isLoading,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: strings.email,
                              hintText: strings.emailHint,
                            ),
                            validator: (value) =>
                                _validateEmail(value, strings),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          TextFormField(
                            controller: _passwordController,
                            enabled: !isLoading,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => unawaited(_submit()),
                            decoration: InputDecoration(
                              labelText: strings.password,
                              suffixIcon: PasswordVisibilityButton(
                                obscured: _obscurePassword,
                                strings: strings,
                                onPressed: isLoading
                                    ? null
                                    : () => setState(() {
                                          _obscurePassword = !_obscurePassword;
                                        }),
                              ),
                            ),
                            validator: (value) =>
                                _validatePassword(value, strings),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: const ValueKey('login-forgot-password'),
                              onPressed: isLoading
                                  ? null
                                  : () => context.go(
                                        '/forgot-password',
                                        // In memory only: never in the address bar.
                                        extra: _emailController.text.trim(),
                                      ),
                              child: Text(messages.forgotPassword),
                            ),
                          ),
                          if (authState.hasError) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              messages.notice(authState.notice)!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ] else if (authState.hasInfo) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              messages.notice(authState.notice)!,
                              key: const ValueKey('login-info-notice'),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          FilledButton(
                            onPressed:
                                isLoading ? null : () => unawaited(_submit()),
                            child: isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(strings.login),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextButton(
                      onPressed: isLoading
                          ? null
                          : () => openAuthEntryFromGate(
                                context,
                                authEntryLocation('/register', redirect),
                              ),
                      child: Text(strings.createAnAccount),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _validateEmail(String? value, AppStrings strings) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return strings.emailRequired;
    if (!email.contains('@')) return strings.invalidEmail;
    return null;
  }

  String? _validatePassword(String? value, AppStrings strings) {
    if ((value ?? '').isEmpty) return strings.passwordRequired;
    return null;
  }
}
