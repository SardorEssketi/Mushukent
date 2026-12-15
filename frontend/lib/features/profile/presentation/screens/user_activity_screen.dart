import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../../core/navigation/detail_page_scope.dart';

/// Which of a user's posts a [UserPostsScreen] lists.
///
/// [kind] is a backend post kind (`observation` or `needs_help`); null lists
/// every kind together.
typedef UserPostsQuery = ({String userId, String? kind});

const _userPostsPageSize = 50;

final userPostsProvider = FutureProvider.autoDispose
    .family<ApiPage<PostSummary>, UserPostsQuery>((ref, query) async {
  ref.watch(postMutationRevisionProvider);
  final includeViewerContext = ref.watch(
    authControllerProvider.select((state) => state.isAuthenticated),
  );
  return ref.watch(mushukistanApiProvider).listUserPosts(
        query.userId,
        limit: _userPostsPageSize,
        includeViewerContext: includeViewerContext,
        kind: query.kind,
      );
});

final userCommentsProvider = FutureProvider.autoDispose
    .family<ApiPage<CommentData>, String>((ref, userId) async {
  ref.watch(postMutationRevisionProvider);
  final includeViewerContext = ref.watch(
    authControllerProvider.select((state) => state.isAuthenticated),
  );
  return ref.watch(mushukistanApiProvider).listUserComments(
        userId,
        limit: 50,
        includeViewerContext: includeViewerContext,
      );
});

class UserPostsScreen extends ConsumerStatefulWidget {
  const UserPostsScreen({
    super.key,
    required this.userId,
    required this.isCurrentUser,
    this.kind,
    this.embedded = false,
  });

  final String userId;
  final bool isCurrentUser;

  /// Inside the Your activity tabs: only the list, the tab screen owns the
  /// app bar.
  final bool embedded;

  /// Backend post kind to list (`observation` or `needs_help`); null lists
  /// every kind.
  final String? kind;

  @override
  ConsumerState<UserPostsScreen> createState() => _UserPostsScreenState();
}

class _UserPostsScreenState extends ConsumerState<UserPostsScreen> {
  /// The first page that [_morePosts] and [_nextCursor] continue. When the
  /// provider delivers a different first page (refresh, mutation), the extra
  /// pages belong to a stale list and are dropped.
  ApiPage<PostSummary>? _firstPage;
  final List<PostSummary> _morePosts = [];
  String? _nextCursor;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;

  UserPostsQuery get _query => (userId: widget.userId, kind: widget.kind);

  void _syncWithFirstPage(ApiPage<PostSummary> page) {
    if (identical(page, _firstPage)) return;
    _firstPage = page;
    _morePosts.clear();
    _nextCursor = page.nextCursor;
    _loadMoreFailed = false;
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    final firstPage = _firstPage;
    if (_loadingMore || cursor == null || firstPage == null) return;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      final page = await ref.read(mushukistanApiProvider).listUserPosts(
            widget.userId,
            limit: _userPostsPageSize,
            cursor: cursor,
            includeViewerContext:
                ref.read(authControllerProvider).isAuthenticated,
            kind: widget.kind,
          );
      if (!mounted || !identical(firstPage, _firstPage)) return;
      final known = {
        for (final post in firstPage.items) post.id,
        for (final post in _morePosts) post.id,
      };
      setState(() {
        _morePosts.addAll(page.items.where((post) => !known.contains(post.id)));
        _nextCursor = page.nextCursor;
      });
    } catch (_) {
      if (mounted && identical(firstPage, _firstPage)) {
        setState(() => _loadMoreFailed = true);
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _title(AppStrings strings) {
    if (!widget.isCurrentUser) return strings.userObservations;
    return switch (widget.kind) {
      'observation' => strings.myCatPosts,
      'needs_help' => strings.myNeedsHelpPosts,
      _ => strings.myObservations,
    };
  }

  String _emptyMessage(AppStrings strings) => switch (widget.kind) {
        'observation' => strings.noCatPostsYet,
        'needs_help' => strings.noNeedsHelpPostsYet,
        _ => strings.noObservationsYet,
      };

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final postsAsync = ref.watch(userPostsProvider(_query));

    Future<void> refresh() =>
        ref.refresh(userPostsProvider(_query).future).then((_) {});
    final body = postsAsync.when(
      data: (page) {
        _syncWithFirstPage(page);
        final posts = [...page.items, ..._morePosts];
        if (posts.isEmpty) {
          // Still scrollable so pull-to-refresh works on the empty list.
          return RefreshIndicator(
            onRefresh: refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Text(
                        _emptyMessage(strings),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final hasFooter = _nextCursor != null;
        // Inside Your activities every tab is a list of compact rows, like
        // the lost-pet and rehoming tabs; the standalone screen is a feed.
        final compact = widget.embedded;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: RefreshIndicator(
              onRefresh: refresh,
              child: ListView.separated(
                key: PageStorageKey('user-posts-${widget.kind ?? 'all'}'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: compact
                    ? const EdgeInsets.all(AppSpacing.screen)
                    : const EdgeInsets.only(bottom: 12),
                itemCount: posts.length + (hasFooter ? 1 : 0),
                separatorBuilder: (_, __) => compact
                    ? const SizedBox(height: AppSpacing.sm)
                    : const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (index == posts.length) {
                    return Padding(
                      padding: const EdgeInsets.all(12),
                      child: Center(
                        child: _loadingMore
                            ? const CircularProgressIndicator()
                            : TextButton(
                                onPressed: _loadMore,
                                child: Text(_loadMoreFailed
                                    ? strings.retry
                                    : strings.loadMorePosts),
                              ),
                      ),
                    );
                  }
                  final post = posts[index];
                  if (compact) {
                    return _ActivityPostRow(
                      key: ValueKey('my-activity-post-${post.id}'),
                      post: post,
                      strings: strings,
                      onTap: () => context.push('/posts/${post.id}'),
                    );
                  }
                  return FeedPostCard(
                    post: post,
                    onTap: () => context.push('/posts/${post.id}'),
                  );
                },
              ),
            ),
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => _ActivityError(
        error: error,
        fallbackMessage: strings.loadFailed(error),
        onRetry: () => ref.invalidate(userPostsProvider(_query)),
      ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(_title(strings)),
      ),
      body: body,
    );
  }
}

/// One of the user's own posts in Your activities: thumbnail, the cat's name
/// or the first line of the text, the date, a chevron. The whole row opens
/// the post, where every action of the feed card is offered (like, comments,
/// share, save, edit, delete, view on the map).
class _ActivityPostRow extends StatelessWidget {
  const _ActivityPostRow({
    super.key,
    required this.post,
    required this.strings,
    required this.onTap,
  });

  static const _thumb = 56.0;

  final PostSummary post;
  final AppStrings strings;
  final VoidCallback onTap;

  static String? _firstLine(String? text) {
    for (final line in (text ?? '').split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = _firstLine(post.cat.name);
    final text = _firstLine(post.description);
    final title = name ??
        text ??
        (post.kind == 'needs_help' ? strings.needsHelp : strings.unnamedCat);
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(post.createdAt.toLocal());
    // Under a name the row also starts the text, so two posts about the same
    // cat can be told apart.
    final detail = [date, if (name != null && text != null) text].join(' · ');
    final thumbUrl = post.thumbUrl?.trim();
    Widget placeholder() => SizedBox(
          width: _thumb,
          height: _thumb,
          child: ColoredBox(
            color: colors.surfaceContainer,
            child: Icon(Icons.pets_outlined, color: colors.onSurfaceVariant),
          ),
        );
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.photo),
            child: ExcludeSemantics(
              child: AppRemoteImage(
                thumbUrl == null || thumbUrl.isEmpty
                    ? post.photoUrl
                    : thumbUrl,
                width: _thumb,
                height: _thumb,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => placeholder(),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }
}

class UserCommentsScreen extends ConsumerWidget {
  const UserCommentsScreen({
    super.key,
    required this.userId,
    required this.isCurrentUser,
  });

  final String userId;
  final bool isCurrentUser;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final commentsAsync = ref.watch(userCommentsProvider(userId));

    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(isCurrentUser ? strings.myComments : strings.userComments),
      ),
      body: commentsAsync.when(
        data: (page) {
          if (page.items.isEmpty) {
            return Center(child: Text(strings.noCommentsYet));
          }
          // A hairline list (design B), not a card per comment.
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            itemCount: page.items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final comment = page.items[index];
              final route = commentActivityRoute(comment);
              return ListTile(
                shape: const RoundedRectangleBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screen,
                  vertical: AppSpacing.xs,
                ),
                leading: const Icon(Icons.chat_bubble_outline),
                title: Text(
                  comment.content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text([
                  // E2E-09: a forum reply says which topic it is in.
                  if (comment.forumTopicTitle != null)
                    strings.inForumTopic(comment.forumTopicTitle!),
                  MaterialLocalizations.of(context)
                      .formatMediumDate(comment.createdAt.toLocal()),
                ].join(' · ')),
                trailing: route == null
                    ? null
                    : const Icon(Icons.chevron_right_rounded),
                onTap: route == null ? null : () => context.push(route),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => _ActivityError(
          error: error,
          fallbackMessage: strings.loadFailed(error),
          onRetry: () => ref.invalidate(userCommentsProvider(userId)),
        ),
      ),
    );
  }
}

class _ActivityError extends ConsumerWidget {
  const _ActivityError({
    required this.error,
    required this.fallbackMessage,
    required this.onRetry,
  });

  final Object error;
  final String fallbackMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final message = error is MushukistanApiException &&
            (error as MushukistanApiException).code == 'ACTIVITY_PRIVATE'
        ? strings.noActivityVisible
        : fallbackMessage;
    return AppStatePanel(
      icon: Icons.error_outline,
      title: message,
      action: message == strings.noActivityVisible
          ? null
          : FilledButton(onPressed: onRetry, child: Text(strings.retry)),
    );
  }
}

/// Detail route of the publication a comment belongs to.
///
/// A comment targets exactly one of an ordinary/Needs Help post, a Lost Pet,
/// an Adoption post or a Forum topic; the other identifiers are null. Returns null when no
/// target identifier is present, so no `/posts/null` route is ever built.
/// Deleted, private or blocked targets are handled by the detail screens.
String? commentActivityRoute(CommentData comment) {
  String? present(String? id) {
    final value = id?.trim();
    return value == null || value.isEmpty ? null : Uri.encodeComponent(value);
  }

  final postId = present(comment.postId);
  if (postId != null) return '/posts/$postId';
  final lostPetId = present(comment.lostPetId);
  if (lostPetId != null) return '/lost-pets/$lostPetId';
  final adoptionPostId = present(comment.adoptionPostId);
  if (adoptionPostId != null) return '/adoption-posts/$adoptionPostId';
  final forumTopicId = present(comment.forumTopicId);
  if (forumTopicId != null) return '/forum/topics/$forumTopicId?comments=1';
  return null;
}
