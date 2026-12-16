import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/sticker.dart';

/// The oat board under the top of a profile («Соседи»): radius 24, with up
/// to two stickers on its top edge (chrome only: the own profile). The
/// stickers rise 16 px above the board, so leave that much room above it.
class ProfileHeaderBoard extends StatelessWidget {
  const ProfileHeaderBoard({
    super.key,
    required this.child,
    this.stickers = false,
  });

  final Widget child;
  final bool stickers;

  @override
  Widget build(BuildContext context) {
    final board = DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.preview),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, 18, AppSpacing.lg, AppSpacing.lg),
        child: child,
      ),
    );
    if (!stickers) return board;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        board,
        const Positioned(
          top: -16,
          right: 58,
          child: Sticker(StickerKind.paw, size: 34, angle: -8),
        ),
        const Positioned(
          top: -14,
          right: 18,
          child: Sticker(StickerKind.heart, size: 32, angle: 8),
        ),
      ],
    );
  }
}

/// The top of a profile («Соседи»): the round avatar, the name (Nunito) with
/// the counts under it, then the bio. Contacts (email, phone, Telegram) are not shown
/// here; the owner sees them in Edit profile and Settings.
class ProfileSummaryCard extends StatelessWidget {
  const ProfileSummaryCard({
    super.key,
    required this.name,
    required this.strings,
    required this.observationCount,
    required this.likesReceived,
    required this.commentCount,
    this.avatarUrl,
    this.bio,
    this.onObservationsTap,
    this.onCommentsTap,
    this.onAvatarTap,
    this.avatarBusy = false,
    this.friendCount,
    this.onFriendsTap,
  });

  final String name;
  final AppStrings strings;
  final String? avatarUrl;
  final String? bio;

  /// Null while the counts are loading: the stat shows a dash (UX-20).
  final int? observationCount;
  final int? likesReceived;
  final int? commentCount;
  final VoidCallback? onObservationsTap;
  final VoidCallback? onCommentsTap;

  /// Set on the user's own profile: the avatar opens the photo actions.
  final VoidCallback? onAvatarTap;
  final bool avatarBusy;

  /// Friends of this user, public on every profile (docs/FRIENDS.md); the
  /// line is left out while null.
  final int? friendCount;

  /// Set on the user's own profile: the count opens their friends list.
  final VoidCallback? onFriendsTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = bio?.trim();
    final stats = [
      _ProfileStat(
        value: observationCount,
        label: strings.postCountLabel(observationCount ?? 0),
        onTap: onObservationsTap,
      ),
      _ProfileStat(
        value: likesReceived,
        label: strings.likeCountLabel(likesReceived ?? 0),
        // The short word is enough next to the number; a screen reader
        // hears that these are likes the user received.
        semanticsLabel: strings.likesReceived,
      ),
      _ProfileStat(
        value: commentCount,
        label: strings.commentCountLabel(commentCount ?? 0),
        onTap: onCommentsTap,
      ),
    ];

    // The round avatar with a mat-coloured ring.
    final avatar = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.of(context).mat, width: 3),
      ),
      child: ProfileAvatar(name: name, avatarUrl: avatarUrl),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            onAvatarTap == null
                ? avatar
                : _EditableAvatar(
                    label: strings.changePhoto,
                    busy: avatarBusy,
                    onTap: onAvatarTap!,
                    child: avatar,
                  ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final stat in stats)
                        // A long word («комментариев») gets a wider column
                        // than a short one («пост»), so every label keeps
                        // one line on a 360 px phone.
                        Expanded(flex: stat.flex, child: stat),
                    ],
                  ),
                  if (friendCount != null)
                    _FriendCountLine(
                      label: strings.friendCount(friendCount!),
                      onTap: onFriendsTap,
                    ),
                ],
              ),
            ),
          ],
        ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.of(context).bodyText,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

/// "12 friends" under the counters; a link to the list on the own profile.
class _FriendCountLine extends StatelessWidget {
  const _FriendCountLine({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onTap == null
        ? AppColors.of(context).bodyText
        : theme.colorScheme.onSurface;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.people_outline, size: 18, color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: onTap == null ? FontWeight.w500 : FontWeight.w700,
            ),
          ),
        ),
        if (onTap != null) Icon(Icons.chevron_right, size: 18, color: color),
      ],
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: onTap == null
          ? Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: content,
            )
          : Semantics(
              button: true,
              child: InkWell(
                key: const ValueKey('profile-friend-count'),
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppRadii.badge),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppSizes.touch),
                  child: content,
                ),
              ),
            ),
    );
  }
}

/// The own-profile avatar: tappable, with a small camera badge.
class _EditableAvatar extends StatelessWidget {
  const _EditableAvatar({
    required this.label,
    required this.busy,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool busy;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final appColors = AppColors.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: ProfileAvatar.defaultSize,
          height: ProfileAvatar.defaultSize,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              child,
              if (busy)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: appColors.photoScrim,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: appColors.onPhotoScrim),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('profile-avatar-button'),
                    onTap: busy ? null : onTap,
                  ),
                ),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: IgnorePointer(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: colors.surfaceContainer, width: 3),
                    ),
                    child: Icon(Icons.photo_camera_outlined,
                        size: 15, color: colors.onPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    this.size = defaultSize,
  });

  /// The profile header avatar in design B.
  static const defaultSize = 80.0;

  final String name;
  final String? avatarUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final parts =
        name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
    final initials = parts.take(2).map((part) => part[0]).join().toUpperCase();
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: AppColors.of(context).activePill,
      // Big Nunito initials, shrunk to fit with a large system font.
      child: Padding(
        padding: EdgeInsets.all(size * 0.16),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initials.isEmpty ? 'MU' : initials,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: size * 0.4,
                  fontWeight: FontWeight.w900,
                  color: colors.onSurface,
                ),
          ),
        ),
      ),
    );
    final url = avatarUrl?.trim();
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: AppRemoteImage(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

/// One count in the profile header: the number over a short, lower-case
/// noun on one line. A count that opens a list ([onTap]) is a button for
/// assistive technology.
class _ProfileStat extends StatelessWidget {
  const _ProfileStat({
    required this.value,
    required this.label,
    this.semanticsLabel,
    this.onTap,
  });

  /// Null while loading.
  final int? value;
  final String label;

  /// What a screen reader hears instead of [label], when the short visible
  /// word leaves something out.
  final String? semanticsLabel;
  final VoidCallback? onTap;

  /// The share of the row this stat takes: by the length of its word.
  int get flex => label.trim().length.clamp(6, 12);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.xs,
        horizontal: AppSpacing.xxs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value == null ? '–' : '$value',
            maxLines: 1,
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
          // One line always: with a large system font the word shrinks to
          // the column instead of wrapping or breaking.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              label,
              maxLines: 1,
              semanticsLabel: semanticsLabel,
              style: labelStyle,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.photo),
        child: content,
      ),
    );
  }
}

class ProfileSectionHeading extends StatelessWidget {
  const ProfileSectionHeading({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child:
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            if (action != null) action!,
          ],
        ),
      );
}

/// A grouped menu of [ProfileActionRow]s («Соседи»): one white mat card,
/// radius 22, with hairlines between the rows.
class ProfileLinkList extends StatelessWidget {
  const ProfileLinkList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(context).colorScheme.outlineVariant;
    return Material(
      color: AppColors.of(context).mat,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.mattedCard),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) Divider(height: 1, thickness: 1, color: line),
            child,
          ],
        ],
      ),
    );
  }
}

class ProfileActionRow extends StatelessWidget {
  const ProfileActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.badge,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;

  /// Null disables the row.
  final VoidCallback? onTap;

  /// Optional short label (for example "Beta") shown before the chevron.
  final String? badge;

  /// False for a row that acts in place instead of opening a page (Log out).
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chevron =
        Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant);
    return ListTile(
      minTileHeight: 56,
      shape: const RoundedRectangleBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
      leading: Icon(icon),
      title: Text(title),
      trailing: badge == null
          ? (showChevron ? chevron : null)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(AppRadii.badge),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    child: Text(
                      badge!,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ),
                if (showChevron) ...[
                  const SizedBox(width: AppSpacing.xs),
                  chevron,
                ],
              ],
            ),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}

/// One publication in a profile photo grid («Соседи»): its photo cropped to
/// a square on a white mat (radius 18, photo 15), or, without a photo, a
/// neutral tile with an icon and the title. Nothing playful is drawn on it.
class ProfilePublicationTile extends StatelessWidget {
  const ProfilePublicationTile({
    super.key,
    required this.title,
    required this.onTap,
    this.photoUrl,
    this.icon = Icons.pets_outlined,
  });

  final String title;
  final String? photoUrl;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: colors.onSurfaceVariant),
            const SizedBox(height: AppSpacing.xs),
            Flexible(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final url = photoUrl?.trim();
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).mat,
          borderRadius: BorderRadius.circular(AppRadii.mattedPhoto),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: ClipRRect(
            borderRadius:
                BorderRadius.circular(ProfilePublicationGrid.photoRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (url == null || url.isEmpty)
                  placeholder
                else
                  AppRemoteImage(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => placeholder,
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The profile photo grid: three columns of square matted tiles with 8 px
/// gaps. It lays out all of its tiles and does not scroll on its own (the
/// page does), so pass a short list.
class ProfilePublicationGrid extends StatelessWidget {
  const ProfilePublicationGrid({super.key, required this.children});

  static const columns = 3;
  static const gap = 8.0;

  /// The photo inside the 3 px mat of a radius 18 tile.
  static const photoRadius = 15.0;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final side =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var start = 0; start < children.length; start += columns)
              Padding(
                padding: EdgeInsets.only(top: start == 0 ? 0 : gap),
                child: SizedBox(
                  height: side,
                  child: Row(
                    children: [
                      for (var column = 0; column < columns; column++) ...[
                        if (column > 0) const SizedBox(width: gap),
                        Expanded(
                          child: start + column < children.length
                              ? children[start + column]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      });
}
