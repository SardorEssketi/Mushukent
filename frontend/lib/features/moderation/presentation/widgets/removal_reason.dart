import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/language_controller.dart';

/// Why a moderator removed a publication (QA P9). The owner sees the localized category; the
/// categories are the ones of the report form, with the same labels.
enum RemovalReason {
  childSafety('child_safety'),
  inappropriate('inappropriate'),
  harassment('harassment'),
  spam('spam'),
  other('other');

  const RemovalReason(this.code);

  /// The value the API stores (`removal_reason`).
  final String code;

  static RemovalReason? fromCode(String? code) {
    for (final reason in values) {
      if (reason.code == code) return reason;
    }
    return null;
  }

  String label(AppStrings strings) => switch (this) {
        childSafety => strings.childSafetyReportReason,
        inappropriate => strings.inappropriateContentReportReason,
        harassment => strings.harassmentReportReason,
        spam => strings.spamReportReason,
        other => strings.otherReportReason,
      };

  /// The category of a report's reason text when it is one of the report form's choices, in
  /// any language; a free-text reason gives [other]; no reason gives null.
  static RemovalReason? fromReportReason(String? text) {
    final reason = text?.trim() ?? '';
    if (reason.isEmpty) return null;
    for (final language in AppLanguage.values) {
      final strings = AppStrings.forLanguage(language);
      for (final candidate in values) {
        if (candidate.label(strings) == reason) return candidate;
      }
    }
    return other;
  }
}

/// The answer of [confirmRemoval]: the owner's own deletion has no reason.
class RemovalChoice {
  const RemovalChoice(this.reason);

  final RemovalReason? reason;
}

/// Confirms a deletion. For a moderator removing someone else's publication it also asks for
/// the reason the owner will see, and Delete stays disabled until one is chosen. Null when the
/// user cancels.
Future<RemovalChoice?> confirmRemoval(
  BuildContext context, {
  required bool asModerator,
  required String title,
  required String message,
  required String cancelLabel,
  required String deleteLabel,
  RemovalReason? initialReason,
}) {
  return showDialog<RemovalChoice>(
    context: context,
    builder: (_) => _RemovalDialog(
      asModerator: asModerator,
      title: title,
      message: message,
      cancelLabel: cancelLabel,
      deleteLabel: deleteLabel,
      initialReason: initialReason,
    ),
  );
}

class _RemovalDialog extends ConsumerStatefulWidget {
  const _RemovalDialog({
    required this.asModerator,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.deleteLabel,
    this.initialReason,
  });

  final bool asModerator;
  final String title;
  final String message;
  final String cancelLabel;
  final String deleteLabel;
  final RemovalReason? initialReason;

  @override
  ConsumerState<_RemovalDialog> createState() => _RemovalDialogState();
}

class _RemovalDialogState extends ConsumerState<_RemovalDialog> {
  late RemovalReason? _reason = widget.initialReason;

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final canDelete = !widget.asModerator || _reason != null;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          if (widget.asModerator) ...[
            const SizedBox(height: 16),
            Text(strings.removalReasonTitle,
                style: Theme.of(context).textTheme.titleSmall),
            Text(
              strings.removalReasonHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            RadioGroup<RemovalReason>(
              groupValue: _reason,
              onChanged: (value) => setState(() => _reason = value),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final reason in RemovalReason.values)
                    RadioListTile<RemovalReason>(
                      key: ValueKey('removal-reason-${reason.code}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: reason,
                      title: Text(reason.label(strings)),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: canDelete
              ? () => Navigator.of(context)
                  .pop(RemovalChoice(widget.asModerator ? _reason : null))
              : null,
          child: Text(widget.deleteLabel),
        ),
      ],
    );
  }
}
