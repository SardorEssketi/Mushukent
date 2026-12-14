import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../posts/application/post_view_recorder.dart';

/// Side padding shared by the Feed header, filters and post text, so they all
/// align on one edge.
double feedGutter(BuildContext context) => AppSpacing.screen;

/// Without the navigation rail (phones, narrow windows) posts run edge to
/// edge: the photo spans the full width and only the text keeps the gutter.
/// Beside the rail a post sits inside the centred column and its photo gets
/// rounded corners.
bool feedIsFullBleed(BuildContext context) =>
    !AppBreakpoints.isMedium(MediaQuery.sizeOf(context).width);

/// Inset of a post's text and actions from the post's own edge.
double feedCardInset(BuildContext context) =>
    feedIsFullBleed(context) ? AppSpacing.screen : 0;

/// Inset of the title and text under the actions row.
EdgeInsets feedBodyPadding(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: feedCardInset(context));

/// Inset of the actions row. Its targets carry their own padding (10px before
/// the first icon, 12px around the last), so the icons end on the gutter.
EdgeInsets feedActionsPadding(BuildContext context) {
  final inset = feedCardInset(context);
  return EdgeInsets.fromLTRB(
    math.max(0, inset - 10),
    AppSpacing.xs,
    math.max(0, inset - AppSpacing.md),
    0,
  );
}

/// A post in the Feed: no frame, border or shadow. The whole post opens the
/// publication; its children are laid out edge to edge.
class FeedCardFrame extends StatelessWidget {
  const FeedCardFrame({
    super.key,
    required this.onTap,
    required this.children,
  });

  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class FeedAuthorHeader extends StatelessWidget {
  const FeedAuthorHeader({
    super.key,
    required this.author,
    required this.createdAt,
    required this.strings,
    required this.onAuthorTap,
    this.trailing,
    this.meta,
  });

  final PostAuthorData? author;
  final DateTime createdAt;
  final AppStrings strings;
  final VoidCallback? onAuthorTap;

  /// Shown at the top right of the card, e.g. the card's "more" menu.
  final Widget? trailing;

  /// Shown after the date on the muted line, e.g. the view count.
  final Widget? meta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(height: 1.25);
    final inset = feedCardInset(context);
    final name = author?.name?.trim().isNotEmpty == true
        ? author!.name!.trim()
        : strings.anonymous;
    final date =
        MaterialLocalizations.of(context).formatMediumDate(createdAt.toLocal());
    return Padding(
      // The menu button carries 12px of its own padding, so its dots end on
      // the gutter.
      padding: EdgeInsetsDirectional.fromSTEB(
        inset,
        AppSpacing.xs,
        math.max(0, inset - AppSpacing.md),
        AppSpacing.xs,
      ),
      child: Row(children: [
        InkWell(
          onTap: onAuthorTap,
          customBorder: const CircleBorder(),
          child: FeedAuthorAvatar(name: name, avatarUrl: author?.avatarUrl),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: onAuthorTap,
                borderRadius: BorderRadius.circular(AppRadii.badge),
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(height: 1.25),
                  ),
                ),
              ),
              Row(children: [
                Flexible(
                  // A tap here opens the author like the name above, which
                  // is the button assistive technology hears. The date and
                  // [meta] stay part of the post's own description.
                  child: GestureDetector(
                    onTap: onAuthorTap,
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Text(
                        date,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ),
                  ),
                ),
                if (meta != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: ExcludeSemantics(child: Text(' · ', style: muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: meta!,
                  ),
                ],
              ]),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// The 32px author photo; without one, the initial on a grey circle.
class FeedAuthorAvatar extends StatelessWidget {
  const FeedAuthorAvatar({super.key, required this.name, this.avatarUrl});

  static const size = 32.0;

  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: colors.surfaceContainer,
      child: Text(
        initial,
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
          height: 1,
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

// Pointer kinds that may swipe between a card's photos (see [FeedMedia]).
const feedMediaDragDevices = <PointerDeviceKind>{
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// Wraps a gallery page so mouse-wheel and trackpad scrolling over a photo
/// scrolls the page vertically instead of moving the horizontal gallery.
///
/// In browsers a trackpad scroll arrives as wheel events; the innermost
/// scrollable (the gallery) would claim any event with a small sideways part
/// and the feed would stop scrolling. This sits inside the gallery, so it is
/// asked first and hands the vertical part to the nearest vertical scroll.
/// Photos change with the arrow buttons (or a touch swipe).
class GalleryScrollToPage extends StatelessWidget {
  const GalleryScrollToPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        final page = Scrollable.maybeOf(context, axis: Axis.vertical);
        GestureBinding.instance.pointerSignalResolver.register(event, (event) {
          final dy = (event as PointerScrollEvent).scrollDelta.dy;
          if (page == null || dy == 0) return;
          page.position.pointerScroll(dy);
        });
      },
      child: child,
    );
  }
}

class FeedMedia extends StatefulWidget {
  const FeedMedia({
    super.key,
    required this.photoUrl,
    required this.photoUrls,
    required this.strings,
    this.thumbUrl,
    this.badge,
  });

  final String photoUrl;
  final String? thumbUrl;
  final List<String> photoUrls;
  final AppStrings strings;

  /// The status of the post ([FeedStatusBadge]), drawn over the top-left
  /// corner of the photo so it reads before anything else.
  final Widget? badge;

  @override
  State<FeedMedia> createState() => _FeedMediaState();
}

class _FeedMediaState extends State<FeedMedia> {
  final PageController _controller = PageController();
  int _index = 0;

  /// The first photo is the 480px thumbnail on phones (data cost). Beside
  /// the navigation rail the frame is wider than the thumbnail, which looked
  /// soft there, so [useThumb] is false and the full photo is shown.
  List<String> _photos({required bool useThumb}) {
    final urls =
        widget.photoUrls.where((url) => url.trim().isNotEmpty).toList();
    if (urls.isEmpty) urls.add(widget.photoUrl);
    final thumb = widget.thumbUrl?.trim();
    if (useThumb && thumb != null && thumb.isNotEmpty) urls[0] = thumb;
    return urls;
  }

  int _count = 1;

  @override
  void didUpdateWidget(covariant FeedMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl != widget.photoUrl ||
        oldWidget.photoUrls != widget.photoUrls) {
      _index = 0;
      if (_controller.hasClients) _controller.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int delta) {
    final next = (_index + delta).clamp(0, _count - 1);
    _controller.animateToPage(
      next,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fullBleed = feedIsFullBleed(context);
    final photos = _photos(useThumb: fullBleed);
    _count = photos.length;
    return LayoutBuilder(builder: (context, constraints) {
      // The API has no photo dimensions, so the frame is fixed (no layout
      // shift when images arrive): square on phones, height-capped on wider
      // layouts. Photos are cropped to fill it.
      final height = math.min(
          constraints.maxWidth * (fullBleed ? 1.0 : 0.6), feedMediaMaxHeight);
      final media = SizedBox(
        key: const ValueKey('feed-media'),
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          // Only touch swipes change photos. Trackpad (and mouse) drags are
          // left to the feed: a two-finger scroll on a laptop trackpad that
          // drifts sideways otherwise flipped photos instead of scrolling the
          // page. On desktop the arrow buttons switch photos.
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: feedMediaDragDevices,
            ),
            child: PageView.builder(
              controller: _controller,
              itemCount: photos.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) => GalleryScrollToPage(
                child: ColoredBox(
                  color: colors.surfaceContainer,
                  // Decoded for the frame (APP-04): a cropped photo is kept
                  // large enough to cover it, see [remoteImageDecodeSize].
                  child: AppRemoteImage(
                    photos[index],
                    fit: BoxFit.cover,
                    width: constraints.maxWidth,
                    height: height,
                    errorBuilder: (_, __, ___) => Center(
                      child: Icon(Icons.image_not_supported_outlined,
                          size: 36, color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (photos.length > 1) ...[
            PositionedDirectional(
              start: AppSpacing.md,
              bottom: AppSpacing.md,
              child: Semantics(
                label:
                    '${widget.strings.photos}: ${_index + 1}/${photos.length}',
                child: PhotoCounter(
                  label: '${_index + 1} / ${photos.length}',
                ),
              ),
            ),
            if (_index > 0)
              Positioned(
                left: AppSpacing.sm,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _GalleryArrow(
                    icon: Icons.chevron_left,
                    tooltip: widget.strings.previousPhoto,
                    onPressed: () => _move(-1),
                  ),
                ),
              ),
            if (_index < photos.length - 1)
              Positioned(
                right: AppSpacing.sm,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _GalleryArrow(
                    icon: Icons.chevron_right,
                    tooltip: widget.strings.nextPhoto,
                    onPressed: () => _move(1),
                  ),
                ),
              ),
          ],
          if (widget.badge != null)
            PositionedDirectional(
              top: AppSpacing.md,
              start: AppSpacing.md,
              // Leaves room for the corner on the other side; taps and
              // swipes go through to the photo.
              end: AppSpacing.md,
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: widget.badge,
                ),
              ),
            ),
        ]),
      );
      if (fullBleed) return media;
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: media,
      );
    });
  }
}

/// Tallest photo frame of a feed post.
const feedMediaMaxHeight = 420.0;

class _GalleryArrow extends StatelessWidget {
  const _GalleryArrow({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // A 36px disc keeps the control light over the photo; the padded tap
    // target still gives a 48px hit area.
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
      style: IconButton.styleFrom(
        backgroundColor: colors.surface.withValues(alpha: 0.88),
        foregroundColor: colors.onSurface,
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
  }
}

enum FeedKind { needsHelp, lostPet, rehoming }

/// The status a [FeedKind] is shown with.
AppStatus feedKindStatus(FeedKind kind) => switch (kind) {
      FeedKind.needsHelp => AppStatus.help,
      FeedKind.lostPet => AppStatus.lost,
      FeedKind.rehoming => AppStatus.home,
    };

IconData feedKindIcon(FeedKind kind) => switch (kind) {
      FeedKind.needsHelp => Icons.warning_amber_rounded,
      FeedKind.lostPet => Icons.search_rounded,
      FeedKind.rehoming => Icons.home_outlined,
    };

/// The status of a feed post (lost, needs help, looking for a home) on its
/// photo: a short word with its icon on the solid status colour, so it reads
/// over any photo in both themes. Badge shape as [StatusBadge]: 26 high,
/// radius 6, 12px bold uppercase.
class FeedStatusBadge extends StatelessWidget {
  const FeedStatusBadge({
    super.key,
    required this.kind,
    required this.label,
    required this.semanticsLabel,
  });

  final FeedKind kind;

  /// The short word on the badge ("Lost").
  final String label;

  /// The full status name for screen readers ("Lost pet").
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final tone = AppColors.of(context).tone(feedKindStatus(kind));
    // White does not reach 4.5:1 on the green or amber fill; ink does. Only
    // the red badge keeps white text.
    final foreground =
        kind == FeedKind.lostPet ? tone.onSolid : AppPalette.ink;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSizes.badge),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: tone.solid,
          borderRadius: BorderRadius.circular(AppRadii.badge),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(feedKindIcon(kind), size: 14, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                      height: 1.2,
                      color: foreground,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pet's or cat's name under the actions row. The status is the badge on
/// the photo ([FeedStatusBadge]).
class FeedPetTitle extends StatelessWidget {
  const FeedPetTitle({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      );
}

class FeedBodyText extends StatefulWidget {
  const FeedBodyText({super.key, required this.text, required this.strings});

  final String text;
  final AppStrings strings;

  @override
  State<FeedBodyText> createState() => _FeedBodyTextState();
}

class _FeedBodyTextState extends State<FeedBodyText> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant FeedBodyText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _expanded = false;
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final textStyle = Theme.of(context)
            .textTheme
            .bodyMedium!
            .copyWith(color: AppColors.of(context).bodyText);
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: textStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 3,
          ellipsis: '…',
        )..layout(maxWidth: constraints.maxWidth);
        final truncated = painter.didExceedMaxLines;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            widget.text,
            maxLines: _expanded ? null : 3,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: textStyle,
          ),
          if (truncated || _expanded)
            TextButton(
              // Flush with the description and no taller than a text line
              // plus a comfortable target, instead of a full button row.
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: AlignmentDirectional.centerStart,
              ),
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded
                  ? widget.strings.showLess
                  : widget.strings.readMore),
            ),
        ]);
      });
}

/// How many people opened the post (ADR-0024). Display only, so it is not a
/// tap target; it lines up with the like and comment counts.
/// [FeedViewCount] that also shows views recorded since the list loaded.
class LiveFeedViewCount extends ConsumerWidget {
  const LiveFeedViewCount({
    super.key,
    required this.label,
    required this.collection,
    required this.id,
    required this.count,
    this.dense = false,
  });

  final String label;

  /// One of [PostViewCollection].
  final String collection;
  final String id;
  final int count;
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) => FeedViewCount(
        label: label,
        count: liveViewCount(ref, collection, id, count),
        dense: dense,
      );
}

class FeedViewCount extends StatelessWidget {
  const FeedViewCount({
    super.key,
    required this.label,
    required this.count,
    this.dense = false,
  });

  final String label;
  final int count;

  /// Inline on a muted text line (the feed's author row) instead of a
  /// 48px-high item of an actions row.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (dense) {
      return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          label: '$label: $count',
          excludeSemantics: true,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.visibility_outlined,
                size: 15, color: colors.onSurfaceVariant),
            const SizedBox(width: AppSpacing.xs),
            Text(
              '$count',
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.25),
            ),
          ]),
        ),
      );
    }
    return Tooltip(
      message: label,
      // E2E-18: the label below already names the count. A tooltip merged into the card
      // made screen readers start every card with "Views".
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
                  size: 20, color: colors.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// An action with its count under the photo: like, comments. The icon is an
/// outline; [active] fills it with the accent (the liked heart).
class FeedCountAction extends StatelessWidget {
  const FeedCountAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.count,
    required this.onPressed,
    this.active = false,
    this.toggled,
  });

  /// The action ("Like", "Comments"); with [count] it is the accessible name.
  final String tooltip;
  final IconData icon;
  final int count;
  final VoidCallback? onPressed;
  final bool active;

  /// On/off state for toggle actions such as Like; null for plain actions.
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // One node per action, "Like, 4", instead of the bare count that the icon
    // and number used to merge into.
    return Semantics(
      button: true,
      enabled: onPressed != null,
      toggled: toggled,
      label: '$tooltip, $count',
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  icon,
                  size: AppSizes.icon,
                  // The accent is a fill, never a text colour: the count
                  // stays ink.
                  color: active
                      ? AppColors.of(context).accent
                      : colors.onSurface,
                ),
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
