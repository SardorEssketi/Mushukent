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
import '../../../../core/widgets/serious_mode.dart';
import '../../../../core/widgets/publication_unavailable.dart';
import '../../../comments/presentation/screens/comments_screen.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../likes/presentation/like_toggle.dart';
import '../../../posts/application/post_view_recorder.dart';
import '../../../posts/presentation/widgets/publication_detail_parts.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../moderation/presentation/widgets/removal_reason.dart';

final lostPetDetailProvider = FutureProvider.autoDispose
    .family<LostPetData, String>((ref, lostPetId) async {
  // Comment, block and edit changes bump the revision: reload so the comment
  // count matches the comment list below (same as postDetailProvider).
  ref.watch(postMutationRevisionProvider);
  // Contact details are only sent to signed-in viewers: reload when the session changes.
  ref.watch(authControllerProvider.select((state) => state.isAuthenticated));
  try {
    return await ref.watch(mushukistanApiProvider).getLostPet(lostPetId);
  } on MushukistanApiException catch (error) {
    final override = ref.read(lostPetMutationOverridesProvider)[lostPetId];
    if (error.isRetryable && override != null) return override;
    rethrow;
  }
});

enum _LostPetDetailAction { copyLink, report, edit, reopen, delete }

class LostPetDetailScreen extends ConsumerStatefulWidget {
  const LostPetDetailScreen(
      {super.key, required this.lostPetId, this.focusComments = false});

  final String lostPetId;
  final bool focusComments;

  @override
  ConsumerState<LostPetDetailScreen> createState() =>
      _LostPetDetailScreenState();
}

class _LostPetDetailScreenState extends ConsumerState<LostPetDetailScreen> {
  bool _contactInFlight = false;
  ContactRevealData? _revealed;
  bool _statusInFlight = false;
  final GlobalKey _commentsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    ref.read(postViewRecorderProvider).record(
          PostViewCollection.lostPet,
          widget.lostPetId,
        );
  }

  Future<void> _setResolution(LostPetData pet, AppStrings strings) async {
    if (_statusInFlight) return;
    final resolving = !pet.isResolved;
    if (resolving) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.markLostPetFound),
          content: Text(strings.lostPetResolutionMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.markLostPetFound),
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
          title: Text(strings.reopenLostPet),
          content: Text(strings.reopenPublicationMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.reopenLostPet),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _statusInFlight = true);
    try {
      final updated =
          await ref.read(mushukistanApiProvider).setLostPetResolution(
                pet.id,
                isResolved: resolving,
              );
      ref.read(lostPetMutationOverridesProvider.notifier).state = {
        ...ref.read(lostPetMutationOverridesProvider),
        updated.id: updated,
      };
      final resolvedIds = {...ref.read(resolvedLostPetIdsProvider)};
      if (updated.isResolved) {
        resolvedIds.add(updated.id);
      } else {
        resolvedIds.remove(updated.id);
      }
      ref.read(resolvedLostPetIdsProvider.notifier).state = resolvedIds;
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(lostPetDetailProvider(pet.id));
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

  Future<void> _editLostPet(LostPetData lostPet) async {
    final result = await context.push<bool>('/lost-pets/${lostPet.id}/edit');
    if (mounted && result == true) {
      ref.invalidate(lostPetDetailProvider(widget.lostPetId));
    }
  }

  Future<void> _deleteLostPet(
    BuildContext context,
    AppStrings strings,
    LostPetData lostPet,
  ) async {
    final asModerator = lostPet.author?.id != ref.read(currentUserProvider)?.id;
    final choice = await confirmRemoval(
      context,
      asModerator: asModerator,
      title:
          asModerator ? strings.removePostAsModerator : strings.deleteLostPet,
      message: strings.deleteLostPetMessage,
      cancelLabel: strings.cancel,
      deleteLabel: strings.delete,
    );
    if (choice == null || !context.mounted) return;
    try {
      await ref
          .read(mushukistanApiProvider)
          .deleteLostPet(lostPet.id, removalReason: choice.reason?.code);
      ref.read(deletedLostPetIdsProvider.notifier).state = {
        ...ref.read(deletedLostPetIdsProvider),
        lostPet.id,
      };
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(feedPostsProvider);
      ref.invalidate(profileMeProvider);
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

  Future<void> _contactOwner(
      BuildContext context, AppStrings strings, LostPetData lostPet,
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
      final inline = lostPet.ownerPhoneNumber;
      if (contact == null && inline != null) {
        contact = ContactRevealData(
          phoneNumber: inline,
          telegramUsername: lostPet.ownerTelegramUsername,
        );
      }
      contact ??= await api.revealLostPetContact(lostPet.id);
      if (mounted) setState(() => _revealed = contact);
      await api.contactLostPetOwner(lostPet.id);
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
      if (error.code == 'LOST_PET_NOT_ACTIVE') {
        ref.invalidate(lostPetDetailProvider(lostPet.id));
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

  Future<void> _openTelegram(String username) async {
    await launchUrl(
      Uri.parse('https://t.me/$username'),
      mode: LaunchMode.externalApplication,
    );
  }

  void _openMap(BuildContext context, LostPetData pet) {
    final location = pet.lastSeenLocation!;
    context.go(
      '/map?lat=${location.latitude}&lon=${location.longitude}&lostPetId=${pet.id}',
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

  void _report(LostPetData pet) {
    context.push(
      Uri(
        path: '/report',
        queryParameters: {
          'type': 'lost_pet',
          'id': widget.lostPetId,
          'label': pet.petName,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lostPetId = widget.lostPetId;
    // Back after a long time away: reload quietly (see PostDetailScreen).
    listenForStaleResume(ref, () {
      ref.invalidate(lostPetDetailProvider(lostPetId));
      ref.invalidate(lostPetCommentsProvider(lostPetId));
    });
    final lostPetAsync = ref.watch(lostPetDetailProvider(lostPetId));
    final strings = ref.watch(appStringsProvider);
    final viewerId = ref.watch(currentUserProvider)?.id;
    final loaded = lostPetAsync.valueOrNull;
    final loadedIsOwner = viewerId != null && loaded?.author?.id == viewerId;
    final viewerIsModerator =
        ref.watch(currentUserProvider)?.isModerator == true;
    final overPhoto = loaded != null &&
        MediaQuery.sizeOf(context).width < kPublicationBleedWidth;
    final pageActions = <Widget>[
      // PLAN_BATCH3B 0.3: share while the pet is still missing.
      if (loaded != null && !loaded.isResolved)
        overPhoto
            ? PublicationShareCircle(
                target: ShareTarget.lostPet,
                id: loaded.id,
                text: strings.shareLostPetText(loaded.petName),
              )
            : ShareContentButton(
                target: ShareTarget.lostPet,
                id: loaded.id,
                text: strings.shareLostPetText(loaded.petName),
              ),
      if (loaded != null)
        PublicationActionsMenu<_LostPetDetailAction>(
          tooltip: strings.postActions,
          overPhoto: overPhoto,
          entries: [
            if (!loaded.isResolved)
              PublicationMenuEntry(
                value: _LostPetDetailAction.copyLink,
                label: strings.copyLink,
                icon: Icons.link,
              ),
            if (loadedIsOwner) ...[
              PublicationMenuEntry(
                value: _LostPetDetailAction.edit,
                label: strings.editLostPet,
                icon: Icons.edit_outlined,
              ),
              // QA P23: reopening sits in this menu, away from the bottom of the screen
              // where a stray tap used to reopen it, and asks first.
              if (loaded.isResolved)
                PublicationMenuEntry(
                  value: _LostPetDetailAction.reopen,
                  label: strings.reopenLostPet,
                  icon: Icons.replay_outlined,
                ),
              PublicationMenuEntry(
                value: _LostPetDetailAction.delete,
                label: strings.deleteLostPet,
                icon: Icons.delete_outline,
                destructive: true,
              ),
            ] else ...[
              PublicationMenuEntry(
                value: _LostPetDetailAction.report,
                label: strings.report,
                icon: Icons.flag_outlined,
              ),
              // The server allows moderators to remove other users' posts.
              if (viewerIsModerator)
                PublicationMenuEntry(
                  value: _LostPetDetailAction.delete,
                  label: strings.removePostAsModerator,
                  icon: Icons.delete_outline,
                  destructive: true,
                ),
            ],
          ],
          onSelected: (action) => switch (action) {
            _LostPetDetailAction.copyLink => copyContentLink(context, ref,
                target: ShareTarget.lostPet, id: loaded.id),
            _LostPetDetailAction.report => _report(loaded),
            _LostPetDetailAction.edit => _editLostPet(loaded),
            _LostPetDetailAction.reopen => _setResolution(loaded, strings),
            _LostPetDetailAction.delete =>
              _deleteLostPet(context, strings, loaded),
          },
        ),
    ];

    // Serious mode: a missing pet is no place for stickers, the mascot or
    // jokes (docs/design/DESIGN_SYSTEM.md).
    return SeriousMode(
        child: Scaffold(
      // On phones the photo runs edge to edge and the actions float over it.
      appBar: overPhoto
          ? null
          : AppBar(
              leading: const DetailBackButton(),
              title: Text(strings.lostPet),
              actions: pageActions,
            ),
      bottomNavigationBar: loaded == null ||
              // The bar would sit on top of the keyboard while writing a comment.
              MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : _bottomBar(context, strings, loaded, isOwner: loadedIsOwner),
      body: SafeArea(
        bottom: false,
        child: _body(
          context,
          strings,
          lostPetAsync,
          photoBar:
              overPhoto ? PublicationPhotoBar(actions: pageActions) : null,
        ),
      ),
    ));
  }

  /// Contact actions for other people, "found" for the owner; nothing once
  /// the pet is found.
  Widget? _bottomBar(
    BuildContext context,
    AppStrings strings,
    LostPetData lostPet, {
    required bool isOwner,
  }) {
    final viewerId = ref.watch(currentUserProvider)?.id;
    final canContact = !lostPet.isResolved &&
        lostPet.contactAvailable &&
        lostPet.author?.id != null &&
        lostPet.author?.id != viewerId;
    if (canContact) {
      final telegram =
          _revealed?.telegramUsername ?? lostPet.ownerTelegramUsername;
      return PublicationBottomBar(
        primary: PublicationContactButton(
          icon: Icons.phone_outlined,
          label: strings.contactOwner,
          value: _revealed?.phoneNumber ?? lostPet.ownerPhoneNumber,
          onPressed: () => _contactOwner(context, strings, lostPet),
        ),
        secondary: telegram == null
            ? null
            : PublicationContactButton(
                primary: false,
                icon: Icons.alternate_email,
                label: 'Telegram',
                value: '@$telegram',
                onPressed: () => _contactOwner(
                  context,
                  strings,
                  lostPet,
                  telegram: true,
                ),
              ),
      );
    }
    if (isOwner && !lostPet.isResolved) {
      return PublicationBottomBar(
        primary: FilledButton.icon(
          // The page's main action: 56 high, as the contact button.
          style: FilledButton.styleFrom(minimumSize: const Size(64, 56)),
          onPressed:
              _statusInFlight ? null : () => _setResolution(lostPet, strings),
          icon: const Icon(Icons.check_circle_outline),
          label: Text(strings.markLostPetFound),
        ),
      );
    }
    return null;
  }

  Widget _body(
    BuildContext context,
    AppStrings strings,
    AsyncValue<LostPetData> lostPetAsync, {
    required Widget? photoBar,
  }) {
    final lostPetId = widget.lostPetId;
    final viewerId = ref.watch(currentUserProvider)?.id;
    return lostPetAsync.when(
      skipError: true,
      // Keep the page (and scroll position) while a mutation reloads it.
      skipLoadingOnReload: true,
      data: (lostPet) {
        final info = lostPet.additionalInfo?.trim();
        final isOwner = viewerId != null && lostPet.author?.id == viewerId;
        final authorId = lostPet.author?.id;
        return PublicationDetailLayout(
          commentsKey: _commentsKey,
          photoBar: photoBar,
          gallery: PublicationGallery(photoUrls: lostPet.photoUrls),
          // Red while the pet is missing; found is green.
          statusBand: lostPet.isResolved
              ? PublicationStatusBand(
                  status: AppStatus.home,
                  icon: Icons.check_circle_outline,
                  label: strings.reunitedLostPet,
                  createdAt: lostPet.createdAt,
                )
              : PublicationStatusBand(
                  status: AppStatus.lost,
                  icon: Icons.search_rounded,
                  label: strings.lostPet,
                  createdAt: lostPet.createdAt,
                ),
          details: [
            if (isOwner && !lostPet.isResolved)
              PublishedShareBanner(
                target: ShareTarget.lostPet,
                id: lostPet.id,
                text: strings.shareLostPetText(lostPet.petName),
              ),
            PublicationTitle(title: lostPet.petName, display: true),
            if (info != null && info.isNotEmpty) ...[
              const SizedBox(height: 6),
              PublicationBodyText(info),
            ],
            if (lostPet.isResolved) ...[
              const SizedBox(height: AppSpacing.md),
              PublicationCallout(
                icon: Icons.favorite_outline,
                status: AppStatus.home,
                body: strings.foundPostPrivateDetails,
              ),
            ],
            const SizedBox(height: 14),
            if (!lostPet.isResolved && lostPet.lastSeenLocation != null)
              PublicationFactRow(
                label: strings.lastSeen,
                value: strings.viewOnMap,
                onTap: () => _openMap(context, lostPet),
                last: true,
              ),
            PublicationAuthorRow(
              author: lostPet.author,
              createdAt: lostPet.createdAt,
              strings: strings,
              showDate: false,
              onAuthorTap: authorId == null
                  ? null
                  : () => context.push('/users/$authorId'),
            ),
            LikeToggle(
              target: LikeTarget.lostPet,
              id: lostPet.id,
              liked: lostPet.isLikedByMe,
              likeCount: lostPet.likeCount,
              builder: (context, like) => PublicationEngagementBar(
                strings: strings,
                liked: like.liked,
                likeCount: like.count,
                onLike: like.onPressed,
                commentCount: lostPet.commentCount,
                viewCount: liveViewCount(
                  ref,
                  PostViewCollection.lostPet,
                  lostPet.id,
                  lostPet.viewCount,
                ),
                onComments: _openComments,
              ),
            ),
          ],
          comments: CommentDeepLinkFocus(
            focus: widget.focusComments,
            ready: !widget.focusComments ||
                !ref.watch(lostPetCommentsProvider(lostPetId)).isLoading,
            child: LostPetCommentsSection(
              lostPetId: lostPetId,
              padding: EdgeInsets.zero,
            ),
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      // Gone for good (deleted, removed, hidden, blocked or unknown id):
      // explain neutrally and offer the Feed; other failures keep Retry.
      error: (error, stackTrace) =>
          isPublicationUnavailable(error, 'LOST_PET_NOT_FOUND')
              ? PublicationUnavailablePanel(strings: strings)
              : AppStatePanel(
                  icon: Icons.error_outline,
                  title: strings.lostPet,
                  message: strings.loadFailed(error),
                  action: FilledButton(
                    onPressed: () =>
                        ref.invalidate(lostPetDetailProvider(lostPetId)),
                    child: Text(strings.retry),
                  ),
                ),
    );
  }
}
