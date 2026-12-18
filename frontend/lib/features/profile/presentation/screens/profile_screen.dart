import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/navigation/settings_changes_guard.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/localization/feedback_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../auth/application/auth_controller.dart';
import '../../application/friends.dart';
import '../widgets/profile_avatar_actions.dart';
import '../widgets/profile_components.dart';
import '../widgets/profile_publications.dart';

final profileMeProvider =
    FutureProvider.autoDispose<UserProfileData>((ref) async {
  // The own friend count changes with every friend action.
  ref.watch(friendshipRevisionProvider);
  return ref.watch(mushukistanApiProvider).getMe();
});

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final profileAsync = ref.watch(profileMeProvider);
    final currentUser = ref.watch(currentUserProvider);
    final strings = ref.watch(appStringsProvider);
    final feedbackStrings = ref.watch(feedbackStringsProvider);

    Future<void> logout() async {
      if (ref.read(authControllerProvider).isBusy) return;
      if (!await confirmLeavingSettings(context, ref)) return;
      if (!context.mounted) return;
      final confirmed = await _confirmLogout(context, strings);
      if (confirmed) {
        await controller.logout();
        if (context.mounted) {
          context.go('/feed');
        }
      }
    }

    /// The page for [profile], or, while it loads, for what the session already knows about the
    /// user (UX-20): name, photo and bio, with the counts shown as dashes.
    Widget content(UserProfileData? profile) {
      final summary = ProfileSummaryCard(
        name: profile?.name ?? currentUser?.name ?? strings.unnamedUser,
        strings: strings,
        // The profile is authoritative: after removing the photo the
        // signed-in user's cached avatar must not show through. Until it
        // arrives, the session's copy is shown (UX-20).
        avatarUrl: profile == null ? currentUser?.avatarUrl : profile.avatarUrl,
        bio: profile == null ? currentUser?.bio : profile.bio,
        observationCount: profile?.observationCount,
        likesReceived: profile?.totalLikesReceived,
        commentCount: profile?.commentCount,
        onObservationsTap: () => context.push('/profile/observations'),
        onCommentsTap: () => context.push('/profile/comments'),
        onAvatarTap: profile == null
            ? null
            : () => handleProfileAvatarTap(context, ref,
                avatarUrl: profile.avatarUrl),
        avatarBusy: ref.watch(profileAvatarBusyProvider),
        friendCount: profile?.friendCount,
        onFriendsTap: () => context.push('/profile/friends'),
      );
      // The visible label is short; assistive technology hears the full name.
      Widget buttonLabel(String text, String fullName) => FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, semanticsLabel: fullName, maxLines: 1),
          );
      // White pills with a hairline on the oat board.
      final colors = Theme.of(context).colorScheme;
      final buttonStyle = FilledButton.styleFrom(
        backgroundColor: AppColors.of(context).mat,
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
        minimumSize: const Size(0, AppSizes.touch),
        textStyle: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontSize: 15, fontWeight: FontWeight.w800),
      ).merge(AppButtonStyles.small(context));
      final buttons = Row(
        children: [
          Expanded(
            child: FilledButton.tonal(
              key: const ValueKey('profile-edit-button'),
              style: buttonStyle,
              onPressed: () => context.push('/profile/edit'),
              child: buttonLabel(strings.profileEditShort, strings.editProfile),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // Saved posts are other people's posts, so they sit apart from
          // the tabs of the user's own posts.
          Expanded(
            child: FilledButton.tonal(
              key: const ValueKey('profile-saved-posts-card'),
              style: buttonStyle,
              onPressed: () => context.push('/profile/saved-posts'),
              child: buttonLabel(strings.profileSavedShort, strings.savedPosts),
            ),
          ),
        ],
      );
      final userId = profile?.id ?? currentUser?.id;
      final publications = userId == null || userId.isEmpty
          ? null
          : ProfilePublicationTabs(key: ValueKey(userId), userId: userId);
      // Everything the profile opens that is not a tab of the user's own
      // posts. Settings and Edit profile are in the header.
      final links = ProfileLinkList(
        children: [
          ProfileActionRow(
            key: const ValueKey('profile-my-activity-row'),
            icon: Icons.dynamic_feed_outlined,
            title: strings.yourActivities,
            onTap: () => context.push('/profile/activity'),
          ),
          ProfileActionRow(
            key: const ValueKey('profile-friends-row'),
            icon: Icons.people_outline,
            title: strings.friends,
            onTap: () => context.push('/profile/friends'),
          ),
          ProfileActionRow(
            icon: Icons.menu_book_outlined,
            title: strings.adoptionHelpTooltip,
            onTap: () => context.push('/adoption-guide'),
          ),
          ProfileActionRow(
            icon: Icons.rate_review_outlined,
            title: feedbackStrings.entryTitle,
            badge: feedbackStrings.beta,
            onTap: () => context.push('/profile/feedback'),
          ),
          if (profile?.isModerator == true || currentUser?.isModerator == true)
            ProfileActionRow(
              icon: Icons.admin_panel_settings_outlined,
              title: strings.moderationReports,
              onTap: () => context.push('/moderation/reports'),
            ),
          ProfileActionRow(
            key: const ValueKey('profile-donate-row'),
            icon: Icons.volunteer_activism_outlined,
            title: strings.donateToAuthor,
            onTap: () => _showDonationDialog(context, strings),
          ),
          ProfileActionRow(
            key: const ValueKey('profile-logout'),
            icon: Icons.logout_outlined,
            title: strings.logout,
            showChevron: false,
            onTap: authState.isBusy ? null : logout,
          ),
        ],
      );
      const side = EdgeInsets.symmetric(horizontal: AppSpacing.screen);
      // The oat board with the summary, the two buttons and the screen's
      // stickers (chrome only).
      final header = Padding(
        padding: side,
        child: ProfileHeaderBoard(
          stickers: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [summary, const SizedBox(height: AppSpacing.lg), buttons],
          ),
        ),
      );
      final menu = Padding(padding: side, child: links);
      return AppContentWidth(
        maxWidth: AppWidths.wide,
        child: LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= AppWidths.readable;
          if (wide) {
            return ListView(
              padding: const EdgeInsets.only(
                top: _stickerRoom,
                bottom: AppSpacing.sm,
              ),
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        const SizedBox(height: AppSpacing.lg),
                        menu,
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xl),
                  if (publications != null)
                    Expanded(flex: 6, child: publications)
                  else
                    const Spacer(flex: 6),
                ]),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.only(
              top: _stickerRoom,
              bottom: AppSpacing.xl,
            ),
            children: [
              header,
              const SizedBox(height: AppSpacing.md),
              if (publications != null) ...[
                publications,
                const SizedBox(height: AppSpacing.lg),
              ],
              menu,
            ],
          );
        }),
      );
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: AppSpacing.screen,
        // The display name is shown once, next to the avatar; the bar names
        // the screen (also the page heading for assistive technology).
        title: Text(
          strings.profile,
          maxLines: 1,
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: strings.editProfile,
            onPressed: () => context.push('/profile/edit'),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: strings.settings,
            onPressed: () => context.push('/profile/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: profileAsync.when(
        data: content,
        loading: () => currentUser == null
            ? const Center(child: CircularProgressIndicator())
            : content(null),
        error: (error, stackTrace) => AppStatePanel(
          icon: Icons.error_outline,
          title: strings.profile,
          message:
              strings.loadFailed(error, otherwise: strings.couldNotLoadProfile),
          // Logging out must stay possible when the profile cannot load.
          action: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: () => ref.invalidate(profileMeProvider),
                child: Text(strings.retry),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                key: const ValueKey('profile-logout'),
                onPressed: authState.isBusy ? null : logout,
                child: Text(strings.logout),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Room above the header board for the stickers on its top edge.
const _stickerRoom = 20.0;

Future<void> _showDonationDialog(
  BuildContext context,
  AppStrings strings,
) async {
  await showDialog<void>(
    context: context,
    builder: (context) {
      final colorScheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(strings.donateToAuthor),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.supportCardIntro),
            const SizedBox(height: AppSpacing.md),
            Text(
              strings.supportRecipient,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              strings.supportCardNumber,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: strings.supportCardNumber),
              );
              if (!context.mounted) {
                return;
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(strings.cardNumberCopied)),
              );
            },
            icon: const Icon(Icons.copy_outlined),
            label: Text(strings.copyCardNumber),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
        ],
      );
    },
  );
}

Future<bool> _confirmLogout(BuildContext context, AppStrings strings) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.confirmLogoutTitle),
      content: Text(strings.confirmLogoutMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(strings.logout),
        ),
      ],
    ),
  );

  return confirmed ?? false;
}
