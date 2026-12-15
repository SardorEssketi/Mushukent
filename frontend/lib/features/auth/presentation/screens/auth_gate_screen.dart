import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/auth_message_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/brand_header.dart';
import '../../../../core/widgets/empty_screen.dart';
import '../../application/auth_controller.dart';

class AuthGateScreen extends ConsumerWidget {
  const AuthGateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final strings = ref.watch(appStringsProvider);

    if (authState.phase == AuthPhase.failure) {
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandWordmark(fontSize: 28)),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    ref.watch(authMessageStringsProvider).notice(authState.notice) ??
                        strings.sessionCheckFailed,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  FilledButton(
                    onPressed: authState.retryable
                        ? () {
                            unawaited(controller.restoreSession(force: true));
                          }
                        : null,
                    child: Text(strings.retry),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () => context.go('/register'),
                    child: Text(strings.createAccount),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (authState.phase == AuthPhase.restoring ||
        authState.phase == AuthPhase.initial) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandWordmark(fontSize: 28),
              const SizedBox(height: AppSpacing.xl),
              const CircularProgressIndicator(),
              const SizedBox(height: AppSpacing.lg),
              Text(
                strings.restoringSession,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      );
    }

    return const EmptyScreen(title: 'Auth Gate');
  }
}
