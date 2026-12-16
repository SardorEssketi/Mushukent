import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/network/api_error.dart';
import '../../../core/network/mushukistan_api.dart';
import '../../../core/routing/auth_navigation.dart';
import '../../auth/application/auth_controller.dart';
import '../../feed/application/pending_like.dart';
import '../../feed/presentation/widgets/feed_card_parts.dart';
import '../../leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../profile/presentation/screens/profile_screen.dart';
import '../application/like_state.dart';

/// What a like control shows: the heart state, the count, the tap and the pop token
/// (raised each time the viewer likes the item here, see `FeedLikePop`).
class LikeViewState {
  const LikeViewState({
    required this.liked,
    required this.count,
    required this.onPressed,
    required this.popToken,
  });

  final bool liked;
  final int count;
  final VoidCallback onPressed;
  final int popToken;
}

/// The like behaviour of every item: guests go through the sign-in gate (the like is applied
/// after it), signed-in viewers see the change at once, the server's answer then sets the count,
/// "already liked" counts as success, and any other failure puts the heart back and says so.
/// The state is shared per item ([likeOverridesFor]), so a card and its page agree. [builder]
/// draws the control.
class LikeToggle extends ConsumerStatefulWidget {
  const LikeToggle({
    super.key,
    required this.target,
    required this.id,
    required this.liked,
    required this.likeCount,
    required this.builder,
  });

  final LikeTarget target;
  final String id;

  /// The server's state of the item as loaded; a shared override wins over it.
  final bool liked;
  final int likeCount;
  final Widget Function(BuildContext context, LikeViewState state) builder;

  @override
  ConsumerState<LikeToggle> createState() => _LikeToggleState();
}

class _LikeToggleState extends ConsumerState<LikeToggle> {
  bool _submitting = false;
  int _pops = 0;

  String get _key => likeOverrideKey(widget.target, widget.id);

  LikeData _current() {
    return ref.read(likeOverridesFor(widget.target))[_key] ??
        LikeData(liked: widget.liked, likeCount: widget.likeCount);
  }

  Future<void> _toggle() async {
    if (_submitting) return;
    final current = _current();
    if (!ref.read(authControllerProvider).isAuthenticated) {
      // Applied after sign-in; the page under the gate stays where it is (PLAN_BATCH3B 0.4).
      rememberPendingLike(ref, widget.id, current.likeCount,
          target: widget.target);
      requestAuthentication(context, reason: AuthGateReason.like);
      return;
    }
    // Read before awaiting: the request finishes even if this control scrolls away.
    final store = ref.read(likeOverridesFor(widget.target).notifier);
    final api = ref.read(mushukistanApiProvider);
    final strings = ref.read(appStringsProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final key = _key;
    void publish(bool liked, int count) {
      store.state = {
        ...store.state,
        key: LikeData(liked: liked, likeCount: count),
      };
    }

    final wasLiked = current.liked;
    final oldCount = current.likeCount;
    final newCount = (oldCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30);
    setState(() {
      _submitting = true;
      if (!wasLiked) _pops++;
    });
    publish(!wasLiked, newCount);
    try {
      if (wasLiked) {
        await api.unlikeTarget(widget.target, widget.id);
      } else {
        final result = await api.likeTarget(widget.target, widget.id);
        publish(result.liked, result.likeCount);
      }
      if (widget.target == LikeTarget.post && mounted) {
        // Only cat-post likes count on the profile and the Leaderboard.
        ref.invalidate(profileMeProvider);
        ref.invalidate(leaderboardProvider);
      }
    } on MushukistanApiException catch (error) {
      if (!wasLiked && error.code == 'ALREADY_LIKED') {
        publish(true, newCount);
      } else {
        publish(wasLiked, oldCount);
        messenger?.showSnackBar(SnackBar(content: Text(strings.apiError(error))));
      }
    } catch (_) {
      publish(wasLiked, oldCount);
      messenger?.showSnackBar(SnackBar(content: Text(strings.likeFailed)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final override = ref.watch(
      likeOverridesFor(widget.target).select((state) => state[_key]),
    );
    return widget.builder(
      context,
      LikeViewState(
        liked: override?.liked ?? widget.liked,
        count: override?.likeCount ?? widget.likeCount,
        onPressed: _toggle,
        popToken: _pops,
      ),
    );
  }
}

/// The heart and count of any item, drawn like the cat-post card's like ([FeedCountAction]):
/// lost-pet and adoption cards, Forum topics, comments and Forum replies ([dense]).
class LikeAction extends ConsumerWidget {
  const LikeAction({
    super.key,
    required this.target,
    required this.id,
    required this.liked,
    required this.likeCount,
    this.dense = false,
  });

  final LikeTarget target;
  final String id;
  final bool liked;
  final int likeCount;

  /// The smaller variant for comments and list rows.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return LikeToggle(
      target: target,
      id: id,
      liked: liked,
      likeCount: likeCount,
      builder: (context, like) => FeedCountAction(
        tooltip: like.liked ? strings.unlike : strings.like,
        icon: like.liked ? Icons.favorite : Icons.favorite_outline,
        count: like.count,
        active: like.liked,
        toggled: like.liked,
        popToken: like.popToken,
        onPressed: like.onPressed,
        dense: dense,
      ),
    );
  }
}
