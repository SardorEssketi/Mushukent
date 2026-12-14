import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';

/// The top of a profile (design B): the avatar with the counts next to it,
/// then the name and the bio. Contacts (email, phone, Telegram) are not shown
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            onAvatarTap == null
                ? ProfileAvatar(name: name, avatarUrl: avatarUrl)
                : _EditableAvatar(
                    label: strings.changePhoto,
                    busy: avatarBusy,
                    onTap: onAvatarTap!,
                    child: ProfileAvatar(name: name, avatarUrl: avatarUrl),
                  ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final stat in stats)
                    // A long word («комментариев») gets a wider column than
                    // a short one («пост»), so every label keeps one line
                    // at full size on a 360 px phone.
                    Expanded(flex: stat.flex, child: stat),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium,
        ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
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
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.surface, width: 2),
                    ),
                    child: Icon(Icons.photo_camera_outlined,
                        size: 14, color: colors.onPrimary),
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
      backgroundColor: colors.surfaceContainer,
      child: Text(
        initials.isEmpty ? 'MU' : initials,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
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
        children: [
          Text(
            value == null ? '–' : '$value',
            maxLines: 1,
            style: theme.textTheme.titleLarge,
          ),
          // One line always: with a large system font the word shrinks to
          // the column instead of wrapping or breaking.
          FittedBox(
            fit: BoxFit.scaleDown,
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

/// A hairline list of [ProfileActionRow]s: a line above the first row and
/// between the rows, no card around them.
class ProfileLinkList extends StatelessWidget {
  const ProfileLinkList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children) ...[
            const Divider(height: 1),
            child,
          ],
        ],
      );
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

/// One publication in a profile photo grid: its photo cropped to a square,
/// or, without a photo, a neutral tile with an icon and the title.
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
    );
  }
}

/// The profile photo grid: three columns of square tiles with 2 px gaps. It
/// lays out all of its tiles and does not scroll on its own (the page does),
/// so pass a short list.
class ProfilePublicationGrid extends StatelessWidget {
  const ProfilePublicationGrid({super.key, required this.children});

  static const columns = 3;
  static const gap = 2.0;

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
