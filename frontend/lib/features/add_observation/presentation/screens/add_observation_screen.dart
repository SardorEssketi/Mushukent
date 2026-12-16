import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/analytics/app_analytics.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/validation/phone_numbers.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/sticker.dart';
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

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tones = AppColors.of(context);
    final rows = [
      _CreateTypeRow(
        key: const ValueKey('create-type-observation'),
        icon: Icons.photo_camera_outlined,
        title: strings.catObservation,
        description: strings.catObservationAddSubtitle,
        background: tones.mat,
        border: scheme.outlineVariant,
        tileColor: scheme.surfaceContainer,
        iconColor: scheme.onSurface,
        descriptionColor: scheme.onSurfaceVariant,
        onTap: () => unawaited(_startCatPost('observation')),
      ),
      _CreateTypeRow(
        key: const ValueKey('create-type-needs_help'),
        icon: Icons.favorite_outline_rounded,
        title: strings.needsHelp,
        description: strings.needsHelpCreateSubtitle,
        background: tones.help.tint,
        border: _hairline(tones.help),
        tileColor: tones.help.solid,
        iconColor: tones.help.onSolid,
        descriptionColor: tones.bodyText,
        onTap: () => unawaited(_startCatPost('needs_help')),
      ),
      _CreateTypeRow(
        key: const ValueKey('create-type-lost'),
        icon: Icons.search_outlined,
        title: strings.lostPet,
        description: strings.lostPetAlertSubtitle,
        background: tones.lost.tint,
        border: _hairline(tones.lost),
        tileColor: tones.lost.solid,
        iconColor: tones.lost.onSolid,
        descriptionColor: tones.bodyText,
        onTap: () {
          _started('lost');
          unawaited(_openContactRequiredFlow(
            path: '/add/lost-pet',
            requirementMessage: strings.phoneNumberRequiredForLostPet,
          ));
        },
      ),
      _CreateTypeRow(
        key: const ValueKey('create-type-adoption'),
        icon: Icons.home_outlined,
        title: strings.findANewHome,
        description: strings.findANewHomeSubtitle,
        background: tones.home.tint,
        border: _hairline(tones.home),
        tileColor: tones.home.solid,
        iconColor: tones.home.onSolid,
        descriptionColor: tones.bodyText,
        onTap: () {
          _started('adoption');
          unawaited(_openContactRequiredFlow(
            path: '/add/adoption',
            requirementMessage: strings.phoneNumberRequiredForAdoption,
          ));
        },
      ),
    ];

    // No app bar; the display heading names the page. The stickers sit in
    // the header only, in a column of their own right after the heading (not
    // in the far corner of a wide window), never on or next to the help and
    // lost tiles.
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: SafeArea(
        child: AppContentWidth(
          maxWidth: AppWidths.wide,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.screen, 28, AppSpacing.screen, AppSpacing.xl),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(strings.createInMushukistan,
                              style: theme.textTheme.displaySmall),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          strings.chooseShareType,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  const _HeaderStickers(),
                ],
              ),
              const SizedBox(height: 20),
              LayoutBuilder(builder: (context, constraints) {
                if (constraints.maxWidth < AppWidths.readable - AppSpacing.xl) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0) const SizedBox(height: _rowGap),
                        rows[i],
                      ],
                    ],
                  );
                }
                // Wide windows: the same rows, two in a line.
                return Column(children: [
                  for (var row = 0; row < 2; row++) ...[
                    if (row > 0) const SizedBox(height: _rowGap),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: rows[row * 2]),
                          const SizedBox(width: _rowGap),
                          Expanded(child: rows[row * 2 + 1]),
                        ],
                      ),
                    ),
                  ],
                ]);
              }),
              if (drafts.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xl),
                Semantics(
                  header: true,
                  child: Text(strings.continueDraft,
                      style: theme.textTheme.titleMedium),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final draft in drafts) draft,
                Divider(height: 1, color: scheme.outlineVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

const _rowGap = 12.0;

/// The hairline around a status tile: its solid colour over its tint.
Color _hairline(StatusTone tone) =>
    Color.alphaBlend(tone.solid.withValues(alpha: 0.28), tone.tint);

/// The three header stickers («Соседи»): paw, speech bubble and fish, in a
/// column of their own beside the heading, so they never cover text at any
/// font size.
class _HeaderStickers extends StatelessWidget {
  const _HeaderStickers();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 72,
        height: 112,
        child: Stack(
          children: [
            Positioned(
              left: 4,
              top: 0,
              child: Sticker(StickerKind.paw, size: 40, angle: -8),
            ),
            Positioned(
              right: 0,
              top: 38,
              child: Sticker(StickerKind.bubble, size: 34, angle: 6),
            ),
            Positioned(
              left: 8,
              top: 72,
              child: Sticker(StickerKind.fish, size: 36, angle: -4),
            ),
          ],
        ),
      );
}

/// One post type of the chooser («Соседи»): a radius 22 tile on its tint with
/// a hairline, a 54 px icon tile in the status colour, the title (Nunito), a
/// hint and a chevron. The colour always comes with the title and the icon.
class _CreateTypeRow extends StatelessWidget {
  const _CreateTypeRow({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.background,
    required this.border,
    required this.tileColor,
    required this.iconColor,
    required this.descriptionColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final Color background;
  final Color border;
  final Color tileColor;
  final Color iconColor;
  final Color descriptionColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: title,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.mattedCard),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 98),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: tileColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(icon, size: 26, color: iconColor),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            height: 1.2,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          description,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            height: 1.4,
                            color: descriptionColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One unfinished draft as a hairline row: its label, Continue and Delete.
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(Icons.edit_note_outlined, color: scheme.onSurface),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ]),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                TextButton.icon(
                  style: AppButtonStyles.small(context),
                  onPressed: () async {
                    final shouldDelete = await _confirmDeleteDraft(
                        context, strings, deleteMessage);
                    if (!shouldDelete) return;
                    onDelete();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(strings.draftDeleted)),
                      );
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 20),
                  label: Text(strings.deleteDraft),
                ),
                FilledButton.tonal(
                  style: AppButtonStyles.small(context),
                  onPressed: onContinue,
                  child: Text(strings.continueAction),
                ),
              ],
            ),
          ],
        ),
      ),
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
