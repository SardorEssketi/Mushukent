import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/pending_intent.dart';
import '../../../core/network/api_error.dart';
import '../../../core/network/mushukistan_api.dart';
import '../../leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../likes/application/like_state.dart';
import '../../profile/presentation/screens/profile_screen.dart';

/// A like a guest asked for before signing in (PLAN_BATCH3B 0.4, §8). In memory only.
class PendingLike {
  const PendingLike({
    this.target = LikeTarget.post,
    required this.postId,
    required this.likeCount,
    required this.requestedAt,
  });

  /// What is liked: a cat post, lost-pet or adoption post, Forum topic or comment.
  final LikeTarget target;

  /// The id of the liked item (a post id for [LikeTarget.post]).
  final String postId;

  /// The count the guest saw, used when the server says the item was already liked.
  final int likeCount;
  final DateTime requestedAt;
}

final pendingLikeProvider = StateProvider<PendingLike?>((ref) => null);

/// Remembers the like a guest tapped, for after the sign-in it opens.
void rememberPendingLike(
  WidgetRef ref,
  String id,
  int likeCount, {
  LikeTarget target = LikeTarget.post,
}) {
  ref.read(pendingLikeProvider.notifier).state = PendingLike(
    target: target,
    postId: id,
    likeCount: likeCount,
    requestedAt: ref.read(pendingIntentClockProvider)(),
  );
}

/// Applies a remembered like once the guest has signed in, and says so. An "already liked" answer
/// counts as done. Nothing is shown when there is no fresh like or it fails (the heart stays
/// empty and can be tapped again).
Future<void> replayPendingLike(
  Ref ref, {
  required void Function() onLiked,
}) async {
  final pending = ref.read(pendingLikeProvider);
  if (pending == null) return;
  ref.read(pendingLikeProvider.notifier).state = null;
  final now = ref.read(pendingIntentClockProvider)();
  if (now.difference(pending.requestedAt) > pendingIntentLifetime) return;
  LikeData result;
  try {
    result = await ref
        .read(mushukistanApiProvider)
        .likeTarget(pending.target, pending.postId);
  } on MushukistanApiException catch (error) {
    if (error.code != 'ALREADY_LIKED') return;
    result = LikeData(liked: true, likeCount: pending.likeCount);
  } catch (_) {
    return;
  }
  final store = likeOverridesFor(pending.target);
  ref.read(store.notifier).state = {
    ...ref.read(store),
    likeOverrideKey(pending.target, pending.postId): result,
  };
  if (pending.target == LikeTarget.post) {
    ref.invalidate(profileMeProvider);
    ref.invalidate(leaderboardProvider);
  }
  onLiked();
}
