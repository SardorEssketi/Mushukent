import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/mushukistan_api.dart';
import '../../notifications/data/notification_api.dart';

/// The signed-in user's friends, newest first (docs/FRIENDS.md). Private to
/// them: no endpoint lists another user's friends.
final myFriendsProvider =
    FutureProvider.autoDispose<ApiPage<FriendData>>((ref) {
  return ref.watch(mushukistanApiProvider).listFriends();
});

/// Friend requests other people sent to the signed-in user.
final incomingFriendRequestsProvider =
    FutureProvider.autoDispose<ApiPage<FriendRequestData>>((ref) {
  return ref.watch(mushukistanApiProvider).listFriendRequests();
});

/// Bumped after every friend change so the profiles, the own friend count
/// and the Friends feed reload.
final friendshipRevisionProvider = StateProvider<int>((ref) => 0);

/// Refreshes what a friend change affects: the friend lists, the counts on
/// the profiles and the Friends feed. The unread badge too, because a
/// withdrawn request takes its notification with it.
void refreshAfterFriendChange(WidgetRef ref) {
  ref.read(friendshipRevisionProvider.notifier).state++;
  ref.invalidate(myFriendsProvider);
  ref.invalidate(incomingFriendRequestsProvider);
  ref.invalidate(unreadNotificationCountProvider);
}
