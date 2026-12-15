import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../auth/application/auth_controller.dart';
import 'profile_screen.dart';
import '../../../../core/widgets/app_back_button.dart';

class AboutAccountScreen extends ConsumerStatefulWidget {
  const AboutAccountScreen({super.key});

  @override
  ConsumerState<AboutAccountScreen> createState() => _AboutAccountScreenState();
}

class _AboutAccountScreenState extends ConsumerState<AboutAccountScreen> {
  bool _isDeleting = false;

  Future<void> _deleteAccount() async {
    if (_isDeleting) {
      return;
    }

    final strings = ref.read(appStringsProvider);
    final confirmed = await _confirmDeleteAccount(context, strings);
    if (!confirmed || !mounted) {
      return;
    }

    setState(() {
      _isDeleting = true;
    });

    // The app's messenger outlives this page: signing out replaces it with the Feed before the
    // confirmation can be shown here (E2E-20).
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(mushukistanApiProvider).deleteMe();
      ref.invalidate(profileMeProvider);
      await ref.read(authControllerProvider.notifier).logout();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.accountDeleted)));
      if (mounted) context.go('/feed');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotDeleteAccount)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final profileAsync = ref.watch(profileMeProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/profile/settings'),
        title: Text(strings.aboutAccount),
      ),
      body: profileAsync.when(
        data: (profile) => ListView(
          padding: const EdgeInsets.all(AppSpacing.screen),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: Text(strings.registered),
              // QA P22: a localized date with the year ("8 дек. 2026 г."), not 2026-12-08.
              subtitle: Text(MaterialLocalizations.of(context)
                  .formatShortDate(profile.registeredAt.toLocal())),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.alternate_email_outlined),
              title: Text(strings.email),
              subtitle: Text(profile.email),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.phone_outlined),
              title: Text(strings.phoneNumber),
              subtitle: Text(_phoneNumberLabel(profile.phoneNumber, strings)),
            ),
            const Divider(),
            _TelegramAccountTile(
              username: profile.telegramUsername,
              strings: strings,
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.policy_outlined),
              title: Text(strings.privacyPolicy),
              // What the document is, in one line; the text itself is one
              // tap away.
              subtitle: Text(
                strings.privacyPolicyRowHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/legal/privacy'),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.article_outlined),
              title: Text(strings.termsOfService),
              subtitle: Text(
                strings.termsOfServiceRowHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/legal/terms'),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: colorScheme.error),
              title: Text(
                strings.accountDeletion,
                style: TextStyle(color: colorScheme.error),
              ),
              subtitle: Text(
                strings.accountDeletionRowHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _isDeleting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.chevron_right_rounded, color: colorScheme.error),
              onTap: _isDeleting ? null : _deleteAccount,
            ),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => AppStatePanel(
          icon: Icons.error_outline,
          title: strings.aboutAccount,
          message:
              strings.loadFailed(error, otherwise: strings.couldNotLoadProfile),
          action: FilledButton(
            onPressed: () => ref.invalidate(profileMeProvider),
            child: Text(strings.retry),
          ),
        ),
      ),
    );
  }
}

class _TelegramAccountTile extends StatelessWidget {
  const _TelegramAccountTile({
    required this.username,
    required this.strings,
  });

  final String? username;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final normalized = _normalizedTelegramUsername(username);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.send_outlined),
      title: Text(strings.telegramUsername),
      subtitle: Text(
        normalized == null ? strings.notAdded : '@$normalized',
      ),
      trailing:
          normalized == null ? null : const Icon(Icons.open_in_new_outlined),
      onTap: normalized == null
          ? null
          : () => unawaited(
                launchUrl(
                  Uri.https('t.me', normalized),
                  mode: LaunchMode.externalApplication,
                ),
              ),
    );
  }
}

Future<bool> _confirmDeleteAccount(
  BuildContext context,
  AppStrings strings,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => _DeleteAccountConfirmationDialog(
      strings: strings,
    ),
  );

  return confirmed ?? false;
}

class _DeleteAccountConfirmationDialog extends StatefulWidget {
  const _DeleteAccountConfirmationDialog({required this.strings});

  final AppStrings strings;

  @override
  State<_DeleteAccountConfirmationDialog> createState() =>
      _DeleteAccountConfirmationDialogState();
}

class _DeleteAccountConfirmationDialogState
    extends State<_DeleteAccountConfirmationDialog> {
  static const _confirmationDelaySeconds = 5;

  Timer? _timer;
  int _secondsRemaining = _confirmationDelaySeconds;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining <= 1) {
        timer.cancel();
        if (mounted) {
          setState(() {
            _secondsRemaining = 0;
          });
        }
        return;
      }

      if (mounted) {
        setState(() {
          _secondsRemaining -= 1;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.strings.confirmDeleteAccountTitle),
      content: Text(widget.strings.confirmDeleteAccountMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(widget.strings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: _secondsRemaining == 0
              ? () => Navigator.of(context).pop(true)
              : null,
          child: Text(
            _secondsRemaining == 0
                ? widget.strings.deleteAccount
                : '${widget.strings.deleteAccount} ($_secondsRemaining)',
          ),
        ),
      ],
    );
  }
}

String _phoneNumberLabel(String? phoneNumber, AppStrings strings) {
  final trimmed = phoneNumber?.trim() ?? '';
  return trimmed.isEmpty ? strings.notAdded : trimmed;
}

String? _normalizedTelegramUsername(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return null;
  }
  final withoutAt = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
  return withoutAt.isEmpty ? null : withoutAt;
}
