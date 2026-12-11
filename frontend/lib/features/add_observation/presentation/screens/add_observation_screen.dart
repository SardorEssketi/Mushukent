import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/analytics/app_analytics.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/validation/phone_numbers.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../application/add_observation_controller.dart';
import '../../application/pet_post_draft_controller.dart';

class AddObservationScreen extends ConsumerStatefulWidget {
  const AddObservationScreen({super.key});

  @override
  ConsumerState<AddObservationScreen> createState() =>
      _AddObservationScreenState();
}

class _AddObservationScreenState extends ConsumerState<AddObservationScreen> {
  Future<void> _openContactRequiredFlow({
    required String path,
    required String requirementMessage,
  }) async {
    final strings = ref.read(appStringsProvider);
    try {
      final profile = await ref.read(mushukistanApiProvider).getMe();
      final phone = profile.phoneNumber?.trim() ?? '';
      if (!mounted) {
        return;
      }
      if (phone.isNotEmpty && isValidUzbekPhoneNumber(phone)) {
        context.go(path);
        return;
      }
      final editProfile = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.phoneNumberRequired),
          content: Text(requirementMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.editProfile),
            ),
          ],
        ),
      );
      if (editProfile == true && mounted) {
        // After the phone is saved the user comes back to this form (QA P7, E2E-08).
        context.go(Uri(path: '/profile/edit', queryParameters: {'return': path})
            .toString());
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotLoadProfile)),
        );
      }
    }
  }

  /// Opens the Cat post or Needs help form. An unfinished draft is never wiped without asking
  /// (QA P4): the user continues it or deletes it and starts a new one.
  Future<void> _startCatPost(String kind) async {
    if (ref.read(addObservationControllerProvider).hasDraft) {
      final strings = ref.read(appStringsProvider);
      final startNew = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.unfinishedPostTitle),
          content: Text(strings.unfinishedPostMessage),
          actions: [
            TextButton(
              key: const ValueKey('unfinished-post-start-new'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.startNewPost),
            ),
            FilledButton(
              key: const ValueKey('unfinished-post-continue'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.continueDraft),
            ),
          ],
        ),
      );
      if (startNew == null || !mounted) return;
      if (!startNew) {
        context.go('/add/details');
        return;
      }
    }
    _started('cat');
    ref.read(addObservationControllerProvider.notifier).reset(kind: kind);
    context.go('/add/details');
  }

  /// A new publication of [postType] was started from the chooser (drafts continue silently).
  void _started(String postType) => ref
      .read(appAnalyticsProvider)
      .track('post_create_started', {'post_type': postType});

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addObservationControllerProvider);
    final strings = ref.watch(appStringsProvider);
    // One draft per post type; each keeps its own Continue / Delete entry.
    final drafts = [
      if (state.hasDraft)
        _DraftEntry(
          label: strings.catPostDraftLabel(
            needsHelp: state.kind == 'needs_help',
            photoCount: state.photos.length,
          ),
          deleteMessage: strings.deleteDraftMessage,
          onContinue: () => context.go('/add/details'),
          onDelete: () =>
              ref.read(addObservationControllerProvider.notifier).reset(),
        ),
      if (ref.watch(lostPetDraftProvider).hasDraft)
        _DraftEntry(
          label: strings.lostPetDraftLabel,
          deleteMessage: strings.deleteLostPetDraftMessage,
          onContinue: () => unawaited(_openContactRequiredFlow(
            path: '/add/lost-pet',
            requirementMessage: strings.phoneNumberRequiredForLostPet,
          )),
          onDelete: () => ref.read(lostPetDraftProvider.notifier).reset(),
        ),
      if (ref.watch(adoptionPostDraftProvider).hasDraft)
        _DraftEntry(
          label: strings.rehomingDraftLabel,
          deleteMessage: strings.deleteRehomingDraftMessage,
          onContinue: () => unawaited(_openContactRequiredFlow(
            path: '/add/adoption',
            requirementMessage: strings.phoneNumberRequiredForAdoption,
          )),
          onDelete: () => ref.read(adoptionPostDraftProvider.notifier).reset(),
        ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(strings.create)),
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      body: AppContentWidth(
        maxWidth: AppWidths.wide,
        child: ListView(
          padding: EdgeInsets.all(
              MediaQuery.sizeOf(context).width < AppWidths.compact
                  ? AppSpacing.lg
                  : AppSpacing.xl),
          children: [
            Text(strings.createInMushukistan,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.chooseShareType,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: AppSpacing.xl),
            LayoutBuilder(builder: (context, constraints) {
              final colors = Theme.of(context).colorScheme;
              final cards = [
                _CreateActionCard(
                  icon: Icons.add_a_photo_outlined,
                  title: strings.catObservation,
                  description: strings.catObservationAddSubtitle,
                  accent: colors.primary,
                  onTap: () => unawaited(_startCatPost('observation')),
                ),
                _CreateActionCard(
                  icon: Icons.volunteer_activism_outlined,
                  title: strings.needsHelp,
                  description: strings.needsHelpCreateSubtitle,
                  accent: colors.secondary,
                  onTap: () => unawaited(_startCatPost('needs_help')),
                ),
                _CreateActionCard(
                  icon: Icons.search_outlined,
                  title: strings.lostPet,
                  description: strings.lostPetAlertSubtitle,
                  accent: colors.error,
                  onTap: () {
                    _started('lost');
                    unawaited(_openContactRequiredFlow(
                      path: '/add/lost-pet',
                      requirementMessage: strings.phoneNumberRequiredForLostPet,
                    ));
                  },
                ),
                _CreateActionCard(
                  icon: Icons.home_outlined,
                  title: strings.findANewHome,
                  description: strings.findANewHomeSubtitle,
                  accent: AppPalette.adoption,
                  onTap: () {
                    _started('adoption');
                    unawaited(_openContactRequiredFlow(
                      path: '/add/adoption',
                      requirementMessage:
                          strings.phoneNumberRequiredForAdoption,
                    ));
                  },
                ),
              ];
              if (constraints.maxWidth < AppWidths.readable - AppSpacing.xl) {
                return Column(children: [
                  for (final card in cards) ...[
                    card.asCompact(),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ]);
              }
              return Column(children: [
                for (var row = 0; row < 2; row++) ...[
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: cards[row * 2]),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(child: cards[row * 2 + 1]),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ]);
            }),
            if (drafts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xl),
              Text(strings.continueDraft,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              for (final draft in drafts) draft,
            ],
          ],
        ),
      ),
    );
  }
}

class _CreateActionCard extends StatelessWidget {
  const _CreateActionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.accent,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final Color accent;
  final VoidCallback onTap;

  /// Phones get a one-handed horizontal tile; wide layouts get a grid card.
  final bool compact;

  _CreateActionCard asCompact() => _CreateActionCard(
        icon: icon,
        title: title,
        description: description,
        accent: accent,
        onTap: onTap,
        compact: true,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Icon(icon, color: accent, size: 28),
      ),
    );
    final text = [
      Text(title, style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.xs),
      Text(
        description,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
    return Semantics(
      button: true,
      label: title,
      child: AppCard(
        onTap: onTap,
        child: compact
            ? Row(
                children: [
                  badge,
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: text,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 138),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    badge,
                    const SizedBox(height: AppSpacing.lg),
                    ...text,
                  ],
                ),
              ),
      ),
    );
  }
}

/// A "Continue draft" card plus its "Delete draft" action, shared by all types.
class _DraftEntry extends ConsumerWidget {
  const _DraftEntry({
    required this.label,
    required this.deleteMessage,
    required this.onContinue,
    required this.onDelete,
  });

  final String label;
  final String deleteMessage;
  final VoidCallback onContinue;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: LayoutBuilder(builder: (context, constraints) {
            final content = Row(children: [
              const Icon(Icons.edit_note_outlined),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Text(label)),
            ]);
            final action = FilledButton.tonal(
              onPressed: onContinue,
              child: Text(strings.continueAction),
            );
            if (constraints.maxWidth < AppWidths.compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  content,
                  const SizedBox(height: AppSpacing.md),
                  action,
                ],
              );
            }
            return Row(children: [Expanded(child: content), action]);
          }),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () async {
              final shouldDelete =
                  await _confirmDeleteDraft(context, strings, deleteMessage);
              if (!shouldDelete) return;
              onDelete();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(strings.draftDeleted)),
                );
              }
            },
            icon: const Icon(Icons.delete_outline),
            label: Text(strings.deleteDraft),
          ),
        ),
      ],
    );
  }
}

Future<bool> _confirmDeleteDraft(
    BuildContext context, AppStrings strings, String message) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.deleteDraftTitle),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(strings.delete),
        ),
      ],
    ),
  );
  return result ?? false;
}
