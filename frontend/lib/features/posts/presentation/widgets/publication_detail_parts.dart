import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/share/content_share.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/serious_mode.dart';
import '../../../feed/presentation/widgets/feed_card_parts.dart';

/// Shared building blocks for the Post, Lost Pet and Rehoming detail screens.
///
/// Every publication reads the same way: media, status or author, title and
/// text, facts, engagement, then discussion; contact and owner actions sit in
/// a bar pinned to the bottom. Type-specific content is composed by each
/// screen from these parts.

/// Viewport width at which media moves beside the content.
const double kPublicationSplitWidth = 960;

/// Below this width media runs edge to edge.
const double kPublicationBleedWidth = 560;

/// Phone: full-bleed media, then content, then discussion. Tablet: the same,
/// in a bounded column. Desktop: media beside the summary, with the
/// discussion under the summary in the same column, so it shares the page
/// grid and the comment field shows on first view.
class PublicationDetailLayout extends StatelessWidget {
  const PublicationDetailLayout({
    super.key,
    required this.gallery,
    required this.details,
    required this.comments,
    this.commentsKey,
    this.photoBar,
    this.statusBand,
  });

  final Widget gallery;

  /// The full-width status band under the photo of a serious page (lost
  /// pet, cat needs help): [PublicationStatusBand].
  final Widget? statusBand;

  /// Round buttons over the top of the full-bleed photo on phones
  /// ([PublicationPhotoBar]); the page then has no app bar.
  final Widget? photoBar;
  final List<Widget> details;
  final Widget comments;
  final GlobalKey? commentsKey;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final split = width >= kPublicationSplitWidth;
    final bleed = width < kPublicationBleedWidth;
    final commentsBlock = KeyedSubtree(key: commentsKey, child: comments);
    final band = statusBand;
    // Beside or inside the column the band is a rounded strip under the
    // photo; on phones it runs edge to edge.
    Widget media(Widget photo, {required bool edgeToEdge}) => band == null
        ? photo
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              photo,
              if (edgeToEdge)
                band
              else
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.photo),
                    child: band,
                  ),
                ),
            ],
          );
    final detailColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: details,
    );

    if (split) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          AppSpacing.huge,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppWidths.wide),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: media(gallery, edgeToEdge: false),
                ),
                const SizedBox(width: AppSpacing.xxl),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      detailColumn,
                      const SizedBox(height: AppSpacing.xl),
                      commentsBlock,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final gutter = width < AppWidths.compact ? AppSpacing.lg : AppSpacing.xl;
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppWidths.readable),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: bleed
                    ? EdgeInsets.zero
                    : EdgeInsets.fromLTRB(gutter, AppSpacing.sm, gutter, 0),
                child: media(
                  photoBar == null
                      ? gallery
                      : Stack(
                          children: [
                            gallery,
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: photoBar!,
                            ),
                          ],
                        ),
                  edgeToEdge: bleed,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, AppSpacing.lg, gutter, 0),
                child: detailColumn,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    gutter, AppSpacing.xl, gutter, AppSpacing.huge),
                child: commentsBlock,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Swipeable media with a counter and arrows.
///
/// The photo is cropped to fill the frame (design B): full width on phones,
/// a rounded photo inside the column on wider screens.
class PublicationGallery extends StatefulWidget {
  const PublicationGallery({super.key, required this.photoUrls});

  final List<String> photoUrls;

  @override
  State<PublicationGallery> createState() => _PublicationGalleryState();
}

class _PublicationGalleryState extends State<PublicationGallery> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int delta) {
    final next = (_index + delta).clamp(0, widget.photoUrls.length - 1);
    _controller.animateToPage(
      next,
      duration: AppMotion.of(context, const Duration(milliseconds: 220)),
      curve: AppMotion.curve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final count = widget.photoUrls.length;
    final split = size.width >= kPublicationSplitWidth;
    final bleed = size.width < kPublicationBleedWidth;
    // Square beside the summary and edge to edge on phones, 4:3 in the
    // tablet column.
    final aspect = split || bleed ? 1.0 : 4 / 3;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: size.height * 0.62),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(bleed ? 0 : AppRadii.card),
        child: AspectRatio(
          aspectRatio: aspect,
          child: ColoredBox(
            color: colors.surfaceContainer,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Same rule as the feed cards: only touch swipes change
                // photos, so a trackpad scroll moves the page (arrows on
                // desktop).
                ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    dragDevices: feedMediaDragDevices,
                  ),
                  child: LayoutBuilder(builder: (context, constraints) {
                    // Whole photo over a blurred copy of itself, as in the
                    // Feed: never cropped. Both share one decode for [box].
                    final box = constraints.biggest;
                    return PageView.builder(
                      controller: _controller,
                      itemCount: count,
                      onPageChanged: (value) => setState(() => _index = value),
                      itemBuilder: (context, index) => GalleryScrollToPage(
                        child: Stack(fit: StackFit.expand, children: [
                          FeedPhotoBackdrop(
                              url: widget.photoUrls[index], box: box),
                          AppRemoteImage(
                            widget.photoUrls[index],
                            fit: BoxFit.contain,
                            width: box.width,
                            height: box.height,
                            errorBuilder: (context, error, stackTrace) =>
                                Center(
                              child: Icon(
                                Icons.image_not_supported_outlined,
                                size: 48,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ]),
                      ),
                    );
                  }),
                ),
                if (count > 1) ...[
                  Positioned(
                    right: AppSpacing.md,
                    bottom: AppSpacing.md,
                    child: PhotoCounter(label: '${_index + 1} / $count'),
                  ),
                  // Arrows at every width (like the feed cards): only touch
                  // swipes page the gallery, so mouse and trackpad users on
                  // narrow windows or tablets need them too.
                  Positioned(
                    left: AppSpacing.sm,
                    top: 0,
                    bottom: 0,
                    child: _GalleryArrow(
                      icon: Icons.chevron_left_rounded,
                      previous: true,
                      onPressed: _index == 0 ? null : () => _move(-1),
                    ),
                  ),
                  Positioned(
                    right: AppSpacing.sm,
                    top: 0,
                    bottom: 0,
                    child: _GalleryArrow(
                      icon: Icons.chevron_right_rounded,
                      previous: false,
                      onPressed: _index == count - 1 ? null : () => _move(1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryArrow extends ConsumerWidget {
  const _GalleryArrow({
    required this.icon,
    required this.previous,
    required this.onPressed,
  });

  final IconData icon;
  final bool previous;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Center(
      child: CircleIconButton(
        size: 36,
        icon: icon,
        onPressed: onPressed,
        // QA P21: screen readers announced the arrows with no name.
        tooltip: previous ? strings.previousPhoto : strings.nextPhoto,
      ),
    );
  }
}

/// The round paper-white buttons over the full-bleed photo on phones: Back on
/// the left, the page actions (share, menu) on the right.
class PublicationPhotoBar extends StatelessWidget {
  const PublicationPhotoBar({super.key, this.actions = const []});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PublicationBackCircle(),
          const Spacer(),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.xs),
            actions[i],
          ],
        ],
      ),
    );
  }
}

/// [DetailBackButton] as a round button over the photo: Back when a page is
/// underneath, otherwise the tab this page belongs to.
class PublicationBackCircle extends StatelessWidget {
  const PublicationBackCircle({super.key});

  @override
  Widget build(BuildContext context) {
    return CircleIconButton(
      icon: Icons.arrow_back_ios_new_rounded,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () {
        if (ModalRoute.of(context)?.canPop ?? false) {
          Navigator.maybePop(context);
        } else {
          goToParentTab(context);
        }
      },
    );
  }
}

/// [ShareContentButton] as a round button over the photo.
class PublicationShareCircle extends ConsumerWidget {
  const PublicationShareCircle({
    super.key,
    required this.target,
    required this.id,
    required this.text,
  });

  final ShareTarget target;
  final String id;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Builder(
      builder: (buttonContext) => CircleIconButton(
        key: const ValueKey('share-content'),
        icon: Icons.ios_share_rounded,
        tooltip: strings.share,
        onPressed: () => shareContent(buttonContext, ref,
            target: target, id: id, text: text),
      ),
    );
  }
}

/// Avatar, name (opens the public profile) and date on one compact row.
class PublicationAuthorRow extends StatelessWidget {
  const PublicationAuthorRow({
    super.key,
    required this.author,
    required this.createdAt,
    required this.strings,
    required this.onAuthorTap,
    this.isEdited = false,
    this.showDate = true,
  });

  final PostAuthorData? author;
  final DateTime createdAt;
  final AppStrings strings;
  final VoidCallback? onAuthorTap;
  final bool isEdited;

  /// False where the date already stands next to the status badge.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = author?.name?.trim().isNotEmpty == true
        ? author!.name!.trim()
        : strings.anonymous;
    final date =
        MaterialLocalizations.of(context).formatMediumDate(createdAt.toLocal());
    return Semantics(
      container: true,
      button: onAuthorTap != null,
      label: showDate ? '$name, $date' : name,
      excludeSemantics: true,
      child: InkWell(
        onTap: onAuthorTap,
        borderRadius: BorderRadius.circular(AppRadii.photo),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              _AuthorAvatar(name: name, avatarUrl: author?.avatarUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(height: 1.25),
                    ),
                    if (showDate || isEdited)
                      Text(
                        [
                          if (showDate) date,
                          if (isEdited) strings.edited,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 14,
                          height: 1.25,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuthorAvatar extends StatelessWidget {
  const _AuthorAvatar({required this.name, this.avatarUrl});

  static const _size = 32.0;

  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final fallback = Container(
      width: _size,
      height: _size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
    final url = avatarUrl?.trim();
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: AppRemoteImage(
        url,
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

/// The status badge with the publication date next to it.
class PublicationStatusLine extends StatelessWidget {
  const PublicationStatusLine({
    super.key,
    required this.badge,
    required this.createdAt,
  });

  final Widget badge;
  final DateTime createdAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date =
        MaterialLocalizations.of(context).formatMediumDate(createdAt.toLocal());
    return Row(
      children: [
        Flexible(child: badge),
        const SizedBox(width: AppSpacing.sm),
        Text(
          date,
          maxLines: 1,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Serious mode's status band: full width under the photo of a lost-pet or
/// needs-help page, in the solid status colour, with the icon, the status
/// word and the publication date. Lost is red with white text (4.8:1), help
/// amber with ink text (8.4:1), found green with white text (5.0:1). Straight
/// and plain: nothing playful sits on or next to it.
class PublicationStatusBand extends StatelessWidget {
  const PublicationStatusBand({
    super.key,
    required this.status,
    required this.icon,
    required this.label,
    required this.createdAt,
  });

  final AppStatus status;
  final IconData icon;

  /// The status word ("Lost pet"); shown in capitals, read as written.
  final String label;
  final DateTime createdAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = AppColors.of(context).tone(status);
    final date =
        MaterialLocalizations.of(context).formatMediumDate(createdAt.toLocal());
    final word = theme.textTheme.titleSmall?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.4,
      height: 1.2,
      color: tone.onSolid,
    );
    return Container(
      key: const ValueKey('publication-status-band'),
      color: tone.solid,
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: 10,
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: tone.onSolid),
          const SizedBox(width: 10),
          // One line at any width: a long word («MUSHUKKA YORDAM KERAK» at
          // 390 dp) shrinks a little instead of wrapping and growing the band.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                label.toUpperCase(),
                semanticsLabel: label,
                maxLines: 1,
                style: word,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            date,
            maxLines: 1,
            style: word?.copyWith(fontSize: 14, letterSpacing: 0),
          ),
        ],
      ),
    );
  }
}

/// The publication's name. [display] is the large name at the top of a
/// detail page (the pet's or cat's name).
class PublicationTitle extends StatelessWidget {
  const PublicationTitle({
    super.key,
    required this.title,
    this.display = false,
  });

  final String title;
  final bool display;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      header: true,
      child: Text(
        title,
        style: display ? text.displaySmall : text.titleLarge,
      ),
    );
  }
}

/// Long text of a publication (Ink 2).
class PublicationBodyText extends StatelessWidget {
  const PublicationBodyText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            height: 1.45,
            color: AppColors.of(context).bodyText,
          ),
    );
  }
}

/// A tinted note for the information that matters most (help needed,
/// resolved status), in the publication's status colour.
class PublicationCallout extends StatelessWidget {
  const PublicationCallout({
    super.key,
    required this.icon,
    required this.status,
    required this.body,
    this.title,
  });

  final IconData icon;
  final AppStatus status;
  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = AppColors.of(context).tone(status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: tone.onTint, size: 22),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text(
                      title!,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: tone.onTint),
                    ),
                  if (title != null) const SizedBox(height: AppSpacing.xs),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of the hairline fact list: muted label, semibold value, a chevron
/// when it opens something. Looks like the shared `DetailRow`, but when the
/// label and the value do not fit on one line the value moves under the
/// label, so neither is squeezed into a narrow wrapping column. A row without
/// a value is a plain link.
class PublicationFactRow extends StatelessWidget {
  const PublicationFactRow({
    super.key,
    required this.label,
    this.value,
    this.onTap,
    this.last = false,
  });

  final String label;
  final String? value;
  final VoidCallback? onTap;

  /// Draws the closing hairline under the last row of a list.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = BorderSide(color: scheme.outlineVariant);
    final row = Container(
      constraints: BoxConstraints(minHeight: onTap == null ? 0 : 48),
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(top: line, bottom: last ? line : BorderSide.none),
      ),
      child: Row(
        children: [
          Expanded(
            child: value == null
                ? Text(
                    label,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  )
                // Label left and value right on one line when both fit,
                // otherwise the value on its own line under the label.
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.lg,
                    runSpacing: 2,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      Text(
                        value!,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: scheme.onSurface,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// A contact action of the bottom bar. The value, such as a phone number, is
/// shown under the label so people see what they will call.
class PublicationContactButton extends StatelessWidget {
  const PublicationContactButton({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    required this.onPressed,
    this.primary = true,
  });

  final IconData icon;
  final String label;

  /// Shown under the label (the phone number or handle); null when the viewer may not see it yet.
  final String? value;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Explicit text styles override the button's foreground, so the label and the number must
    // take the foreground colour themselves; otherwise dark text sits on the primary fill.
    final foreground =
        primary ? theme.colorScheme.onPrimary : theme.colorScheme.primary;
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // Nunito, as every button.
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: value == null ? 16 : 15,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: foreground,
                ),
              ),
              if (value != null)
                Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.2,
                    color: foreground,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    // The themed pill, 52 high; on a serious page (lost pet) the main
    // contact is a 56 high ink button. It grows with large system fonts.
    final style = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 6),
      ),
      minimumSize: SeriousMode.of(context)
          ? const WidgetStatePropertyAll(Size(64, 56))
          : null,
    );
    return primary
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : OutlinedButton(onPressed: onPressed, style: style, child: child);
  }
}

/// The bar pinned to the bottom of a detail page, with a hairline on top: one
/// primary action and, at most, one secondary action beside it. On narrow
/// screens two actions stack, the primary one first, so long labels fit.
class PublicationBottomBar extends StatelessWidget {
  const PublicationBottomBar({
    super.key,
    required this.primary,
    this.secondary,
  });

  final Widget primary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppWidths.compact),
              child: LayoutBuilder(builder: (context, constraints) {
                final second = secondary;
                if (second == null) {
                  return SizedBox(width: double.infinity, child: primary);
                }
                if (constraints.maxWidth < 440) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      primary,
                      const SizedBox(height: AppSpacing.sm),
                      second,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: second),
                    const SizedBox(width: 10),
                    Expanded(child: primary),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Flat counts row above the discussion: an optional like toggle, a comments
/// shortcut, the view count and an optional link (the map). A hairline under
/// it opens the discussion. All targets share size, icon and type scale.
class PublicationEngagementBar extends StatelessWidget {
  const PublicationEngagementBar({
    super.key,
    required this.strings,
    required this.commentCount,
    required this.onComments,
    this.liked = false,
    this.likeCount,
    this.onLike,
    this.viewCount,
    this.trailing,
  });

  final AppStrings strings;
  final int commentCount;

  /// Null hides the view counter.
  final int? viewCount;
  final VoidCallback onComments;

  /// Null hides the like action. Every publication page shows it; Forum topics have their own
  /// page.
  final int? likeCount;
  final bool liked;
  final VoidCallback? onLike;

  /// A link at the end of the row, such as [PublicationInlineLink].
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        // The link drops to its own line when large counts, a long
        // translation or a large system font leave no room beside them.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // The targets keep their padding; shift them so the first icon
            // lines up with the text above.
            Transform.translate(
              offset: const Offset(-10, 0),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (likeCount != null)
                    _EngagementButton(
                      icon: liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_outline_rounded,
                      count: likeCount!,
                      label: liked ? strings.unlike : strings.like,
                      // The accent is a fill only: the heart, never the number.
                      color: liked ? AppColors.of(context).accent : null,
                      selected: liked,
                      onPressed: onLike,
                    ),
                  _EngagementButton(
                    icon: Icons.mode_comment_outlined,
                    count: commentCount,
                    label: strings.comments,
                    onPressed: onComments,
                  ),
                  if (viewCount != null)
                    _ViewCount(label: strings.views, count: viewCount!),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// An ink text link inside a row ("На карте").
class PublicationInlineLink extends StatelessWidget {
  const PublicationInlineLink({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            // Icon and label, as on the feed card.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.map_outlined, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewCount extends StatelessWidget {
  const _ViewCount({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Tooltip(
      message: label,
      // The label below already names the count (see FeedViewCount).
      excludeFromSemantics: true,
      child: Semantics(
        label: '$label: $count',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.visibility_outlined,
                  size: 22, color: colors.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _EngagementButton extends StatelessWidget {
  const _EngagementButton({
    required this.icon,
    required this.count,
    required this.label,
    required this.onPressed,
    this.color,
    this.selected = false,
  });

  final IconData icon;
  final int count;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label, $count',
        excludeSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: color ?? colors.onSurface),
                  const SizedBox(width: 6),
                  Text(
                    '$count',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One entry of the contextual overflow menu.
class PublicationMenuEntry<T> {
  const PublicationMenuEntry({
    required this.value,
    required this.label,
    required this.icon,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool destructive;
}

/// Overflow menu of the app bar, or ([overPhoto]) a round paper-white button
/// over the photo. Renders nothing when the viewer has no actions, so callers
/// only list actions the viewer is permitted to perform.
class PublicationActionsMenu<T> extends StatelessWidget {
  const PublicationActionsMenu({
    super.key,
    required this.tooltip,
    required this.entries,
    required this.onSelected,
    this.overPhoto = false,
  });

  final String tooltip;
  final List<PublicationMenuEntry<T>> entries;
  final ValueChanged<T> onSelected;

  /// Draws the button as a round paper-white button, next to
  /// [PublicationShareCircle].
  final bool overPhoto;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      onSelected: onSelected,
      style: overPhoto
          ? IconButton.styleFrom(
              backgroundColor: colors.surface,
              foregroundColor: colors.onSurface,
              fixedSize: const Size.square(44),
              minimumSize: const Size.square(44),
              padding: EdgeInsets.zero,
              iconSize: 20,
              tapTargetSize: MaterialTapTargetSize.padded,
            )
          : null,
      itemBuilder: (context) => [
        for (final entry in entries) ...[
          if (entry.destructive && entries.first != entry)
            const PopupMenuDivider(),
          PopupMenuItem<T>(
            value: entry.value,
            child: Row(
              children: [
                Icon(
                  entry.icon,
                  size: 20,
                  color: entry.destructive ? colors.error : null,
                ),
                const SizedBox(width: AppSpacing.md),
                Flexible(
                  child: Text(
                    entry.label,
                    style: entry.destructive
                        ? TextStyle(color: colors.error)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
