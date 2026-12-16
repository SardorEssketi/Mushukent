import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/analytics/app_analytics.dart';
import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/share/content_share.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/publication_unavailable.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../comments/presentation/screens/comments_screen.dart';
import '../../../likes/presentation/like_toggle.dart';
import '../../application/forum_providers.dart';
import '../forum_strings.dart';
import 'forum_screen.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../moderation/presentation/widgets/removal_reason.dart';

enum _TopicAction { copyLink, edit, delete, pin, unpin, report }

/// Reloads a topic page's data: the topic and its replies.
void refreshForumTopic(WidgetRef ref, String topicId) {
  ref.invalidate(forumTopicProvider(topicId));
  ref.invalidate(forumTopicCommentsProvider(topicId));
}

/// A Forum topic: full text, photos, author and its replies (comments).
class ForumTopicDetailScreen extends ConsumerStatefulWidget {
  const ForumTopicDetailScreen({
    super.key,
    required this.topicId,
    this.focusComments = false,
  });

  final String topicId;

  /// Scroll to the replies (opened from a notification).
  final bool focusComments;

  @override
  ConsumerState<ForumTopicDetailScreen> createState() =>
      _ForumTopicDetailScreenState();
}

class _ForumTopicDetailScreenState
    extends ConsumerState<ForumTopicDetailScreen> {
  bool _busy = false;
  bool _viewRecorded = false;

  @override
  void initState() {
    super.initState();
    // One forum_topic_viewed per opened page, once the topic (and its category) has loaded.
    ref.listenManual<AsyncValue<ForumTopicData>>(
        forumTopicProvider(widget.topicId), (previous, next) {
      final topic = next.valueOrNull;
      if (topic == null || _viewRecorded) return;
      _viewRecorded = true;
      ref
          .read(appAnalyticsProvider)
          .track('forum_topic_viewed', {'category': topic.category});
    }, fireImmediately: true);
  }

  /// Reloads the topic and its replies (pull to refresh, back after a while, a reply push
  /// for this topic while it is open).
  Future<void> _refresh() async {
    refreshForumTopic(ref, widget.topicId);
    try {
      await ref.read(forumTopicProvider(widget.topicId).future);
    } catch (_) {/* The page shows the error state. */}
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _onAction(_TopicAction action, ForumTopicData topic) async {
    final strings = ref.read(forumStringsProvider);
    final api = ref.read(mushukistanApiProvider);
    switch (action) {
      case _TopicAction.copyLink:
        await copyContentLink(context, ref,
            target: ShareTarget.forumTopic, id: topic.id);
        return;
      case _TopicAction.edit:
        await context.push('/forum/topics/${topic.id}/edit');
        return;
      case _TopicAction.report:
        await context.push(Uri(
          path: '/report',
          queryParameters: {
            'type': 'forum_topic',
            'id': topic.id,
            'label': topic.title,
          },
        ).toString());
        return;
      case _TopicAction.delete:
        final asModerator =
            topic.author?.id != ref.read(currentUserProvider)?.id;
        final choice = await confirmRemoval(
          context,
          asModerator: asModerator,
          title: strings.get('delete_title'),
          message: strings.get('delete_body'),
          cancelLabel: strings.get('cancel'),
          deleteLabel: strings.get('delete'),
        );
        if (choice == null || !mounted) return;
        await _run(
            () => api.deleteForumTopic(topic.id,
                removalReason: choice.reason?.code),
            strings.get('deleted'),
            leave: true);
      case _TopicAction.pin:
      case _TopicAction.unpin:
        final pin = action == _TopicAction.pin;
        await _run(
          () => api.setForumTopicPinned(topic.id, pinned: pin),
          strings.get(pin ? 'pinned_done' : 'unpinned_done'),
        );
    }
  }

  Future<void> _run(Future<void> Function() call, String done,
      {bool leave = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final strings = ref.read(forumStringsProvider);
    try {
      await call();
      // Lists and this page reload from the server.
      ref.read(postMutationRevisionProvider.notifier).state++;
      if (!leave) ref.invalidate(forumTopicProvider(widget.topicId));
      if (!mounted) return;
      _snack(done);
      if (leave) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/forum');
        }
      }
    } catch (_) {
      if (mounted) _snack(strings.get('action_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(forumStringsProvider);
    final appStrings = ref.watch(appStringsProvider);
    listenForStaleResume(ref, () => unawaited(_refresh()));
    final topicAsync = ref.watch(forumTopicProvider(widget.topicId));
    final user = ref.watch(currentUserProvider);
    final topic = topicAsync.valueOrNull;
    final isAuthor =
        topic != null && user != null && topic.author?.id == user.id;
    final isModerator = user?.isModerator == true;

    final actions = <_TopicAction>[
      if (topic != null) _TopicAction.copyLink,
      if (topic != null && isAuthor) _TopicAction.edit,
      if (topic != null && isModerator && !topic.isPinned) _TopicAction.pin,
      if (topic != null && isModerator && topic.isPinned) _TopicAction.unpin,
      if (topic != null && (isAuthor || isModerator)) _TopicAction.delete,
      if (topic != null && user != null && !isAuthor) _TopicAction.report,
    ];

    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(topic == null
            ? strings.get('title')
            : strings.category(topic.category)),
        actions: [
          // PLAN_BATCH3B 0.3: share the topic (system sheet; copy on the web without one).
          if (topic != null)
            ShareContentButton(
              target: ShareTarget.forumTopic,
              id: topic.id,
              text: ref.watch(appStringsProvider).shareTopicText(topic.title),
            ),
          if (actions.isNotEmpty)
            PopupMenuButton<_TopicAction>(
              enabled: !_busy,
              tooltip: strings.get('more_actions'),
              onSelected: (action) => unawaited(_onAction(action, topic!)),
              itemBuilder: (context) => [
                for (final action in actions)
                  PopupMenuItem(
                    value: action,
                    child: Text(action == _TopicAction.copyLink
                        ? ref.watch(appStringsProvider).copyLink
                        : strings.get(action.name)),
                  ),
              ],
            ),
        ],
      ),
      body: topicAsync.when(
        skipLoadingOnRefresh: true,
        data: (topic) => _TopicBody(
          topic: topic,
          strings: strings,
          focusComments: widget.focusComments,
          onRefresh: _refresh,
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            isPublicationUnavailable(error, 'FORUM_TOPIC_NOT_FOUND')
                ? PublicationUnavailablePanel(strings: appStrings)
                : AppStatePanel(
                    icon: Icons.cloud_off_outlined,
                    title: appStrings.loadFailed(error,
                        otherwise: strings.get('load_failed')),
                    action: FilledButton(
                      onPressed: () =>
                          ref.invalidate(forumTopicProvider(widget.topicId)),
                      child: Text(strings.get('retry')),
                    ),
                  ),
      ),
    );
  }
}

class _TopicBody extends ConsumerWidget {
  const _TopicBody({
    required this.topic,
    required this.strings,
    required this.focusComments,
    required this.onRefresh,
  });

  final ForumTopicData topic;
  final ForumStrings strings;
  final bool focusComments;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final now = ref.watch(forumClockProvider)();
    final author = topic.author?.name?.trim();
    final meta = [
      author == null || author.isEmpty ? strings.get('deleted_author') : author,
      strings.relativeTime(topic.createdAt, now),
      if (topic.editedAt != null) strings.get('edited'),
    ].join(' · ');
    return AppContentWidth(
      maxWidth: AppWidths.readable,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.screen, vertical: AppSpacing.lg),
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ForumCategoryChip(label: strings.category(topic.category)),
                if (topic.isPinned)
                  ForumPinnedLabel(label: strings.get('pinned')),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(topic.title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.sm),
            Text(
              meta,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            SelectableText(
              topic.body ?? topic.preview,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.5,
                color: AppColors.of(context).bodyText,
              ),
            ),
            for (final photo in topic.photos) ...[
              const SizedBox(height: AppSpacing.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.photo),
                child: AppRemoteImage(
                  photo.photoUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(height: 120),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            // The targets keep their padding; shift so the heart lines up with the text.
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Transform.translate(
                offset: const Offset(-8, 0),
                child: LikeAction(
                  target: LikeTarget.forumTopic,
                  id: topic.id,
                  liked: topic.isLikedByMe,
                  likeCount: topic.likeCount,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.lg),
            CommentDeepLinkFocus(
              focus: focusComments,
              ready: !focusComments ||
                  !ref.watch(forumTopicCommentsProvider(topic.id)).isLoading,
              child: ForumTopicCommentsSection(
                topicId: topic.id,
                title: strings.get('replies'),
                inputHint: strings.get('reply_hint'),
                emptyText: strings.get('replies_empty'),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
