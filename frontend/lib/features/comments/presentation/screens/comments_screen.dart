import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../notifications/application/notification_push.dart';
import '../../../likes/presentation/like_toggle.dart';
import '../../application/pending_reply.dart';
import '../../application/comment_thread_controller.dart';

typedef CommentThreadProvider = AutoDisposeAsyncNotifierProviderFamily<
    CommentThreadController, CommentThread, String>;

final CommentThreadProvider commentsProvider =
    AsyncNotifierProvider.autoDispose.family(
  () => CommentThreadController(
    (api, postId, cursor) => api.listComments(postId, cursor: cursor),
  ),
);

final CommentThreadProvider lostPetCommentsProvider =
    AsyncNotifierProvider.autoDispose.family(
  () => CommentThreadController(
    (api, lostPetId, cursor) =>
        api.listLostPetComments(lostPetId, cursor: cursor),
  ),
);

final CommentThreadProvider adoptionPostCommentsProvider =
    AsyncNotifierProvider.autoDispose.family(
  () => CommentThreadController(
    (api, adoptionPostId, cursor) =>
        api.listAdoptionPostComments(adoptionPostId, cursor: cursor),
  ),
);

final CommentThreadProvider forumTopicCommentsProvider =
    AsyncNotifierProvider.autoDispose.family(
  () => CommentThreadController(
    (api, topicId, cursor) =>
        api.listForumTopicComments(topicId, cursor: cursor),
  ),
);

/// Scrolls to the existing comments section when a notification opens a post.
///
/// The scroll waits until [ready] (the discussion has loaded or failed): while
/// it loads the section is short and the page may not be scrollable yet, so an
/// earlier scroll would stop at the top. It runs once, after that frame's
/// layout, and is skipped if the user has already scrolled the page.
class CommentDeepLinkFocus extends StatefulWidget {
  const CommentDeepLinkFocus({
    super.key,
    required this.focus,
    this.ready = true,
    required this.child,
  });

  final bool focus;
  final bool ready;
  final Widget child;

  @override
  State<CommentDeepLinkFocus> createState() => _CommentDeepLinkFocusState();
}

class _CommentDeepLinkFocusState extends State<CommentDeepLinkFocus> {
  bool _laidOut = false;
  bool _scheduled = false;
  bool _done = false;
  double? _initialPixels;

  @override
  void initState() {
    super.initState();
    if (!widget.focus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _laidOut = true;
      _initialPixels = Scrollable.maybeOf(context)?.position.pixels;
      if (widget.ready) _focus();
    });
  }

  @override
  void didUpdateWidget(CommentDeepLinkFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Called while a frame is being built, so the callback runs after its
    // layout, when the loaded discussion has its real height.
    if (!widget.focus || !widget.ready || !_laidOut || _done || _scheduled) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _focus();
    });
  }

  void _focus() {
    if (_done) return;
    _done = true;
    final position = Scrollable.maybeOf(context)?.position;
    final initial = _initialPixels;
    if (position != null &&
        initial != null &&
        (position.pixels - initial).abs() > 1) {
      return; // The user is already reading elsewhere on the page.
    }
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Scrollable.ensureVisible(
      context,
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
      // Heading at the top of the viewport. A fractional alignment is applied
      // to (viewport - section height), which pushes the heading of a long
      // discussion off-screen.
      alignment: 0,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class PostCommentsSection extends ConsumerStatefulWidget {
  const PostCommentsSection({
    super.key,
    required this.postId,
    this.padding = const EdgeInsets.all(24),
    this.showCardChrome = false,
    this.now,
  });

  final String postId;
  final EdgeInsetsGeometry padding;
  final bool showCardChrome;
  final DateTime? now;

  @override
  ConsumerState<PostCommentsSection> createState() =>
      _PostCommentsSectionState();
}

class LostPetCommentsSection extends ConsumerStatefulWidget {
  const LostPetCommentsSection({
    super.key,
    required this.lostPetId,
    this.padding = const EdgeInsets.all(24),
    this.showCardChrome = false,
  });

  final String lostPetId;
  final EdgeInsetsGeometry padding;
  final bool showCardChrome;

  @override
  ConsumerState<LostPetCommentsSection> createState() =>
      _LostPetCommentsSectionState();
}

class AdoptionPostCommentsSection extends ConsumerStatefulWidget {
  const AdoptionPostCommentsSection({
    super.key,
    required this.adoptionPostId,
    this.padding = const EdgeInsets.all(24),
    this.showCardChrome = false,
  });

  final String adoptionPostId;
  final EdgeInsetsGeometry padding;
  final bool showCardChrome;

  @override
  ConsumerState<AdoptionPostCommentsSection> createState() =>
      _AdoptionPostCommentsSectionState();
}

/// Replies of a Forum topic: the same comment thread as posts (ADR-0026),
/// labelled as answers.
class ForumTopicCommentsSection extends ConsumerStatefulWidget {
  const ForumTopicCommentsSection({
    super.key,
    required this.topicId,
    required this.title,
    required this.inputHint,
    required this.emptyText,
    this.onReplyAdded,
    this.padding = const EdgeInsets.all(24),
    this.showCardChrome = false,
  });

  final String topicId;
  final String title;
  final String inputHint;
  final String emptyText;
  final VoidCallback? onReplyAdded;
  final EdgeInsetsGeometry padding;
  final bool showCardChrome;

  @override
  ConsumerState<ForumTopicCommentsSection> createState() =>
      _ForumTopicCommentsSectionState();
}

class _ForumTopicCommentsSectionState
    extends ConsumerState<ForumTopicCommentsSection> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commentsAsync = ref.watch(forumTopicCommentsProvider(widget.topicId));
    final strings = ref.watch(appStringsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isAuthenticated = ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final api = ref.read(mushukistanApiProvider);
    return _CommentsContent(
      commentsAsync: commentsAsync,
      strings: strings,
      padding: widget.padding,
      showCardChrome: widget.showCardChrome,
      title: widget.title,
      inputHint: widget.inputHint,
      emptyText: widget.emptyText,
      onSubmit: (content, parentCommentId) async {
        final created =
            await ref.read(mushukistanApiProvider).createForumTopicComment(
                  widget.topicId,
                  content,
                  parentCommentId: parentCommentId,
                );
        widget.onReplyAdded?.call();
        return created;
      },
      onRefresh: () =>
          ref.invalidate(forumTopicCommentsProvider(widget.topicId)),
      thread: ref.read(forumTopicCommentsProvider(widget.topicId).notifier),
      onMutation: () => ref.read(postMutationRevisionProvider.notifier).state++,
      onCreated: () =>
          requestPushPromptAfterSuccess(ref, PushPromptContext.comment),
      currentUserId: currentUser?.id,
      isModerator: currentUser?.isModerator == true,
      isAuthenticated: isAuthenticated,
      onAuthenticationRequired: (reason) =>
          requestAuthentication(context, reason: reason),
      onReplyIntent: (parentCommentId) => rememberPendingReply(
          ref, 'forum_topic:${widget.topicId}', parentCommentId),
      pendingReply: pendingReplyFor(ref, 'forum_topic:${widget.topicId}',
          authenticated: isAuthenticated),
      onPendingReplyHandled: () =>
          ref.read(pendingReplyProvider.notifier).state = null,
      fieldGateReason: AuthGateReason.reply,
      onEdit: api.updateComment,
      onDelete: api.deleteComment,
      now: null,
      controller: _controller,
      submitting: _submitting,
      error: _error,
      setSubmitting: (value) => setState(() => _submitting = value),
      setError: (value) => setState(() => _error = value),
    );
  }
}

class _PostCommentsSectionState extends ConsumerState<PostCommentsSection> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commentsAsync = ref.watch(commentsProvider(widget.postId));
    final strings = ref.watch(appStringsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isAuthenticated = ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final api = ref.read(mushukistanApiProvider);
    return _CommentsContent(
      commentsAsync: commentsAsync,
      strings: strings,
      padding: widget.padding,
      showCardChrome: widget.showCardChrome,
      onSubmit: (content, parentCommentId) => ref
          .read(mushukistanApiProvider)
          .createComment(widget.postId, content,
              parentCommentId: parentCommentId),
      onRefresh: () => ref.invalidate(commentsProvider(widget.postId)),
      thread: ref.read(commentsProvider(widget.postId).notifier),
      onMutation: () => ref.read(postMutationRevisionProvider.notifier).state++,
      onCreated: () =>
          requestPushPromptAfterSuccess(ref, PushPromptContext.comment),
      currentUserId: currentUser?.id,
      isModerator: currentUser?.isModerator == true,
      isAuthenticated: isAuthenticated,
      onAuthenticationRequired: (reason) =>
          requestAuthentication(context, reason: reason),
      onReplyIntent: (parentCommentId) =>
          rememberPendingReply(ref, 'post:${widget.postId}', parentCommentId),
      pendingReply: pendingReplyFor(ref, 'post:${widget.postId}',
          authenticated: isAuthenticated),
      onPendingReplyHandled: () =>
          ref.read(pendingReplyProvider.notifier).state = null,
      onEdit: api.updateComment,
      onDelete: api.deleteComment,
      now: widget.now,
      controller: _controller,
      submitting: _submitting,
      error: _error,
      setSubmitting: (value) => setState(() => _submitting = value),
      setError: (value) => setState(() => _error = value),
    );
  }
}

class _LostPetCommentsSectionState
    extends ConsumerState<LostPetCommentsSection> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commentsAsync = ref.watch(lostPetCommentsProvider(widget.lostPetId));
    final strings = ref.watch(appStringsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isAuthenticated = ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final api = ref.read(mushukistanApiProvider);
    return _CommentsContent(
      commentsAsync: commentsAsync,
      strings: strings,
      padding: widget.padding,
      showCardChrome: widget.showCardChrome,
      onSubmit: (content, parentCommentId) =>
          ref.read(mushukistanApiProvider).createLostPetComment(
                widget.lostPetId,
                content,
                parentCommentId: parentCommentId,
              ),
      onRefresh: () =>
          ref.invalidate(lostPetCommentsProvider(widget.lostPetId)),
      thread: ref.read(lostPetCommentsProvider(widget.lostPetId).notifier),
      onMutation: () => ref.read(postMutationRevisionProvider.notifier).state++,
      onCreated: () =>
          requestPushPromptAfterSuccess(ref, PushPromptContext.comment),
      currentUserId: currentUser?.id,
      isModerator: currentUser?.isModerator == true,
      isAuthenticated: isAuthenticated,
      onAuthenticationRequired: (reason) =>
          requestAuthentication(context, reason: reason),
      onReplyIntent: (parentCommentId) => rememberPendingReply(
          ref, 'lost_pet:${widget.lostPetId}', parentCommentId),
      pendingReply: pendingReplyFor(ref, 'lost_pet:${widget.lostPetId}',
          authenticated: isAuthenticated),
      onPendingReplyHandled: () =>
          ref.read(pendingReplyProvider.notifier).state = null,
      onEdit: api.updateComment,
      onDelete: api.deleteComment,
      now: null,
      controller: _controller,
      submitting: _submitting,
      error: _error,
      setSubmitting: (value) => setState(() => _submitting = value),
      setError: (value) => setState(() => _error = value),
    );
  }
}

class _AdoptionPostCommentsSectionState
    extends ConsumerState<AdoptionPostCommentsSection> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commentsAsync =
        ref.watch(adoptionPostCommentsProvider(widget.adoptionPostId));
    final strings = ref.watch(appStringsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isAuthenticated = ref.watch(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    final api = ref.read(mushukistanApiProvider);
    return _CommentsContent(
      commentsAsync: commentsAsync,
      strings: strings,
      padding: widget.padding,
      showCardChrome: widget.showCardChrome,
      onSubmit: (content, parentCommentId) =>
          ref.read(mushukistanApiProvider).createAdoptionPostComment(
                widget.adoptionPostId,
                content,
                parentCommentId: parentCommentId,
              ),
      onRefresh: () =>
          ref.invalidate(adoptionPostCommentsProvider(widget.adoptionPostId)),
      thread: ref
          .read(adoptionPostCommentsProvider(widget.adoptionPostId).notifier),
      onMutation: () => ref.read(postMutationRevisionProvider.notifier).state++,
      onCreated: () =>
          requestPushPromptAfterSuccess(ref, PushPromptContext.comment),
      currentUserId: currentUser?.id,
      isModerator: currentUser?.isModerator == true,
      isAuthenticated: isAuthenticated,
      onAuthenticationRequired: (reason) =>
          requestAuthentication(context, reason: reason),
      onReplyIntent: (parentCommentId) => rememberPendingReply(
          ref, 'adoption_post:${widget.adoptionPostId}', parentCommentId),
      pendingReply: pendingReplyFor(
          ref, 'adoption_post:${widget.adoptionPostId}',
          authenticated: isAuthenticated),
      onPendingReplyHandled: () =>
          ref.read(pendingReplyProvider.notifier).state = null,
      onEdit: api.updateComment,
      onDelete: api.deleteComment,
      now: null,
      controller: _controller,
      submitting: _submitting,
      error: _error,
      setSubmitting: (value) => setState(() => _submitting = value),
      setError: (value) => setState(() => _error = value),
    );
  }
}

class _CommentsContent extends StatefulWidget {
  const _CommentsContent({
    required this.commentsAsync,
    required this.strings,
    required this.padding,
    required this.showCardChrome,
    required this.onSubmit,
    required this.onRefresh,
    required this.thread,
    required this.onMutation,
    this.onCreated,
    required this.currentUserId,
    required this.isModerator,
    required this.isAuthenticated,
    required this.onAuthenticationRequired,
    this.fieldGateReason = AuthGateReason.comment,
    this.onReplyIntent,
    this.pendingReply,
    this.onPendingReplyHandled,
    required this.onEdit,
    required this.onDelete,
    required this.now,
    required this.controller,
    required this.submitting,
    required this.error,
    required this.setSubmitting,
    required this.setError,
    this.title,
    this.inputHint,
    this.emptyText,
  });

  final AsyncValue<CommentThread> commentsAsync;
  final AppStrings strings;
  final EdgeInsetsGeometry padding;
  final bool showCardChrome;
  final Future<CommentData> Function(String content, String? parentCommentId)
      onSubmit;
  final VoidCallback onRefresh;
  final CommentThreadController thread;
  final VoidCallback onMutation;

  /// After a new comment or reply is posted (not after an edit or delete).
  final VoidCallback? onCreated;
  final String? currentUserId;
  final bool isModerator;
  final bool isAuthenticated;

  /// Opens the sign-in gate, saying what the guest was about to do.
  final void Function(AuthGateReason reason) onAuthenticationRequired;

  /// The gate's reason for the composer: a forum topic is answered, a post is commented.
  final AuthGateReason fieldGateReason;

  /// Records what the guest started (a comment, or a reply to [parentCommentId]) before the gate.
  final void Function(String? parentCommentId)? onReplyIntent;

  /// Started before signing in, to reopen now; cleared through [onPendingReplyHandled].
  final PendingReply? pendingReply;
  final VoidCallback? onPendingReplyHandled;
  final Future<CommentData> Function(String commentId, String content) onEdit;
  final Future<void> Function(String commentId) onDelete;
  final DateTime? now;
  final TextEditingController controller;
  final bool submitting;
  final String? error;
  final ValueChanged<bool> setSubmitting;
  final ValueChanged<String?> setError;

  /// Optional labels for surfaces where comments are called something else
  /// (Forum: "Replies"). Null keeps the comment wording.
  final String? title;
  final String? inputHint;
  final String? emptyText;

  @override
  State<_CommentsContent> createState() => _CommentsContentState();
}

class _CommentsContentState extends State<_CommentsContent> {
  CommentData? _replyingTo;
  final FocusNode _composerFocus = FocusNode();
  bool _reopenScheduled = false;

  @override
  void dispose() {
    _composerFocus.dispose();
    super.dispose();
  }

  /// After sign-in, reopens what the guest started (PLAN_BATCH3B §8): the same reply target,
  /// the field focused and in view. Nothing is sent.
  void _reopenPendingReply(CommentThread thread) {
    final pending = widget.pendingReply;
    if (pending == null || _reopenScheduled || !widget.isAuthenticated) return;
    _reopenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reopenScheduled = false;
      if (!mounted) return;
      final parentId = pending.parentCommentId;
      final parent = parentId == null
          ? null
          : thread.items.where((comment) => comment.id == parentId).firstOrNull;
      setState(() => _replyingTo = parent);
      widget.onPendingReplyHandled?.call();
      _composerFocus.requestFocus();
      final composer = _composerFocus.context;
      if (composer != null) {
        Scrollable.ensureVisible(composer,
            alignment: 0.5, duration: const Duration(milliseconds: 300));
      }
    });
  }

  final Set<String> _expiredEditCommentIds = <String>{};
  String? _busyCommentId;

  bool _canEdit(CommentData comment) {
    if (widget.currentUserId == null ||
        comment.user?.id != widget.currentUserId ||
        _expiredEditCommentIds.contains(comment.id)) {
      return false;
    }
    return isCommentEditable(comment, now: widget.now);
  }

  bool _canDelete(CommentData comment) {
    return widget.currentUserId != null &&
        (comment.user?.id == widget.currentUserId || widget.isModerator);
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editComment(CommentData comment) async {
    final editedContent = await showDialog<String>(
      context: context,
      builder: (_) => _CommentEditDialog(
        initialContent: comment.content,
        strings: widget.strings,
      ),
    );
    if (!mounted || editedContent == null || editedContent == comment.content) {
      return;
    }

    setState(() => _busyCommentId = comment.id);
    widget.setError(null);
    try {
      final updated = await widget.onEdit(comment.id, editedContent);
      if (!mounted) return;
      widget.thread.replace(updated);
      widget.onMutation();
      _showSuccess(widget.strings.commentUpdated);
    } catch (error) {
      if (error is MushukistanApiException &&
          error.code == 'COMMENT_EDIT_WINDOW_EXPIRED' &&
          mounted) {
        setState(() => _expiredEditCommentIds.add(comment.id));
      }
      widget.setError(
        error is MushukistanApiException
            ? widget.strings.apiError(error)
            : widget.strings.couldNotSaveChanges,
      );
    } finally {
      if (mounted) setState(() => _busyCommentId = null);
    }
  }

  Future<void> _deleteComment(CommentData comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(widget.strings.deleteCommentTitle),
        content: Text(widget.strings.deleteCommentMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(widget.strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(widget.strings.delete),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _busyCommentId = comment.id);
    widget.setError(null);
    try {
      await widget.onDelete(comment.id);
      if (!mounted) return;
      widget.thread.remove(comment.id);
      if (_replyingTo?.id == comment.id) {
        setState(() => _replyingTo = null);
      }
      widget.onMutation();
      _showSuccess(widget.strings.commentDeleted);
    } catch (error) {
      widget.setError(
        error is MushukistanApiException
            ? widget.strings.apiError(error)
            : widget.strings.couldNotSaveChanges,
      );
    } finally {
      if (mounted) setState(() => _busyCommentId = null);
    }
  }

  Future<void> _submit() async {
    if (!widget.isAuthenticated) {
      widget.onReplyIntent?.call(_replyingTo?.id);
      widget.onAuthenticationRequired(widget.fieldGateReason);
      return;
    }
    final content = widget.controller.text.trim();
    if (content.isEmpty || widget.submitting) {
      return;
    }

    final parentCommentId = _replyingTo?.id;
    // Read before the await (APP-01): the page may be closed while the comment is sent.
    final container = ProviderScope.containerOf(context, listen: false);
    widget.setSubmitting(true);
    widget.setError(null);
    try {
      final created = await widget.onSubmit(content, parentCommentId);
      if (!mounted) {
        // Sent after the page was left: the comment exists, so lists that count it refresh.
        container.read(postMutationRevisionProvider.notifier).state++;
        return;
      }
      widget.controller.clear();
      unawaited(widget.thread.addCreated(created));
      widget.onMutation();
      // The owning section (and its ref) outlives this widget, so mounted here is enough.
      if (mounted) widget.onCreated?.call();
      _showSuccess(widget.strings.commentPosted);
      if (mounted) {
        setState(() {
          _replyingTo = null;
        });
      }
    } catch (error) {
      if (!mounted) return;
      widget.setError(
        error is MushukistanApiException
            ? widget.strings.apiError(error)
            : widget.strings.couldNotSaveChanges,
      );
    } finally {
      if (mounted) widget.setSubmitting(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A failed reload keeps the comments already shown (an initial failure still shows the
    // error with its retry).
    return widget.commentsAsync.when(
      skipError: true,
      data: (thread) {
        _reopenPendingReply(thread);
        final visibleComments = thread.items;
        final roots = _buildCommentTree(visibleComments);
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        // The pill keeps its shape in every state; focus adds the ink outline.
        OutlineInputBorder composerBorder(
                [BorderSide side = BorderSide.none]) =>
            OutlineInputBorder(
              borderRadius: BorderRadius.circular(_composerHeight / 2),
              borderSide: side,
            );
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                widget.title ?? widget.strings.comments,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_replyingTo != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: AppSpacing.lg),
                child: Row(
                  children: [
                    Icon(
                      Icons.reply_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${widget.strings.replyingTo} ${_replyingTo!.user?.name ?? widget.strings.anonymous}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    IconButton(
                      tooltip: widget.strings.cancelReply,
                      onPressed: () {
                        setState(() {
                          _replyingTo = null;
                        });
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, event) {
                      // Holding Enter after sending must not type new
                      // lines into the emptied box.
                      if (commentEnterIsRepeat(event)) {
                        return KeyEventResult.handled;
                      }
                      if (!commentEnterShouldSubmit(
                          event, widget.controller.value)) {
                        return KeyEventResult.ignored;
                      }
                      unawaited(_submit());
                      return KeyEventResult.handled;
                    },
                    child: TextField(
                      controller: widget.controller,
                      readOnly: !widget.isAuthenticated,
                      focusNode: _composerFocus,
                      onTap: widget.isAuthenticated
                          ? null
                          : () {
                              widget.onReplyIntent?.call(null);
                              widget.onAuthenticationRequired(
                                  widget.fieldGateReason);
                            },
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 1000,
                      // QA P12: text over 1000 used to be cut without a word; the counter shows
                      // from 900 on, so the limit is visible before it is reached.
                      buildCounter: (context,
                              {required currentLength,
                              required isFocused,
                              maxLength}) =>
                          currentLength < 900
                              ? null
                              : Text('$currentLength/$maxLength'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.3,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.inputHint ?? widget.strings.addComment,
                        // Same line height as the text, so the empty
                        // field is exactly the pill's 44px.
                        hintStyle: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.3,
                          color: colors.onSurfaceVariant,
                        ),
                        isDense: true,
                        filled: true,
                        fillColor: colors.surfaceContainer,
                        constraints: const BoxConstraints(
                          minHeight: _composerHeight,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        border: composerBorder(),
                        enabledBorder: composerBorder(),
                        disabledBorder: composerBorder(),
                        focusedBorder: composerBorder(
                          BorderSide(color: colors.onSurface, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                // Round ink button the height of the field. While the comment
                // is being sent it holds the progress ring instead.
                SizedBox.square(
                  dimension: _composerHeight,
                  child: widget.submitting
                      ? const Center(
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          tooltip: widget.strings.postComment,
                          onPressed: _submit,
                          style: IconButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            minimumSize: const Size.square(_composerHeight),
                            fixedSize: const Size.square(_composerHeight),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.send_rounded, size: 20),
                        ),
                ),
              ],
            ),
            if (widget.error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                widget.error!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (visibleComments.isEmpty && !thread.hasMore)
              // Inline under a post (also a lost or help post): the small
              // note, never the mascot.
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: AppEmptyState(
                  compact: true,
                  title: widget.emptyText ?? widget.strings.noCommentsYet,
                ),
              )
            else
              for (final root in roots) ...[
                // Hairlines between discussions instead of cards.
                if (!identical(root, roots.first))
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colors.outlineVariant,
                  ),
                _CommentThread(
                  node: root,
                  depth: 0,
                  strings: widget.strings,
                  currentUserId: widget.currentUserId,
                  isModerator: widget.isModerator,
                  canEdit: _canEdit,
                  canDelete: _canDelete,
                  isBusy: (comment) => _busyCommentId == comment.id,
                  onEdit: _editComment,
                  onDelete: _deleteComment,
                  onReply: (comment) {
                    if (!widget.isAuthenticated) {
                      widget.onReplyIntent?.call(comment.id);
                      widget.onAuthenticationRequired(AuthGateReason.reply);
                      return;
                    }
                    setState(() {
                      _replyingTo = comment;
                    });
                  },
                ),
              ],
            if (thread.hasMore)
              _LoadMoreComments(
                strings: widget.strings,
                loading: thread.loadingMore,
                failed: thread.loadMoreError != null,
                onLoadMore: widget.thread.loadMore,
              ),
          ],
        );

        // E2E-18: every part is its own screen-reader node. Without this the reply box
        // absorbed the section title and the empty text and could not be focused.
        final section = Semantics(
          container: true,
          explicitChildNodes: true,
          child: content,
        );
        if (!widget.showCardChrome) {
          return Padding(
            padding: widget.padding,
            child: section,
          );
        }

        return Padding(
          padding: widget.padding,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: section,
            ),
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) => AppStatePanel(
        icon: Icons.error_outline,
        title: widget.title ?? widget.strings.comments,
        message: widget.strings.loadFailed(error),
        action: FilledButton(
          onPressed: widget.onRefresh,
          child: Text(widget.strings.retry),
        ),
      ),
    );
  }
}

class _LoadMoreComments extends StatelessWidget {
  const _LoadMoreComments({
    required this.strings,
    required this.loading,
    required this.failed,
    required this.onLoadMore,
  });

  final AppStrings strings;
  final bool loading;
  final bool failed;
  final Future<void> Function() onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Semantics(
            label: strings.showMoreComments,
            child: const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (failed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                strings.couldNotLoadMoreComments,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ),
          Center(
            child: OutlinedButton.icon(
              onPressed: onLoadMore,
              style: AppButtonStyles.small(context),
              icon: Icon(
                failed ? Icons.refresh_rounded : Icons.expand_more_rounded,
                size: 20,
              ),
              label: Text(failed ? strings.retry : strings.showMoreComments),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentEditDialog extends StatefulWidget {
  const _CommentEditDialog({
    required this.initialContent,
    required this.strings,
  });

  final String initialContent;
  final AppStrings strings;

  @override
  State<_CommentEditDialog> createState() => _CommentEditDialogState();
}

class _CommentEditDialogState extends State<_CommentEditDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.strings.editComment),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 6,
        maxLength: 1000,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.strings.cancel),
        ),
        FilledButton(
          onPressed: () {
            final value = _controller.text.trim();
            if (value.isNotEmpty) {
              Navigator.of(context).pop(value);
            }
          },
          child: Text(widget.strings.saveChanges),
        ),
      ],
    );
  }
}

class _CommentThread extends StatelessWidget {
  const _CommentThread({
    required this.node,
    required this.depth,
    required this.strings,
    required this.currentUserId,
    required this.isModerator,
    required this.canEdit,
    required this.canDelete,
    required this.isBusy,
    required this.onEdit,
    required this.onDelete,
    required this.onReply,
  });

  final _CommentTreeNode node;
  final int depth;
  final AppStrings strings;
  final String? currentUserId;
  final bool isModerator;
  final bool Function(CommentData comment) canEdit;
  final bool Function(CommentData comment) canDelete;
  final bool Function(CommentData comment) isBusy;
  final Future<void> Function(CommentData comment) onEdit;
  final Future<void> Function(CommentData comment) onDelete;
  final ValueChanged<CommentData> onReply;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final nested = depth < 3;
    final replies = node.children
        .map(
          (child) => _CommentThread(
            node: child,
            depth: depth + 1,
            strings: strings,
            currentUserId: currentUserId,
            isModerator: isModerator,
            canEdit: canEdit,
            canDelete: canDelete,
            isBusy: isBusy,
            onEdit: onEdit,
            onDelete: onDelete,
            onReply: onReply,
          ),
        )
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CommentBubble(
          comment: node.comment,
          strings: strings,
          currentUserId: currentUserId,
          isModerator: isModerator,
          canEdit: canEdit(node.comment),
          canDelete: canDelete(node.comment),
          busy: isBusy(node.comment),
          onEdit: () => onEdit(node.comment),
          onDelete: () => onDelete(node.comment),
          onReply: () => onReply(node.comment),
        ),
        if (replies.isNotEmpty)
          // Replies hang from a hairline under the middle of the avatar.
          Container(
            margin: EdgeInsetsDirectional.only(
              start: nested ? _commentAvatarSize / 2 : 0,
            ),
            padding: EdgeInsetsDirectional.only(
              start: nested ? AppSpacing.md : 0,
            ),
            decoration: nested
                ? BoxDecoration(
                    border: BorderDirectional(
                      start: BorderSide(color: colors.outlineVariant),
                    ),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: replies,
            ),
          ),
      ],
    );
  }
}

class _CommentBubble extends StatelessWidget {
  const _CommentBubble({
    required this.comment,
    required this.strings,
    required this.currentUserId,
    required this.isModerator,
    required this.canEdit,
    required this.canDelete,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
    required this.onReply,
  });

  final CommentData comment;
  final AppStrings strings;
  final String? currentUserId;
  final bool isModerator;
  final bool canEdit;
  final bool canDelete;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final userId = comment.user?.id;
    final userName = comment.user?.name ?? strings.anonymous;
    final isOwn = comment.user?.id != null && comment.user?.id == currentUserId;
    final muted = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Level with the name, which is centred in the 44px menu row.
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _CommentAvatar(
              name: userName,
              avatarUrl: comment.user?.avatarUrl,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                        onTap: userId == null
                            ? null
                            : () => context.push('/users/$userId'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.md,
                          ),
                          // Name in bold, then the muted time; a long name
                          // gives way first.
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  userName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              ExcludeSemantics(
                                child: Text(' · ', style: muted),
                              ),
                              Flexible(
                                child: Text(
                                  '${MaterialLocalizations.of(context).formatMediumDate(comment.createdAt.toLocal())}${comment.editedAt == null ? '' : ' · ${strings.edited}'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      enabled: !busy,
                      tooltip: strings.commentActions,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(AppSizes.touch),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onSelected: (value) {
                        if (value == 'edit') onEdit();
                        if (value == 'delete') onDelete();
                        if (value == 'report') {
                          context.push(
                            Uri(
                              path: '/report',
                              queryParameters: {
                                'type': 'comment',
                                'id': comment.id,
                                'label': comment.content,
                              },
                            ).toString(),
                          );
                        }
                      },
                      itemBuilder: (context) => [
                        if (canEdit)
                          PopupMenuItem<String>(
                            value: 'edit',
                            child: Text(strings.editComment),
                          ),
                        if (!isOwn)
                          PopupMenuItem<String>(
                            value: 'report',
                            child: Text(strings.report),
                          ),
                        if (canDelete)
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: Text(
                              isModerator && !isOwn
                                  ? strings.deleteCommentAsModerator
                                  : strings.deleteComment,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                      ],
                      icon: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(Icons.more_vert,
                              size: 20, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
                Padding(
                  // Clear of the menu button above, so long lines use the
                  // width up to its dots.
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                  child: Text(
                    comment.content,
                    softWrap: true,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                  ),
                ),
                // Wraps under large text on narrow screens instead of
                // overflowing.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: onReply,
                      icon: const Icon(Icons.reply_rounded, size: 18),
                      label: Text(strings.reply),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                        textStyle: theme.textTheme.labelLarge,
                        padding: const EdgeInsetsDirectional.only(
                          end: AppSpacing.sm,
                        ),
                        minimumSize: const Size(48, 48),
                        alignment: AlignmentDirectional.centerStart,
                      ),
                    ),
                    // Comments and Forum replies share one like (comment_likes).
                    LikeAction(
                      target: LikeTarget.comment,
                      id: comment.id,
                      liked: comment.isLikedByMe,
                      likeCount: comment.likeCount,
                      dense: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Height of the comment field and its round send button.
const _composerHeight = 44.0;

const _commentAvatarSize = 32.0;

/// The commenter's photo; without one, the initial on a tinted circle. The
/// tint is picked from the name, so a person keeps theirs down the thread.
class _CommentAvatar extends StatelessWidget {
  const _CommentAvatar({required this.name, required this.avatarUrl});

  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Neutral, like every other avatar: status tints are kept for statuses.
    final background = scheme.surfaceContainer;
    final foreground = scheme.onSurface;
    final initial = Text(
      _avatarInitial(name),
      textScaler: TextScaler.noScaling,
      style: theme.textTheme.bodySmall?.copyWith(
        color: foreground,
        fontWeight: FontWeight.w700,
        height: 1,
      ),
    );
    final url = avatarUrl;
    return CircleAvatar(
      radius: _commentAvatarSize / 2,
      backgroundColor: background,
      child: url == null
          ? initial
          : ClipOval(
              child: AppRemoteImage(
                url,
                width: _commentAvatarSize,
                height: _commentAvatarSize,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => initial,
              ),
            ),
    );
  }
}

class _CommentTreeNode {
  _CommentTreeNode(this.comment);

  final CommentData comment;
  final List<_CommentTreeNode> children = [];
}

List<_CommentTreeNode> _buildCommentTree(List<CommentData> comments) {
  final nodes = <String, _CommentTreeNode>{
    for (final comment in comments) comment.id: _CommentTreeNode(comment),
  };
  final roots = <_CommentTreeNode>[];
  for (final comment in comments) {
    final node = nodes[comment.id]!;
    final parent = comment.parentCommentId == null
        ? null
        : nodes[comment.parentCommentId!];
    if (parent == null || identical(parent, node)) {
      roots.add(node);
    } else {
      parent.children.add(node);
    }
  }
  return roots;
}

String _avatarInitial(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return '?';
  }
  return trimmed.substring(0, 1).toUpperCase();
}

bool isCommentEditable(CommentData comment, {DateTime? now}) {
  final editUntil =
      comment.editUntil ?? comment.createdAt.add(const Duration(minutes: 30));
  return (now ?? DateTime.now()).toUtc().isBefore(editUntil.toUtc());
}

/// On computers (Windows, macOS, Linux, also the web app in a desktop
/// browser) Enter publishes the comment and Shift+Enter starts a new line.
/// Touch keyboards keep Enter as a new line. Enter while an IME is still
/// composing a word only confirms that word.
bool commentEnterShouldSubmit(KeyEvent event, TextEditingValue value) {
  if (event is! KeyDownEvent) return false;
  if (event.logicalKey != LogicalKeyboardKey.enter &&
      event.logicalKey != LogicalKeyboardKey.numpadEnter) {
    return false;
  }
  if (!_isDesktopPlatform()) return false;
  if (HardwareKeyboard.instance.isShiftPressed) return false;
  if (value.composing.isValid && !value.composing.isCollapsed) return false;
  return true;
}

/// A held-down Enter (key repeat) on a computer, where Enter sends: swallowed
/// so it does not add new lines after the comment was sent.
bool commentEnterIsRepeat(KeyEvent event) =>
    event is KeyRepeatEvent &&
    (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
    _isDesktopPlatform() &&
    !HardwareKeyboard.instance.isShiftPressed;

bool _isDesktopPlatform() => switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };
