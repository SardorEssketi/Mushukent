import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/share/content_share.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/contact_choice_sheet.dart';
import '../../../../core/widgets/publication_unavailable.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../comments/presentation/screens/comments_screen.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../feed/presentation/widgets/feed_card_parts.dart';
import '../../../posts/application/post_view_recorder.dart';
import '../../../posts/presentation/widgets/publication_detail_parts.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../moderation/presentation/widgets/removal_reason.dart';

final adoptionPostDetailProvider = FutureProvider.autoDispose
    .family<AdoptionPostData, String>((ref, adoptionPostId) async {
  // Comment, block and edit changes bump the revision: reload so the comment
  // count matches the comment list below (same as postDetailProvider).
  ref.watch(postMutationRevisionProvider);
  // Contact details are only sent to signed-in viewers: reload when the session changes.
  ref.watch(authControllerProvider.select((state) => state.isAuthenticated));
  try {
    return await ref
        .watch(mushukistanApiProvider)
        .getAdoptionPost(adoptionPostId);
  } on MushukistanApiException catch (error) {
    final override =
        ref.read(adoptionMutationOverridesProvider)[adoptionPostId];
    if (error.isRetryable && override != null) return override;
    rethrow;
  }
});

class AdoptionPostDetailScreen extends ConsumerStatefulWidget {
  const AdoptionPostDetailScreen(
      {super.key, required this.adoptionPostId, this.focusComments = false});

  final String adoptionPostId;
  final bool focusComments;

  @override
  ConsumerState<AdoptionPostDetailScreen> createState() =>
      _AdoptionPostDetailScreenState();
}

class _AdoptionPostDetailScreenState
    extends ConsumerState<AdoptionPostDetailScreen> {
  bool _contactInFlight = false;
  ContactRevealData? _revealed;
  bool _statusInFlight = false;
  final GlobalKey _commentsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    ref.read(postViewRecorderProvider).record(
          PostViewCollection.adoption,
          widget.adoptionPostId,
        );
  }

  Future<void> _setResolution(AdoptionPostData post, AppStrings strings) async {
    if (_statusInFlight) return;
    final resolving = !post.isResolved;
    if (resolving) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.markRehomed),
          content: Text(strings.adoptionResolutionMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.markRehomed),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (!resolving) {
      // QA P23: reopening puts the post back in the Feed and the contact buttons back.
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.reopenRehoming),
          content: Text(strings.reopenPublicationMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.reopenRehoming),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _statusInFlight = true);
    try {
      final updated =
          await ref.read(mushukistanApiProvider).setAdoptionResolution(
                post.id,
                isResolved: resolving,
              );
      ref.read(adoptionMutationOverridesProvider.notifier).state = {
        ...ref.read(adoptionMutationOverridesProvider),
        updated.id: updated,
      };
      final resolvedIds = {...ref.read(resolvedAdoptionIdsProvider)};
      if (updated.isResolved) {
        resolvedIds.add(updated.id);
      } else {
        resolvedIds.remove(updated.id);
      }
      ref.read(resolvedAdoptionIdsProvider.notifier).state = resolvedIds;
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(adoptionPostDetailProvider(post.id));
      ref.invalidate(feedPostsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.changesSaved)),
        );
      }
    } on MushukistanApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).apiError(error))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotSaveChanges)),
        );
      }
    } finally {
      if (mounted) setState(() => _statusInFlight = false);
    }
  }

  Future<void> _contactOwner(
      BuildContext context, AppStrings strings, AdoptionPostData post,
      {bool telegram = false}) async {
    if (_contactInFlight) return;
    if (!ref.read(authControllerProvider).isAuthenticated) {
      requestAuthentication(context, reason: AuthGateReason.contact);
      return;
    }
    _contactInFlight = true;
    try {
      final api = ref.read(mushukistanApiProvider);
      // The server no longer sends contact details with the post: ask for them explicitly.
      // The owner's own details and older servers still arrive with the post.
      var contact = _revealed;
      final inline = post.ownerPhoneNumber;
      if (contact == null && inline != null) {
        contact = ContactRevealData(
          phoneNumber: inline,
          telegramUsername: post.ownerTelegramUsername,
        );
      }
      contact ??= await api.revealAdoptionContact(post.id);
      if (mounted) setState(() => _revealed = contact);
      await api.contactAdoptionOwner(post.id);
      if (!context.mounted) return;
      if (telegram) {
        final handle = contact.telegramUsername;
        if (handle != null) await _openTelegram(handle);
      } else {
        await showContactChoiceSheet(
          context,
          strings: strings,
          phone: contact.phoneNumber,
          telegramUsername: contact.telegramUsername,
          openTelegram: _openTelegram,
        );
      }
    } on MushukistanApiException catch (error) {
      if (error.code == 'ADOPTION_POST_NOT_ACTIVE') {
        ref.invalidate(adoptionPostDetailProvider(post.id));
        ref.read(postMutationRevisionProvider.notifier).state++;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.code == 'CONTACT_REVEAL_LIMIT'
                ? strings.contactRevealLimit
                : strings.couldNotSaveChanges),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotSaveChanges)),
        );
      }
    } finally {
      _contactInFlight = false;
    }
  }

  Future<void> _editPost(AdoptionPostData post) async {
    final result = await context.push<bool>('/adoption-posts/${post.id}/edit');
    if (mounted && result == true) {
      ref.invalidate(adoptionPostDetailProvider(widget.adoptionPostId));
    }
  }

  Future<void> _deletePost(
      BuildContext context, AppStrings strings, AdoptionPostData post) async {
    final asModerator = post.author?.id != ref.read(currentUserProvider)?.id;
    final choice = await confirmRemoval(
      context,
      asModerator: asModerator,
      title: asModerator
          ? strings.removePostAsModerator
          : strings.deleteAdoptionPost,
      message: strings.deleteAdoptionPostMessage,
      cancelLabel: strings.cancel,
      deleteLabel: strings.delete,
    );
    if (choice == null || !context.mounted) return;
    try {
      await ref
          .read(mushukistanApiProvider)
          .deleteAdoptionPost(post.id, removalReason: choice.reason?.code);
      ref.read(deletedAdoptionIdsProvider.notifier).state = {
        ...ref.read(deletedAdoptionIdsProvider),
        post.id,
      };
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(feedPostsProvider);
      if (context.mounted) {
        final messenger = ScaffoldMessenger.of(context);
        context.pop(true);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(strings.listingDeleted)));
      }
    } on MushukistanApiException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).apiError(error))),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotSaveChanges)),
        );
      }
    }
  }

  Future<void> _openTelegram(String username) async {
    await launchUrl(
      Uri.parse('https://t.me/$username'),
      mode: LaunchMode.externalApplication,
    );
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

  void _report(AdoptionPostData post) {
    context.push(
      Uri(
        path: '/report',
        queryParameters: {
          'type': 'adoption_post',
          'id': widget.adoptionPostId,
          'label': post.petName,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final adoptionPostId = widget.adoptionPostId;
    // Back after a long time away: reload quietly (see PostDetailScreen).
    listenForStaleResume(ref, () {
      ref.invalidate(adoptionPostDetailProvider(adoptionPostId));
      ref.invalidate(adoptionPostCommentsProvider(adoptionPostId));
    });
    final adoptionAsync = ref.watch(adoptionPostDetailProvider(adoptionPostId));
    final strings = ref.watch(appStringsProvider);
    final viewerId = ref.watch(currentUserProvider)?.id;
    final loaded = adoptionAsync.valueOrNull;
    final loadedIsOwner = viewerId != null && loaded?.author?.id == viewerId;
    final viewerIsModerator =
        ref.watch(currentUserProvider)?.isModerator == true;

    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(strings.adoption),
        actions: [
          // PLAN_BATCH3B 0.3: share while the pet still needs a home.
          if (loaded != null && !loaded.isResolved)
            ShareContentButton(
              target: ShareTarget.adoptionPost,
              id: loaded.id,
              text: strings.shareRehomingText(loaded.petName),
            ),
          if (loaded != null)
            PublicationActionsMenu<_AdoptionDetailAction>(
              tooltip: strings.postActions,
              entries: [
                if (!loaded.isResolved)
                  PublicationMenuEntry(
                    value: _AdoptionDetailAction.copyLink,
                    label: strings.copyLink,
                    icon: Icons.link,
                  ),
                if (loadedIsOwner) ...[
                  PublicationMenuEntry(
                    value: _AdoptionDetailAction.edit,
                    label: strings.editAdoptionPost,
                    icon: Icons.edit_outlined,
                  ),
                  // QA P23: reopening sits in this menu, away from the bottom of the screen
                  // where a stray tap used to reopen it, and asks first.
                  if (loaded.isResolved)
                    PublicationMenuEntry(
                      value: _AdoptionDetailAction.reopen,
                      label: strings.reopenRehoming,
                      icon: Icons.replay_outlined,
                    ),
                  PublicationMenuEntry(
                    value: _AdoptionDetailAction.delete,
                    label: strings.deleteAdoptionPost,
                    icon: Icons.delete_outline,
                    destructive: true,
                  ),
                ] else ...[
                  PublicationMenuEntry(
                    value: _AdoptionDetailAction.report,
                    label: strings.report,
                    icon: Icons.flag_outlined,
                  ),
                  // The server allows moderators to remove other users' posts.
                  if (viewerIsModerator)
                    PublicationMenuEntry(
                      value: _AdoptionDetailAction.delete,
                      label: strings.removePostAsModerator,
                      icon: Icons.delete_outline,
                      destructive: true,
                    ),
                ],
              ],
              onSelected: (action) => switch (action) {
                _AdoptionDetailAction.copyLink => copyContentLink(context, ref,
                    target: ShareTarget.adoptionPost, id: loaded.id),
                _AdoptionDetailAction.report => _report(loaded),
                _AdoptionDetailAction.edit => _editPost(loaded),
                _AdoptionDetailAction.reopen => _setResolution(loaded, strings),
                _AdoptionDetailAction.delete =>
                  _deletePost(context, strings, loaded),
              },
            ),
        ],
      ),
      body: adoptionAsync.when(
        skipError: true,
        // Keep the page (and scroll position) while a mutation reloads it.
        skipLoadingOnReload: true,
        data: (post) {
          final info = post.additionalInfo?.trim();
          final isOwner = viewerId != null && post.author?.id == viewerId;
          final canContact = !post.isResolved &&
              post.contactAvailable &&
              post.author?.id != null &&
              post.author?.id != viewerId;
          final authorId = post.author?.id;
          return PublicationDetailLayout(
            commentsKey: _commentsKey,
            gallery: PublicationGallery(photoUrls: post.photoUrls),
            details: [
              if (isOwner && !post.isResolved)
                PublishedShareBanner(
                  target: ShareTarget.adoptionPost,
                  id: post.id,
                  text: strings.shareRehomingText(post.petName),
                ),
              PublicationAuthorRow(
                author: post.author,
                createdAt: post.createdAt,
                strings: strings,
                onAuthorTap: authorId == null
                    ? null
                    : () => context.push('/users/$authorId'),
              ),
              const SizedBox(height: AppSpacing.md),
              PublicationTitle(
                title: post.petName,
                badge: post.isResolved
                    ? AppBadge(
                        label: strings.rehomedAdoptionPost,
                        icon: Icons.check_circle_outline,
                        color: AppPalette.found,
                      )
                    : FeedKindBadge(
                        kind: FeedKind.rehoming,
                        label: strings.adoption,
                      ),
              ),
              if (post.isResolved) ...[
                const SizedBox(height: AppSpacing.md),
                PublicationCallout(
                  icon: Icons.home_outlined,
                  color: AppPalette.found,
                  body: strings.rehomedPostPrivateDetails,
                ),
              ],
              if (info != null && info.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  strings.additionalInformation,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  info,
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(height: 1.45),
                ),
              ],
              if (canContact) ...[
                const SizedBox(height: AppSpacing.lg),
                PublicationContactButton(
                  icon: Icons.phone_outlined,
                  label: strings.contactOwner,
                  value: _revealed?.phoneNumber ?? post.ownerPhoneNumber,
                  onPressed: () => _contactOwner(context, strings, post),
                ),
                if ((_revealed?.telegramUsername ??
                        post.ownerTelegramUsername) !=
                    null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  PublicationContactButton(
                    primary: false,
                    icon: Icons.alternate_email,
                    label: 'Telegram',
                    value:
                        '@${_revealed?.telegramUsername ?? post.ownerTelegramUsername}',
                    onPressed: () =>
                        _contactOwner(context, strings, post, telegram: true),
                  ),
                ],
              ],
              // The adoption guide is public (QA W4): a guest reading a rehoming post finds it here.
              if (!isOwner && !post.isResolved) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => context.push('/adoption-guide'),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: Text(strings.adoptionHelp),
                  ),
                ),
              ],
              if (isOwner && !post.isResolved) ...[
                const SizedBox(height: AppSpacing.md),
                FilledButton.tonalIcon(
                  onPressed: _statusInFlight
                      ? null
                      : () => _setResolution(post, strings),
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(strings.markRehomed),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              PublicationEngagementBar(
                strings: strings,
                commentCount: post.commentCount,
                viewCount: liveViewCount(
                  ref,
                  PostViewCollection.adoption,
                  post.id,
                  post.viewCount,
                ),
                onComments: _openComments,
              ),
            ],
            comments: CommentDeepLinkFocus(
              focus: widget.focusComments,
              ready: !widget.focusComments ||
                  !ref
                      .watch(adoptionPostCommentsProvider(adoptionPostId))
                      .isLoading,
              child: AdoptionPostCommentsSection(
                adoptionPostId: adoptionPostId,
                padding: EdgeInsets.zero,
              ),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        // Gone for good (deleted, removed, hidden, blocked or unknown id):
        // explain neutrally and offer the Feed; other failures keep Retry.
        error: (error, stackTrace) =>
            isPublicationUnavailable(error, 'ADOPTION_POST_NOT_FOUND')
                ? PublicationUnavailablePanel(strings: strings)
                : AppStatePanel(
                    icon: Icons.error_outline,
                    title: strings.adoption,
                    message: strings.loadFailed(error),
                    action: FilledButton(
                      onPressed: () => ref.invalidate(
                        adoptionPostDetailProvider(adoptionPostId),
                      ),
                      child: Text(strings.retry),
                    ),
                  ),
      ),
    );
  }
}

enum _AdoptionDetailAction { copyLink, report, edit, reopen, delete }
