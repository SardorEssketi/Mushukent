import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../auth/application/auth_controller.dart';
import '../../application/blocking.dart';
import '../../application/friends.dart';
import '../widgets/friend_action_button.dart';
import '../widgets/profile_components.dart';
import '../widgets/profile_publications.dart';
import 'user_activity_screen.dart';
import '../../../../core/navigation/detail_page_scope.dart';

class PublicProfileBundle {
  const PublicProfileBundle({
    required this.profile,
    required this.activityAvailable,
  });

  final UserPublicData profile;

  /// False when the user hides their posts and comments from others
  /// (`allow_public_activity_view`): no post list is requested then.
  final bool activityAvailable;
}

final publicProfileProvider =
    FutureProvider.autoDispose.family<PublicProfileBundle, String>(
  (ref, userId) async {
    ref.watch(postMutationRevisionProvider);
    ref.watch(friendshipRevisionProvider);
    // The signed-in viewer gets their own block state with the profile.
    ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final profile =
        await ref.watch(mushukistanApiProvider).getPublicProfile(userId);
    return PublicProfileBundle(
      profile: profile,
      activityAvailable: profile.allowPublicActivityView,
    );
  },
);

/// The list behind the first tab of the grid: the screen reads its answer too,
/// because the server can still refuse it as private.
UserPostsQuery _firstTabQuery(String userId) =>
    (userId: userId, kind: 'observation');

enum _PublicProfileAction { report, block }

class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen({super.key, required this.userId});

  final String userId;

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  bool _isBlocking = false;
  bool? _blockedOverride;

  /// The friend state after a tap, before the profile is loaded again: shown
  /// at once and rolled back if the server refuses. It belongs to one loaded
  /// profile; a newer load replaces it.
  UserPublicData? _friendStateFor;
  FriendshipStatus? _friendStatus;
  int _friendCount = 0;
  bool _friendBusy = false;

  ({FriendshipStatus? status, int count}) _friendView(UserPublicData profile) =>
      identical(_friendStateFor, profile)
          ? (status: _friendStatus, count: _friendCount)
          : (status: profile.friendshipStatus, count: profile.friendCount);

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(publicProfileProvider(widget.userId));
    final strings = ref.watch(appStringsProvider);
    final profile = profileAsync.valueOrNull?.profile;
    final blocked = _blockedOverride ?? profile?.isBlockedByViewer ?? false;

    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(strings.profile),
        actions: [
          if (profile != null)
            PopupMenuButton<_PublicProfileAction>(
              tooltip: strings.profileActions,
              onSelected: (action) {
                if (action == _PublicProfileAction.report) {
                  context.push(Uri(
                    path: '/report',
                    queryParameters: {
                      'type': 'user',
                      'id': profile.id,
                      'label': profile.name ?? strings.unnamedUser,
                    },
                  ).toString());
                } else {
                  _toggleBlock(profile.id, blocked, strings);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _PublicProfileAction.report,
                  child: Text(strings.report),
                ),
                PopupMenuItem(
                  value: _PublicProfileAction.block,
                  enabled: !_isBlocking,
                  child:
                      Text(blocked ? strings.unblockUser : strings.blockUser),
                ),
              ],
            ),
        ],
      ),
      body: profileAsync.when(
        skipLoadingOnRefresh: true,
        data: (result) {
          final profile = result.profile;
          // A user the viewer blocked: their content is hidden by the server, so the page
          // says so and offers Unblock instead of an empty list under their counters (E2E-12).
          final listable = result.activityAvailable && !blocked;
          // The server has the last word on privacy: a refused list
          // (ACTIVITY_PRIVATE) hides the grid like the profile flag does.
          final refused = listable &&
              switch (ref.watch(userPostsProvider(_firstTabQuery(profile.id)))) {
                AsyncError(:final error) =>
                  error is MushukistanApiException &&
                      error.code == 'ACTIVITY_PRIVATE',
                _ => false,
              };
          final activityAvailable = listable && !refused;
          final friend = _friendView(profile);
          final viewerId = ref.watch(currentUserProvider)?.id;
          final signedIn = ref.watch(
            authControllerProvider.select((state) => state.isAuthenticated),
          );
          // No button on the own profile or for a blocked user; a guest gets
          // the add button, which asks them to sign in.
          final friendButton = viewerId == profile.id || blocked
              ? null
              : !signedIn
                  ? FriendActionButton(
                      status: FriendshipStatus.none,
                      strings: strings,
                      busy: false,
                      onAdd: () => requestAuthentication(context,
                          reason: AuthGateReason.friend),
                      onCancelRequest: () {},
                      onAccept: () {},
                      onDecline: () {},
                      onRemove: () {},
                    )
                  : friend.status == null
                      ? null
                      : FriendActionButton(
                          status: friend.status!,
                          strings: strings,
                          busy: _friendBusy,
                          onAdd: () => _sendFriendRequest(profile, strings),
                          onCancelRequest: () =>
                              _cancelFriendRequest(profile, strings),
                          onAccept: () => _acceptFriendRequest(profile, strings),
                          onDecline: () =>
                              _declineFriendRequest(profile, strings),
                          onRemove: () => _removeFriend(profile, strings),
                        );
          final summaryCard = ProfileSummaryCard(
            name: profile.name ?? strings.unnamedUser,
            strings: strings,
            avatarUrl: profile.avatarUrl,
            bio: profile.bio,
            observationCount: profile.observationCount,
            likesReceived: profile.totalLikesReceived,
            commentCount: profile.commentCount,
            onObservationsTap: activityAvailable
                ? () => context.push('/users/${profile.id}/observations')
                : null,
            onCommentsTap: activityAvailable
                ? () => context.push('/users/${profile.id}/comments')
                : null,
            friendCount: friend.count,
          );
          // The same oat board as the own profile, without stickers.
          final summary = ProfileHeaderBoard(
            child: friendButton == null
                ? summaryCard
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summaryCard,
                      const SizedBox(height: AppSpacing.md),
                      friendButton,
                    ],
                  ),
          );
          Widget notice(IconData icon, String text, {Widget? action}) =>
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(icon,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: Text(text)),
                    ]),
                    if (action != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: action,
                      ),
                    ],
                  ],
                ),
              );
          final hiddenNotice = blocked
              ? notice(
                  Icons.block_outlined,
                  strings.blockedProfileNotice,
                  action: OutlinedButton(
                    style: AppButtonStyles.small(context),
                    onPressed: _isBlocking
                        ? null
                        : () => _toggleBlock(profile.id, true, strings),
                    child: Text(strings.unblockUser),
                  ),
                )
              : notice(
                  Icons.visibility_off_outlined, strings.noActivityVisible);
          // The same tabbed photo grid as on the own profile (design B),
          // with the types that are public per author. Each tab loads when
          // first opened; a tile opens the post, "See all" the full list.
          final publications = ProfilePublicationTabs(
            key: ValueKey('public-profile-publications-${profile.id}'),
            userId: profile.id,
            types: ProfilePublicationType.public,
            seeAllLocation: (_) => '/users/${profile.id}/observations',
          );
          const side = EdgeInsets.symmetric(horizontal: AppSpacing.screen);
          return AppContentWidth(
            maxWidth: AppWidths.wide,
            child: LayoutBuilder(builder: (context, constraints) {
              final wide = constraints.maxWidth >= AppWidths.readable;
              if (wide) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Padding(padding: side, child: summary),
                      ),
                      const SizedBox(width: AppSpacing.xl),
                      Expanded(
                        flex: 6,
                        // Only the grid scrolls; the summary and the
                        // notices keep their place.
                        child: activityAvailable
                            ? ListView(
                                padding: const EdgeInsets.only(
                                    bottom: AppSpacing.lg),
                                children: [publications],
                              )
                            : Padding(padding: side, child: hiddenNotice),
                      ),
                    ],
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.only(
                  top: AppSpacing.sm,
                  bottom: AppSpacing.xl,
                ),
                children: [
                  Padding(padding: side, child: summary),
                  const SizedBox(height: 18),
                  if (activityAvailable)
                    publications
                  else
                    Padding(padding: side, child: hiddenNotice),
                ],
              );
            }),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => AppStatePanel(
          icon:
              error is MushukistanApiException && error.code == 'USER_NOT_FOUND'
                  ? Icons.person_off_outlined
                  : Icons.error_outline,
          title: strings.profile,
          message:
              error is MushukistanApiException && error.code == 'USER_NOT_FOUND'
                  ? strings.profileNotFound
                  : strings.loadFailed(error,
                      otherwise: strings.couldNotLoadProfile),
          action:
              error is MushukistanApiException && error.code == 'USER_NOT_FOUND'
                  ? null
                  : FilledButton(
                      onPressed: () =>
                          ref.invalidate(publicProfileProvider(widget.userId)),
                      child: Text(strings.retry),
                    ),
        ),
      ),
    );
  }

  Future<void> _sendFriendRequest(
    UserPublicData profile,
    AppStrings strings,
  ) =>
      _changeFriendship(
        profile,
        strings,
        optimistic: FriendshipStatus.requestSent,
        countChange: 0,
        call: (api) => api.sendFriendRequest(profile.id),
      );

  Future<void> _cancelFriendRequest(
    UserPublicData profile,
    AppStrings strings,
  ) async {
    final confirmed = await confirmFriendChange(
      context,
      title: strings.cancelFriendRequestTitle,
      confirmLabel: strings.cancelFriendRequestConfirm,
      keepLabel: strings.keepAsIs,
    );
    if (!confirmed || !mounted) return;
    await _changeFriendship(
      profile,
      strings,
      optimistic: FriendshipStatus.none,
      countChange: 0,
      call: (api) async {
        await api.cancelFriendRequest(profile.id);
        return null;
      },
    );
  }

  Future<void> _acceptFriendRequest(
    UserPublicData profile,
    AppStrings strings,
  ) =>
      _changeFriendship(
        profile,
        strings,
        optimistic: FriendshipStatus.friends,
        countChange: 1,
        call: (api) => api.acceptFriendRequest(profile.id),
      );

  Future<void> _declineFriendRequest(
    UserPublicData profile,
    AppStrings strings,
  ) =>
      _changeFriendship(
        profile,
        strings,
        optimistic: FriendshipStatus.none,
        countChange: 0,
        call: (api) => api.declineFriendRequest(profile.id),
        done: strings.friendRequestDeclined,
      );

  Future<void> _removeFriend(UserPublicData profile, AppStrings strings) async {
    final confirmed = await confirmFriendChange(
      context,
      title: strings.removeFriendTitle,
      message: strings.removeFriendMessage,
      confirmLabel: strings.removeFriend,
      keepLabel: strings.keepAsIs,
    );
    if (!confirmed || !mounted) return;
    await _changeFriendship(
      profile,
      strings,
      optimistic: FriendshipStatus.none,
      countChange: -1,
      call: (api) async {
        await api.removeFriend(profile.id);
        return null;
      },
      done: strings.friendRemoved,
    );
  }

  /// Shows [optimistic] at once, then the server's answer; a refusal puts
  /// the previous state back and says why.
  Future<void> _changeFriendship(
    UserPublicData profile,
    AppStrings strings, {
    required FriendshipStatus optimistic,
    required int countChange,
    required Future<FriendshipStateData?> Function(MushukistanApi api) call,
    String? done,
  }) async {
    if (_friendBusy) return;
    final before = _friendView(profile);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _friendBusy = true;
      _friendStateFor = profile;
      _friendStatus = optimistic;
      _friendCount = (before.count + countChange).clamp(0, 1 << 31);
    });
    try {
      final result = await call(ref.read(mushukistanApiProvider));
      if (!mounted) return;
      if (result != null) {
        setState(() {
          _friendStatus = result.status;
          _friendCount = result.friendCount;
        });
      }
      final becameFriends = before.status != FriendshipStatus.friends &&
          result?.status == FriendshipStatus.friends;
      refreshAfterFriendChange(ref);
      final message = becameFriends ? strings.nowFriends : done;
      if (message != null) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _friendStatus = before.status;
        _friendCount = before.count;
      });
      if (error is MushukistanApiException &&
          error.code == 'USER_NOT_FOUND') {
        // Gone or blocked meanwhile: load the page again.
        ref.invalidate(publicProfileProvider(widget.userId));
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error is MushukistanApiException &&
                    error.code == 'FRIEND_REQUEST_RATE_LIMITED'
                ? strings.friendRequestLimit
                : strings.couldNotUpdateFriendship,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _friendBusy = false);
    }
  }

  Future<void> _toggleBlock(
    String profileId,
    bool currentlyBlocked,
    AppStrings strings,
  ) async {
    if (_isBlocking) return;
    if (!ref.read(authControllerProvider).isAuthenticated) {
      requestAuthentication(context, reason: AuthGateReason.block);
      return;
    }
    if (!currentlyBlocked) {
      final confirmed = await _confirmBlock(context, strings);
      if (!confirmed || !mounted || _isBlocking) return;
    }
    setState(() => _isBlocking = true);
    try {
      final api = ref.read(mushukistanApiProvider);
      if (currentlyBlocked) {
        await api.unblockUser(profileId);
      } else {
        await api.blockUser(profileId);
      }
      if (!mounted) return;
      setState(() => _blockedOverride = !currentlyBlocked);
      // Everything loaded under the old relationship is stale now.
      refreshAfterBlockChange(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            currentlyBlocked ? strings.userUnblocked : strings.userBlocked,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotUpdateBlock)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBlocking = false);
    }
  }
}

Future<bool> _confirmBlock(BuildContext context, AppStrings strings) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.blockUserTitle),
      content: Text(strings.blockUserMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(strings.block),
        ),
      ],
    ),
  );
  return result ?? false;
}
