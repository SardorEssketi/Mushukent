import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/mushukistan_api.dart';
import 'friends.dart';

/// Refreshes everything whose contents depend on the viewer's block list.
///
/// Blocking is enforced by the server, so after a block or unblock every list that was
/// loaded under the old relationship (feed, map, post/profile views, user activity) must be
/// reloaded: bumping [postMutationRevisionProvider] makes those providers refetch, and the
/// unread badge is refreshed because blocked senders' notifications are hidden. A block also
/// ends a friendship and pending friend requests (docs/BLOCKING.md).
void refreshAfterBlockChange(WidgetRef ref) {
  ref.read(postMutationRevisionProvider.notifier).state++;
  refreshAfterFriendChange(ref);
}
