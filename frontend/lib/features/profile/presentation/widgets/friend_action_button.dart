import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';

/// The friend button on another user's profile (docs/FRIENDS.md).
///
/// It only draws [status]: the screen owns the requests, the optimistic
/// change and its rollback. A guest sees «Добавить в друзья», which opens
/// the sign-in gate ([onAdd] decides).
class FriendActionButton extends StatelessWidget {
  const FriendActionButton({
    super.key,
    required this.status,
    required this.strings,
    required this.busy,
    required this.onAdd,
    required this.onCancelRequest,
    required this.onAccept,
    required this.onDecline,
    required this.onRemove,
  });

  final FriendshipStatus status;
  final AppStrings strings;

  /// A request is in flight: taps are ignored until it settles.
  final bool busy;
  final VoidCallback onAdd;
  final VoidCallback onCancelRequest;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    VoidCallback? guarded(VoidCallback action) => busy ? null : action;
    final style = AppButtonStyles.small(context);
    final Widget child = switch (status) {
      FriendshipStatus.none => FilledButton.icon(
          key: const ValueKey('friend-button-add'),
          style: style,
          onPressed: guarded(onAdd),
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: Text(strings.addFriend),
        ),
      FriendshipStatus.requestSent => OutlinedButton.icon(
          key: const ValueKey('friend-button-sent'),
          style: style,
          onPressed: guarded(onCancelRequest),
          icon: const Icon(Icons.schedule_outlined, size: 18),
          label: Text(strings.friendRequestSent),
        ),
      FriendshipStatus.requestReceived => Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FilledButton.icon(
              key: const ValueKey('friend-button-accept'),
              style: style,
              onPressed: guarded(onAccept),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: Text(strings.acceptFriendRequest),
            ),
            OutlinedButton(
              key: const ValueKey('friend-button-decline'),
              style: style,
              onPressed: guarded(onDecline),
              child: Text(strings.declineFriendRequest),
            ),
          ],
        ),
      FriendshipStatus.friends => OutlinedButton.icon(
          key: const ValueKey('friend-button-friends'),
          style: style,
          onPressed: guarded(onRemove),
          icon: const Icon(Icons.how_to_reg_outlined, size: 18),
          label: Text(strings.inFriends),
        ),
    };
    return Align(alignment: AlignmentDirectional.centerStart, child: child);
  }
}

/// Asks before a request is withdrawn or a friend removed. True to go on.
Future<bool> confirmFriendChange(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  required String keepLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(keepLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
