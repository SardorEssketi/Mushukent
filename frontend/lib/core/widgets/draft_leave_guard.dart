import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../localization/app_strings.dart';

/// Back on a create form that has content asks what to do with the draft (QA P4): keep it (the
/// form opens with it next time), delete it, or stay. Without content, or while publishing, Back
/// works as usual.
class DraftLeaveGuard extends ConsumerWidget {
  const DraftLeaveGuard({
    super.key,
    required this.hasDraft,
    required this.onDiscard,
    required this.keptMessage,
    required this.child,
  });

  /// True when the form holds something the user typed or picked.
  final bool hasDraft;

  /// Clears the draft; called before the form closes.
  final VoidCallback onDiscard;

  /// Where the kept draft can be found again.
  final String keptMessage;

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopScope<Object?>(
      canPop: !hasDraft,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final strings = ref.read(appStringsProvider);
        final choice = await showDialog<_DraftChoice>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(strings.keepDraftTitle),
            content: Text(keptMessage),
            actions: [
              TextButton(
                key: const ValueKey('draft-leave-delete'),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_DraftChoice.discard),
                child: Text(strings.deleteDraft),
              ),
              FilledButton(
                key: const ValueKey('draft-leave-keep'),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_DraftChoice.keep),
                child: Text(strings.keepDraft),
              ),
            ],
          ),
        );
        if (choice == null || !context.mounted) return;
        if (choice == _DraftChoice.discard) onDiscard();
        Navigator.of(context).pop();
      },
      child: child,
    );
  }
}

enum _DraftChoice { keep, discard }
