import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/share/content_share.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/publication_unavailable.dart';
import '../../../comments/presentation/screens/comments_screen.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../application/post_view_recorder.dart';
import '../../application/saved_posts.dart';
import '../widgets/publication_detail_parts.dart';
import '../../../leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../profile/presentation/screens/user_activity_screen.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../moderation/presentation/widgets/removal_reason.dart';
import '../../../feed/application/pending_like.dart';

final postDetailProvider =
    FutureProvider.autoDispose.family<PostDetail, String>((ref, postId) async {
  ref.watch(postMutationRevisionProvider);
  final includeViewerContext = ref.watch(
    authControllerProvider.select((state) => state.isAuthenticated),
  );
  return ref.watch(mushukistanApiProvider).getPost(
        postId,
        includeViewerContext: includeViewerContext,
      );
});

class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen(
      {super.key, required this.postId, this.focusComments = false});

  final String postId;
  final bool focusComments;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  bool _submittingLike = false;
  bool? _likedOverride;
  int? _likeCountOverride;
  final GlobalKey _commentsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    ref.read(postViewRecorderProvider).record(
          PostViewCollection.observation,
          widget.postId,
        );
  }

  Future<void> _handlePostAction({
    required _PostAction action,
    required PostDetail post,
    required bool isOwner,
    required bool isModerator,
    required AppStrings strings,
  }) async {
    if (action == _PostAction.edit) {
      await context.push<bool>('/posts/${post.id}/edit');
      if (mounted) {
        ref.invalidate(postDetailProvider(widget.postId));
      }
      return;
    }
    if (action == _PostAction.history) {
      await context.push('/moderation/posts/${post.id}/history');
      return;
    }

    final deletingAsModerator = !isOwner && isModerator;
    final choice = await confirmRemoval(
      context,
      asModerator: deletingAsModerator,
      title: deletingAsModerator
          ? strings.removePostAsModerator
          : strings.deletePost,
      message: strings.deletePostMessage,
      cancelLabel: strings.cancel,
      deleteLabel: strings.delete,
    );
    if (choice == null || !mounted) {
      return;
    }
    try {
      if (deletingAsModerator) {
        await ref
            .read(mushukistanApiProvider)
            .deleteModerationPost(post.id, removalReason: choice.reason?.code);
      } else {
        await ref.read(mushukistanApiProvider).deleteObservation(post.id);
      }
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(feedPostsProvider);
      ref.invalidate(profileMeProvider);
      ref.invalidate(userPostsProvider);
      // Drop it from the Saved posts list too (it may be open underneath).
      ref.read(savedPostOverridesProvider.notifier).state = {
        ...ref.read(savedPostOverridesProvider),
        post.id: false,
      };
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        context.pop(true);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(strings.postDeleted)));
      }
    } on MushukistanApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).apiError(error))),
        );
      }
    }
  }

  Future<void> _toggleLike(PostDetail post) async {
    if (_submittingLike) {
      return;
    }
    if (!ref.read(authControllerProvider).isAuthenticated) {
      rememberPendingLike(ref, post.id, _likeCountOverride ?? post.likeCount);
      requestAuthentication(context, reason: AuthGateReason.like);
      return;
    }

    final isLiked = _likedOverride ?? post.isLikedByMe;
    final currentLikeCount = _likeCountOverride ?? post.likeCount;

    setState(() {
      _submittingLike = true;
    });

    try {
      if (isLiked) {
        await ref.read(mushukistanApiProvider).unlikePost(widget.postId);
        final nextCount = (currentLikeCount - 1).clamp(0, 1 << 30);
        setState(() {
          _likedOverride = false;
          _likeCountOverride = nextCount;
        });
        setPostLikeOverride(
          ref,
          widget.postId,
          liked: false,
          likeCount: nextCount,
        );
      } else {
        final result =
            await ref.read(mushukistanApiProvider).likePost(widget.postId);
        setState(() {
          _likedOverride = result.liked;
          _likeCountOverride = result.likeCount;
        });
        setPostLikeOverride(
          ref,
          widget.postId,
          liked: result.liked,
          likeCount: result.likeCount,
        );
      }

      // The page and [postLikeOverridesProvider] already hold the result, so neither this page
      // nor the Feed is reloaded (APP-07); only the counters that depend on likes are.
      ref.invalidate(profileMeProvider);
      ref.invalidate(leaderboardProvider);
    } on MushukistanApiException catch (error) {
      if (!isLiked && error.code == 'ALREADY_LIKED') {
        final nextCount = currentLikeCount + 1;
        setState(() {
          _likedOverride = true;
          _likeCountOverride = nextCount;
        });
        setPostLikeOverride(
          ref,
          widget.postId,
          liked: true,
          likeCount: nextCount,
        );
      } else {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).apiError(error))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _submittingLike = false;
        });
      }
    }
  }

  void _openComments() {
    final target = _commentsKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: AppMotion.of(target, const Duration(milliseconds: 300)),
      curve: AppMotion.curve,
      alignment: 0.04,
    );
  }

  void _report(PostDetail post) {
    context.push(
      Uri(
        path: '/report',
        queryParameters: {
          'type': 'post',
          'id': widget.postId,
          'label': post.cat.name ?? post.description ?? '',
        },
      ).toString(),
    );
  }

  List<PublicationMenuEntry<_PostAction>> _menuEntries({
    required AppStrings strings,
    required bool isOwner,
    required bool isModerator,
    required PostDetail post,
  }) {
    final canSave = canSavePost(post, ref.watch(currentUserProvider));
    return [
      if (post.isPublic)
        PublicationMenuEntry(
          value: _PostAction.copyLink,
          label: strings.copyLink,
          icon: Icons.link,
        ),
      if (canSave)
        isPostSaved(ref, post)
            ? PublicationMenuEntry(
                value: _PostAction.save,
                label: strings.removeFromSaved,
                icon: Icons.bookmark_remove_outlined,
              )
            : PublicationMenuEntry(
                value: _PostAction.save,
                label: strings.savePost,
                icon: Icons.bookmark_add_outlined,
              ),
      if (isOwner)
        PublicationMenuEntry(
          value: _PostAction.edit,
          label: strings.editObservation,
          icon: Icons.edit_outlined,
        ),
      if (isModerator)
        PublicationMenuEntry(
          value: _PostAction.history,
          label: strings.postHistory,
          icon: Icons.history,
        ),
      if (!isOwner)
        PublicationMenuEntry(
          value: _PostAction.report,
          label: strings.report,
          icon: Icons.flag_outlined,
        ),
      if (isOwner || isModerator)
        PublicationMenuEntry(
          value: _PostAction.delete,
          label: isOwner ? strings.deletePost : strings.removePostAsModerator,
          icon: Icons.delete_outline,
          destructive: true,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    // Back after a long time away: reload quietly. The post stays on screen meanwhile and a
    // comment being written lives in its own widget state, which a reload does not touch.
    listenForStaleResume(ref, () {
      ref.invalidate(postDetailProvider(widget.postId));
      ref.invalidate(commentsProvider(widget.postId));
    });
    final postAsync = ref.watch(postDetailProvider(widget.postId));
    final strings = ref.watch(appStringsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final loaded = postAsync.asData?.value;
    final loadedAuthorId = loaded?.author?.id;
    final isOwner = loadedAuthorId != null && loadedAuthorId == currentUser?.id;
    final isModerator = currentUser?.isModerator == true;
    final needsHelp = loaded?.kind == 'needs_help';
    // A needs-help post reads like the other status publications: on phones
    // the photo runs edge to edge and the actions float over it.
    final overPhoto = loaded != null &&
        needsHelp &&
        MediaQuery.sizeOf(context).width < kPublicationBleedWidth;
    final pageActions = <Widget>[
      // PLAN_BATCH3B 0.3: share a public cat post (needs-help posts too).
      if (loaded != null && loaded.isPublic)
        overPhoto
            ? PublicationShareCircle(
                target: ShareTarget.post,
                id: loaded.id,
                text: strings.sharePostText(loaded.cat.name),
              )
            : ShareContentButton(
                target: ShareTarget.post,
                id: loaded.id,
                text: strings.sharePostText(loaded.cat.name),
              ),
      if (loaded != null)
        PublicationActionsMenu<_PostAction>(
          tooltip: strings.postActions,
          overPhoto: overPhoto,
          entries: _menuEntries(
            strings: strings,
            isOwner: isOwner,
            isModerator: isModerator,
            post: loaded,
          ),
          onSelected: (action) {
            if (action == _PostAction.copyLink) {
              copyContentLink(context, ref,
                  target: ShareTarget.post, id: loaded.id);
              return;
            }
            if (action == _PostAction.save) {
              toggleSavedPost(context, ref, loaded);
              return;
            }
            if (action == _PostAction.report) {
              _report(loaded);
              return;
            }
            _handlePostAction(
              action: action,
              post: loaded,
              isOwner: isOwner,
              isModerator: isModerator,
              strings: strings,
            );
          },
        ),
    ];
    // An ordinary post carries its author in the header (design B).
    final authorHeader = loaded != null && !needsHelp;

    return Scaffold(
      appBar: overPhoto
          ? null
          : AppBar(
              leading: const DetailBackButton(),
              titleSpacing: authorHeader ? 0 : null,
              title: authorHeader
                  ? PublicationAuthorRow(
                      author: loaded.author,
                      createdAt: loaded.createdAt,
                      isEdited: loaded.isEdited,
                      strings: strings,
                      onAuthorTap: loadedAuthorId == null
                          ? null
                          : () => context.push('/users/$loadedAuthorId'),
                    )
                  : Text(needsHelp ? strings.needsHelp : strings.catObservation),
              actions: pageActions,
            ),
      body: SafeArea(
        bottom: false,
        child: _body(
          context,
          strings,
          postAsync,
          photoBar:
              overPhoto ? PublicationPhotoBar(actions: pageActions) : null,
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppStrings strings,
    AsyncValue<PostDetail> postAsync, {
    required Widget? photoBar,
  }) {
    // A failed reload keeps the post that is already shown instead of an error page.
    return postAsync.when(
      skipError: true,
      // Keep the page (and scroll position) while a mutation reloads it, as
      // the Lost Pet and Adoption details do. Showing the loading state here
      // unmounted the discussion and reset its loaded pages to page 1.
      skipLoadingOnReload: true,
      data: (post) {
        final likeOverride = ref.watch(postLikeOverridesProvider)[post.id];
        final isLiked =
            likeOverride?.liked ?? _likedOverride ?? post.isLikedByMe;
        final likeCount =
            likeOverride?.likeCount ?? _likeCountOverride ?? post.likeCount;
        final authorId = post.author?.id;
        final needsHelp = post.kind == 'needs_help';
        final catName = post.cat.name?.trim();
        final hasName = catName != null &&
            catName.isNotEmpty &&
            catName.toLowerCase() != strings.unnamedCat.toLowerCase() &&
            catName.toLowerCase() != 'unknown';
        final location = post.location;
        final description = post.description?.trim();
        final title = hasName
            ? catName
            : needsHelp
                ? strings.needsHelp
                : strings.catObservation;
        final engagement = PublicationEngagementBar(
          strings: strings,
          liked: isLiked,
          likeCount: likeCount,
          commentCount: post.commentCount,
          viewCount: liveViewCount(
            ref,
            PostViewCollection.observation,
            post.id,
            post.viewCount,
          ),
          onLike: _submittingLike ? null : () => _toggleLike(post),
          onComments: _openComments,
          trailing: location == null
              ? null
              : PublicationInlineLink(
                  label: strings.viewOnMap,
                  onTap: () => context.go(
                    '/map?lat=${location.latitude}&lon=${location.longitude}',
                  ),
                ),
        );
        return PublicationDetailLayout(
          commentsKey: _commentsKey,
          photoBar: photoBar,
          gallery: PublicationGallery(
            photoUrls: post.photoUrls,
            phoneAspectRatio: needsHelp ? 1 : 4 / 3,
          ),
          details: needsHelp
              ? [
                  PublicationStatusLine(
                    createdAt: post.createdAt,
                    badge: StatusBadge(
                      label: strings.needsHelp,
                      status: AppStatus.help,
                    ),
                  ),
                  const SizedBox(height: 10),
                  PublicationTitle(title: title, display: true),
                  if (description != null && description.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    PublicationCallout(
                      icon: Icons.volunteer_activism_outlined,
                      status: AppStatus.help,
                      title: strings.helpNeededSection,
                      body: description,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  PublicationAuthorRow(
                    author: post.author,
                    createdAt: post.createdAt,
                    isEdited: post.isEdited,
                    strings: strings,
                    showDate: false,
                    onAuthorTap: authorId == null
                        ? null
                        : () => context.push('/users/$authorId'),
                  ),
                  engagement,
                ]
              : [
                  PublicationTitle(title: title),
                  if (description != null && description.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    PublicationBodyText(description),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  engagement,
                ],
          comments: CommentDeepLinkFocus(
            focus: widget.focusComments,
            ready: !widget.focusComments ||
                !ref.watch(commentsProvider(widget.postId)).isLoading,
            child: PostCommentsSection(
              postId: widget.postId,
              padding: EdgeInsets.zero,
            ),
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      // Gone for good (deleted, removed, hidden, blocked or unknown id):
      // explain neutrally and offer the Feed; other failures keep Retry.
      error: (error, stackTrace) =>
          isPublicationUnavailable(error, 'POST_NOT_FOUND')
              ? PublicationUnavailablePanel(strings: strings)
              : AppStatePanel(
                  icon: Icons.error_outline,
                  title: strings.post,
                  message: strings.loadFailed(error),
                  action: FilledButton(
                    onPressed: () =>
                        ref.invalidate(postDetailProvider(widget.postId)),
                    child: Text(strings.retry),
                  ),
                ),
    );
  }
}

enum _PostAction { copyLink, save, edit, delete, history, report }
