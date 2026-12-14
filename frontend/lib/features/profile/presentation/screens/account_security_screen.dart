import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/account_security_strings.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../auth/infrastructure/account_security_repository.dart';
import '../../../../core/widgets/app_back_button.dart';

class AccountSecurityScreen extends ConsumerStatefulWidget {
  const AccountSecurityScreen({super.key});

  @override
  ConsumerState<AccountSecurityScreen> createState() =>
      _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends ConsumerState<AccountSecurityScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late Future<SignInMethods> _methods;
  bool _busy = false;
  bool _editingPassword = false;
  bool _showPassword = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    _methods = ref.read(accountSecurityRepositoryProvider).getMethods();
  }

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _methods = ref.read(accountSecurityRepositoryProvider).getMethods();
    });
  }

  Future<void> _savePassword() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final strings = ref.read(accountSecurityStringsProvider);
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final repository = ref.read(accountSecurityRepositoryProvider);
      await repository.changePassword(
          _current.text, _password.text, _confirmation.text);
      _current.clear();
      _password.clear();
      _confirmation.clear();
      if (!mounted) return;
      setState(() {
        _editingPassword = false;
        _success = strings.saved;
      });
      _reload();
    } on MushukistanApiException catch (error) {
      if (mounted) {
        setState(() => _error = _passwordErrorMessage(error, strings));
      }
    } on Object {
      if (mounted) setState(() => _error = strings.saveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Change-password errors in the user's language. The generic API message
  /// for INVALID_CREDENTIALS mentions the email, which is not part of this form.
  static String _passwordErrorMessage(
    MushukistanApiException error,
    AccountSecurityStrings strings,
  ) {
    switch (error.code) {
      case 'INVALID_CREDENTIALS':
        return strings.currentPasswordIncorrect;
      case 'PASSWORD_NOT_SET':
        return strings.passwordNotSet;
      case 'RATE_LIMIT_EXCEEDED':
        return strings.tooManyAttempts;
      case 'VALIDATION_ERROR':
        // The service reports a mismatch as {confirm_password: [...]};
        // schema errors on any password field are about its length.
        final details = error.details;
        if (details is Map && details.containsKey('confirm_password')) {
          return strings.passwordMismatch;
        }
        final fields = _invalidFields(details);
        if (fields.contains('password') ||
            fields.contains('new_password') ||
            fields.contains('confirm_password')) {
          return strings.passwordLength;
        }
        return strings.saveFailed;
      default:
        return strings.saveFailed;
    }
  }

  /// Field names in a VALIDATION_ERROR: the service sends a map of field to
  /// reasons, request-schema errors a list of `{loc: [..., field]}` entries.
  static Set<String> _invalidFields(Object? details) {
    if (details is Map) return {for (final key in details.keys) '$key'};
    if (details is List) {
      return {
        for (final entry in details)
          if (entry is Map && entry['loc'] is List)
            for (final part in entry['loc'] as List) '$part',
      };
    }
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(accountSecurityStringsProvider);
    final appStrings = ref.watch(appStringsProvider);
    final user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/profile/settings'),
        title: Text(strings.title),
      ),
      body: AppContentWidth(
        maxWidth: AppWidths.compact,
        child: FutureBuilder<SignInMethods>(
          future: _methods,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: _reload,
                    child: Text(strings.loadFailed),
                  ),
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            final methods = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(strings.emailAddress,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(user?.email ?? strings.emailUnavailable),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          Icon(
                            methods.emailVerified
                                ? Icons.verified_outlined
                                : Icons.info_outline,
                            size: 18,
                            color: methods.emailVerified
                                ? AppColors.of(context).home.onTint
                                : Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(methods.emailVerified
                                ? strings.emailVerified
                                : strings.emailNeedsVerification),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                if (methods.hasPassword) ...[
                  Text(strings.password,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.lock_outline),
                          // The heading above already says «Пароль»; the
                          // row states the fact in one line.
                          title: Text(appStrings.passwordIsSet),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (!_editingPassword)
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      _editingPassword = true;
                                    }),
                            child: Text(strings.changePassword),
                          ),
                        if (_editingPassword)
                          Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _current,
                                  enabled: !_busy,
                                  obscureText: !_showPassword,
                                  decoration: InputDecoration(
                                      labelText: strings.currentPassword),
                                  validator: (value) =>
                                      value?.isNotEmpty == true
                                          ? null
                                          : strings.required,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                TextFormField(
                                  controller: _password,
                                  enabled: !_busy,
                                  obscureText: !_showPassword,
                                  decoration: InputDecoration(
                                    labelText: strings.newPassword,
                                    suffixIcon: PasswordVisibilityButton(
                                      obscured: !_showPassword,
                                      strings: appStrings,
                                      onPressed: _busy
                                          ? null
                                          : () => setState(() =>
                                              _showPassword = !_showPassword),
                                    ),
                                  ),
                                  validator: (value) => value != null &&
                                          value.length >= 8 &&
                                          value.length <= 128
                                      ? null
                                      : strings.passwordLength,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                TextFormField(
                                  controller: _confirmation,
                                  enabled: !_busy,
                                  obscureText: !_showPassword,
                                  decoration: InputDecoration(
                                      labelText: strings.confirmPassword),
                                  validator: (value) => value == _password.text
                                      ? null
                                      : strings.passwordMismatch,
                                ),
                                const SizedBox(height: AppSpacing.md),
                                FilledButton(
                                  onPressed: _busy ? null : _savePassword,
                                  child: _busy
                                      ? const CircularProgressIndicator()
                                      : Text(strings.save),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (methods.hasPassword) const SizedBox(height: AppSpacing.lg),
                // A full row instead of a small text link, in the error
                // colour like the other account actions that end something.
                const Divider(height: 1),
                ListTile(
                  key: const ValueKey('security-logout'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 56,
                  iconColor: Theme.of(context).colorScheme.error,
                  textColor: Theme.of(context).colorScheme.error,
                  leading: const Icon(Icons.logout_outlined),
                  title: Text(appStrings.logout),
                  enabled: !_busy,
                  onTap: _busy
                      ? null
                      : () async {
                          await ref
                              .read(authControllerProvider.notifier)
                              .logout();
                        },
                ),
                const Divider(height: 1),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                if (_success != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(_success!),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
