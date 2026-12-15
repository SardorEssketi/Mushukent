import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../application/auth_controller.dart';
import 'session_unavailable_screen.dart';

class AuthRequiredScreen extends ConsumerWidget {
  const AuthRequiredScreen({super.key, this.redirect, this.reason});

  final String? redirect;

  /// What the guest was about to do; null for the general text.
  final AuthGateReason? reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final authState = ref.watch(authControllerProvider);
    final checkingSession = authState.phase == AuthPhase.restoring;
    if (authState.phase == AuthPhase.sessionUnavailable) {
      // Opened by an action that needs a session while the server is unreachable: this is not a
      // sign-in problem, so do not offer sign-in.
      return const SessionUnavailableScreen();
    }

    return Scaffold(
      appBar: AppBar(
          title: checkingSession ? null : Text(strings.signInToMushukistan)),
      body: Center(
        child: AppContentWidth(
          maxWidth: 440,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: AppCard(
              framelessOnPhone: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A page opened by its address parks here while a stored session is checked:
                  // a signed-in user must not read "Account required" meanwhile (E2E-13).
                  if (!checkingSession) ...[
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color:
                              Theme.of(context).colorScheme.surfaceContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lock_outline,
                          size: 32,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      strings.signInRequiredTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Text(
                    checkingSession
                        ? strings.restoringSession
                        : strings.signInRequiredFor(reason),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  if (checkingSession)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    FilledButton(
                      onPressed: () => openAuthEntryFromGate(
                        context,
                        authEntryLocation('/login', redirect),
                      ),
                      child: Text(strings.login),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton(
                      onPressed: () => openAuthEntryFromGate(
                        context,
                        authEntryLocation('/register', redirect),
                      ),
                      child: Text(strings.createAccount),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: () => context.go('/feed'),
                      child: Text(strings.continueBrowsing),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
