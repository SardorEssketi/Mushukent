import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/mushukistan_api.dart';

/// The viewer's latest like state of cat posts, by post id, so the Feed and a post page show the
/// same heart and count without reloading (APP-07). Cleared when the account changes.
final postLikeOverridesProvider = StateProvider<Map<String, LikeData>>(
  (ref) => const {},
);

/// The same for lost-pet posts, adoption posts, Forum topics and comments (Forum replies
/// included), keyed by [likeOverrideKey]: a card, its page and its list stay in step.
final likeOverridesProvider = StateProvider<Map<String, LikeData>>(
  (ref) => const {},
);

/// The store that holds [target]'s like state.
StateProvider<Map<String, LikeData>> likeOverridesFor(LikeTarget target) =>
    target == LikeTarget.post ? postLikeOverridesProvider : likeOverridesProvider;

/// The key of an item in [likeOverridesFor]: the post id for cat posts (unchanged), else
/// `target:id`.
String likeOverrideKey(LikeTarget target, String id) =>
    target == LikeTarget.post ? id : '${target.name}:$id';

void setPostLikeOverride(
  WidgetRef ref,
  String postId, {
  required bool liked,
  required int likeCount,
}) {
  ref.read(postLikeOverridesProvider.notifier).state = {
    ...ref.read(postLikeOverridesProvider),
    postId: LikeData(liked: liked, likeCount: likeCount),
  };
}
