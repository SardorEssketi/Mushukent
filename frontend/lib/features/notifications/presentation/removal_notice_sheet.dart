import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/legal/community_guidelines_link.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../moderation/presentation/widgets/removal_reason.dart';
import '../data/notification_api.dart';
import 'notification_strings.dart';

/// "A moderator removed your …" (QA P9, PLAN_BATCH3B 0.2): what was removed, why, and the
/// rules. The moderator is never named.
Future<void> showRemovalNoticeSheet(
    BuildContext context, NotificationEntry entry) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _RemovalNoticeSheet(entry: entry),
  );
}

class _RemovalNoticeSheet extends ConsumerWidget {
  const _RemovalNoticeSheet({required this.entry});

  final NotificationEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = ref.watch(notificationStringsProvider);
    final strings = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final title = entry.targetTitle?.trim();
    final reason = RemovalReason.fromCode(entry.removalReason);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.screen, 0, AppSpacing.screen, AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(copy.forEntry(entry), style: theme.textTheme.titleLarge),
            if (title != null && title.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '«$title»',
                key: const ValueKey('removed-title'),
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text(
              copy.get('removed_body'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: AppColors.of(context).bodyText),
            ),
            if (reason != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                copy
                    .get('removed_reason')
                    .replaceAll('{reason}', reason.label(strings)),
                key: const ValueKey('removed-reason'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(copy.get('close')),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('removed-rules'),
                    icon: const Icon(Icons.gavel_outlined),
                    label: Text(copy.get('rules')),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      final opened = await openCommunityGuidelines(ref);
                      if (!opened) {
                        messenger?.showSnackBar(SnackBar(
                            content: Text(copy.get('rules_unavailable'))));
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
