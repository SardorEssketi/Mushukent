import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../application/blocking.dart';
import '../widgets/profile_components.dart';
import '../../../../core/navigation/detail_page_scope.dart';

class PublicProfileBundle {
  const PublicProfileBundle({
    required this.profile,
    required this.posts,
    required this.activityAvailable,
  });

  final UserPublicData profile;
  final ApiPage<PostSummary> posts;
  final bool activityAvailable;
}

final publicProfileProvider =
    FutureProvider.autoDispose.family<PublicProfileBundle, String>(
  (ref, userId) async {
    ref.watch(postMutationRevisionProvider);
    final signedIn = ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final api = ref.watch(mushukistanApiProvider);
    final profile = await api.getPublicProfile(userId);
    if (!profile.allowPublicActivityView) {
      return PublicProfileBundle(
        profile: profile,
        posts: const ApiPage<PostSummary>(items: [], limit: 4),
        activityAvailable: false,
      );
    }
    try {
      final posts = await api.listPublicProfilePosts(
        userId,
        limit: 4,
        includeViewerContext: signedIn,
      );
      return PublicProfileBundle(
        profile: profile,
        posts: posts,
        activityAvailable: true,
      );
    } on MushukistanApiException catch (error) {
      if (error.code != 'ACTIVITY_PRIVATE') rethrow;
      return PublicProfileBundle(
        profile: profile,
        posts: const ApiPage<PostSummary>(items: [], limit: 4),
        activityAvailable: false,
      );
    }
  },
);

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
          final activityAvailable = result.activityAvailable && !blocked;
          final summary = ProfileSummaryCard(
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
          );
          final recentHeading = ProfileSectionHeading(
            title: strings.recentObservations,
            action: activityAvailable && result.posts.items.isNotEmpty
                ? TextButton(
                    onPressed: () =>
                        context.push('/users/${profile.id}/observations'),
                    child: Text(strings.seeAll),
                  )
                : null,
          );
          final recentContent = blocked
              ? AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.block_outlined,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: Text(strings.blockedProfileNotice)),
                      ]),
                      const SizedBox(height: AppSpacing.md),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: OutlinedButton(
                          onPressed: _isBlocking
                              ? null
                              : () => _toggleBlock(profile.id, true, strings),
                          child: Text(strings.unblockUser),
                        ),
                      ),
                    ],
                  ),
                )
              : !activityAvailable
                  ? AppCard(
                      child: Row(children: [
                        Icon(Icons.visibility_off_outlined,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: Text(strings.noActivityVisible)),
                      ]),
                    )
                  : result.posts.items.isEmpty
                      ? AppCard(
                          child: Row(children: [
                            Icon(Icons.pets_outlined,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(child: Text(strings.noObservationsYet)),
                          ]),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                          itemCount: result.posts.items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (context, index) {
                            final post = result.posts.items[index];
                            return FeedPostCard(
                              key: ValueKey(post.id),
                              post: post,
                              onTap: () => context.push('/posts/${post.id}'),
                            );
                          },
                        );
          final recent = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              recentHeading,
              // Only the scrolling list fills the height; the empty and private
              // states keep their natural size instead of stretching.
              if (!activityAvailable || result.posts.items.isEmpty)
                recentContent
              else
                Expanded(child: recentContent),
            ],
          );
          return AppContentWidth(
            maxWidth: AppWidths.wide,
            child: LayoutBuilder(builder: (context, constraints) {
              final wide = constraints.maxWidth >= AppWidths.readable;
              if (wide) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: summary),
                      const SizedBox(width: AppSpacing.xl),
                      Expanded(flex: 6, child: recent),
                    ],
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  summary,
                  const SizedBox(height: AppSpacing.xl),
                  recentHeading,
                  if (!activityAvailable || result.posts.items.isEmpty)
                    recentContent
                  else
                    ...result.posts.items.expand((post) => [
                          FeedPostCard(
                            key: ValueKey(post.id),
                            post: post,
                            onTap: () => context.push('/posts/${post.id}'),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ]),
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
