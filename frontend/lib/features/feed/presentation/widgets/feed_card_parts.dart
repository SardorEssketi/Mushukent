import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../posts/application/post_view_recorder.dart';

/// Side padding shared by the Feed header, filters and the column of cards on
/// wide layouts.
double feedGutter(BuildContext context) => AppSpacing.screen;

/// Side padding of the column of cards on phones: the oat board shows 12px on
/// each side of a card.
const feedBoardGutter = AppSpacing.md;

/// Phones and narrow windows (no navigation rail): the card takes the board's
/// width and its first photo is the 480px thumbnail. Beside the rail a card
/// sits inside the centred column.
bool feedIsFullBleed(BuildContext context) =>
    !AppBreakpoints.isMedium(MediaQuery.sizeOf(context).width);

/// Inset of a card's text, actions and author row inside its 4px mat.
double feedCardInset(BuildContext context) => 10;

/// Inset of the title and text under the actions row.
EdgeInsets feedBodyPadding(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: feedCardInset(context));

/// Inset of the actions row. Its targets carry their own padding (8px before
/// the first icon), so the first icon lines up with the title.
EdgeInsetsGeometry feedActionsPadding(BuildContext context) =>
    const EdgeInsetsDirectional.only(start: 2, top: AppSpacing.xxs);

/// A post in the Feed: a photo card pinned to the oat board («Соседи»). A
/// white mat (dark: the card tone) with a hairline edge and 22px corners; the
/// photo sits inside a 4px mat with 18px corners. No shadow. The whole card
/// opens the publication.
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
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.mattedCard),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    );
    return Material(
      color: AppColors.of(context).mat,
      shape: shape,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.all(AppRadii.mat),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// The author row at the foot of a card, under a dashed hairline: avatar,
/// name, date and views, and the card's ⋮ menu.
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
    final row = Padding(
      // The menu button carries 12px of its own padding.
      padding: EdgeInsetsDirectional.fromSTEB(
        inset,
        AppSpacing.xs,
        0,
        AppSpacing.xxs,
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
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, AppSpacing.md, inset, 0),
          child: const FeedDashedRule(),
        ),
        row,
      ],
    );
  }
}

/// The dashed hairline above a card's author row. Decorative and static.
class FeedDashedRule extends StatelessWidget {
  const FeedDashedRule({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: const Size.fromHeight(1),
          painter: _DashedRulePainter(
              Theme.of(context).colorScheme.outlineVariant),
        ),
      );
}

class _DashedRulePainter extends CustomPainter {
  const _DashedRulePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRulePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// The 36px author photo; without one, the initial on an apricot circle.
class FeedAuthorAvatar extends StatelessWidget {
  const FeedAuthorAvatar({super.key, required this.name, this.avatarUrl});

  static const size = 36.0;

  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: AppColors.of(context).activePill,
      child: Text(
        initial,
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w800,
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
      // layouts. Photos stay contained, never cropped (a portrait cat lost its
      // head and ears in the 0e3c545 release); a blurred copy of the same photo
      // fills the remaining space.
      final height = math.min(
          constraints.maxWidth * (fullBleed ? 1.0 : 0.6), feedMediaMaxHeight);
      // The photo and its backdrop share one decode at this size (APP-04).
      final box = Size(constraints.maxWidth, height);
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
                  child: Stack(fit: StackFit.expand, children: [
                    FeedPhotoBackdrop(url: photos[index], box: box),
                    AppRemoteImage(
                      photos[index],
                      fit: BoxFit.contain,
                      width: box.width,
                      height: box.height,
                      errorBuilder: (_, __, ___) => Center(
                        child: Icon(Icons.image_not_supported_outlined,
                            size: 36, color: colors.onSurfaceVariant),
                      ),
                    ),
                  ]),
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
              top: 10,
              start: 10,
              // Leaves room for the corner on the other side; taps and
              // swipes go through to the photo.
              end: 10,
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: widget.badge,
                ),
              ),
            ),
        ]),
      );
      // The photo inside the card's 4px mat.
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.mattedPhoto),
        child: media,
      );
    });
  }
}

/// Tallest photo frame of a feed post.
const feedMediaMaxHeight = 420.0;

/// Soft, blurred fill behind a contained photo so letterbox space reads as
/// part of the picture instead of an empty band. Used by the Feed cards and the
/// publication page, so a photo is always shown whole, never cropped.
///
/// It listens to the same image provider the foreground [AppRemoteImage] uses
/// (see [appRemoteImageProvider]), so the bytes and decoded frame come from the
/// shared image cache (no extra request or decode). The blurred fill is rendered once per photo and frame
/// size into a tiny bitmap (see [renderFeedBackdrop]) and then drawn as a
/// plain scaled image: a live blur layer would cost two offscreen passes per
/// visible photo on every frame. Failed loads simply leave the neutral frame.
class FeedPhotoBackdrop extends StatefulWidget {
  const FeedPhotoBackdrop({super.key, required this.url, required this.box});

  final String url;

  /// The photo's frame, which sets the decode size shared with the photo.
  final Size box;

  @override
  State<FeedPhotoBackdrop> createState() => _FeedPhotoBackdropState();
}

class _FeedPhotoBackdropState extends State<FeedPhotoBackdrop> {
  ImageStream? _stream;
  ImageInfo? _info;
  ui.Image? _blurred;
  Size? _blurredSize;
  double? _blurredRatio;
  int _renderGeneration = 0;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      if (!mounted) {
        info.dispose();
        return;
      }
      setState(() {
        _info?.dispose();
        _info = info;
        _clearBlurred();
      });
    },
    onError: (_, __) {},
  );

  void _clearBlurred() {
    _renderGeneration++;
    _blurred?.dispose();
    _blurred = null;
    _blurredSize = null;
    _blurredRatio = null;
  }

  /// Renders the fill for [size] once; rebuilds draw the cached bitmap.
  void _ensureBlurred(Size size, double pixelRatio) {
    final info = _info;
    if (info == null ||
        size.isEmpty ||
        (_blurredSize == size && _blurredRatio == pixelRatio)) {
      return;
    }
    _blurredSize = size;
    _blurredRatio = pixelRatio;
    final generation = ++_renderGeneration;
    renderFeedBackdrop(info.image, size, pixelRatio).then((image) {
      if (!mounted || generation != _renderGeneration) {
        image.dispose();
        return;
      }
      setState(() {
        _blurred?.dispose();
        _blurred = image;
      });
    }, onError: (Object _) {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant FeedPhotoBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.box != widget.box) {
      _info?.dispose();
      _info = null;
      _clearBlurred();
      _resolve();
    }
  }

  void _resolve() {
    final stream = appRemoteImageProvider(
      widget.url,
      logicalSize: widget.box,
      fit: BoxFit.contain,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    _clearBlurred();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_info == null) return const SizedBox.shrink();
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scrim = dark
        ? Colors.black.withValues(alpha: 0.4)
        : Theme.of(context).colorScheme.surface.withValues(alpha: 0.35);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ClipRect(
          child: LayoutBuilder(builder: (context, constraints) {
            _ensureBlurred(constraints.biggest, pixelRatio);
            final blurred = _blurred;
            if (blurred == null) return const SizedBox.shrink();
            return Stack(fit: StackFit.expand, children: [
              // Overscaled so the blur's soft edge falls outside the clip.
              OverflowBox(
                maxWidth: constraints.maxWidth * feedBackdropOverscale,
                maxHeight: constraints.maxHeight * feedBackdropOverscale,
                child: RawImage(
                  image: blurred,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              ),
              ColoredBox(color: scrim),
            ]);
          }),
        ),
      ),
    );
  }
}

/// The backdrop is drawn at 1/8 of the frame, blurred there, and enlarged
/// with bilinear filtering; [feedBackdropOverscale] pushes its soft edge
/// outside the clip.
const feedBackdropDownscale = 8.0;
const feedBackdropOverscale = 1.3;
const feedBackdropSigma = 4.0;

/// Renders the blurred fill for a frame of [frameSize] (logical pixels) once:
/// [source] is cover-fitted into a 1/[feedBackdropDownscale] surface and
/// blurred with [feedBackdropSigma] logical pixels, at device resolution.
@visibleForTesting
Future<ui.Image> renderFeedBackdrop(
  ui.Image source,
  Size frameSize,
  double pixelRatio,
) {
  final small = frameSize / feedBackdropDownscale * pixelRatio;
  final width = math.max(1, small.width.ceil());
  final height = math.max(1, small.height.ceil());
  final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  final sigma = feedBackdropSigma * pixelRatio;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, rect);
  canvas.saveLayer(
    rect,
    Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
  );
  paintImage(
    canvas: canvas,
    rect: rect,
    image: source,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
  );
  canvas.restore();
  final picture = recorder.endRecording();
  return picture.toImage(width, height).whenComplete(picture.dispose);
}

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
/// over any photo in both themes. Straight, never rotated, nothing playful on
/// or next to it. Badge shape as [StatusBadge]: 26 high, radius 9, Nunito
/// 12px extra-bold uppercase.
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
    // White on the red (4.8:1) and the darker green (5.0:1); ink on amber.
    final foreground = tone.onSolid;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSizes.badge),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 10, 4),
        decoration: BoxDecoration(
          color: tone.solid,
          borderRadius: BorderRadius.circular(AppRadii.badge),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(feedKindIcon(kind), size: 15, color: foreground),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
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
        // Nunito 20 extra-bold.
        style: Theme.of(context).textTheme.titleLarge,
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
/// outline; [active] fills it with the liked colour (the liked heart).
class FeedCountAction extends StatelessWidget {
  const FeedCountAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.count,
    required this.onPressed,
    this.active = false,
    this.toggled,
    this.popToken = 0,
    this.dense = false,
  });

  /// The action ("Like", "Comments"); with [count] it is the accessible name.
  final String tooltip;
  final IconData icon;
  final int count;
  final VoidCallback? onPressed;
  final bool active;

  /// On/off state for toggle actions such as Like; null for plain actions.
  final bool? toggled;

  /// Raised by one each time the viewer likes the post here: the heart pops
  /// and three paws rise ([FeedLikePop]). Other cards keep 0 and do no work.
  final int popToken;

  /// A smaller icon and number, for comments and list rows. The touch target stays 48.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
              padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                FeedLikePop(
                  token: popToken,
                  child: Icon(
                    icon,
                    size: dense ? 18 : AppSizes.icon,
                    // The liked colour is a fill, never a text colour: the
                    // count stays ink.
                    color: active
                        ? AppColors.of(context).liked
                        : colors.onSurface,
                  ),
                ),
                SizedBox(width: dense ? 4 : 6),
                Text(
                  '$count',
                  style: (dense ? textTheme.labelLarge : textTheme.titleSmall)
                      ?.copyWith(
                    color: dense ? colors.onSurfaceVariant : colors.onSurface,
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

/// The like pop of «Соседи»: when [token] changes, the heart scales
/// 1 → 1.25 → 1 (220 ms, easeOutBack) and three tiny paws fade out while they
/// rise 6px (400 ms). The controller exists only on a card that was liked
/// here, and only the pop repaints (its own [RepaintBoundary]). Under reduced
/// motion nothing moves: the icon and colour just change.
class FeedLikePop extends StatefulWidget {
  const FeedLikePop({super.key, required this.token, required this.child});

  final int token;
  final Widget child;

  static const duration = Duration(milliseconds: 400);

  @override
  State<FeedLikePop> createState() => _FeedLikePopState();
}

class _FeedLikePopState extends State<FeedLikePop>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  // The heart's 220 ms of the 400 ms run: up to 1.25 and back.
  static const _heartEnd = 220 / 400;
  static final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.25)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.25, end: 1.0)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 1,
    ),
  ]);

  @override
  void didUpdateWidget(FeedLikePop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token == oldWidget.token ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final controller = _controller ??= AnimationController(
      vsync: this,
      duration: FeedLikePop.duration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) setState(() {});
      });
    setState(() {});
    controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.isAnimating) return widget.child;
    final pawColor = AppColors.of(context).accent;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: controller,
        child: widget.child,
        builder: (context, child) {
          final t = controller.value;
          final heart = (t / _heartEnd).clamp(0.0, 1.0);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Transform.scale(
                scale: heart >= 1 ? 1 : _scale.transform(heart),
                child: child,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const ValueKey('feed-like-paws'),
                    painter: _PawsPainter(progress: t, color: pawColor),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Three tiny paws above and left of the heart, fading as they rise 6px.
class _PawsPainter extends CustomPainter {
  const _PawsPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  // Paw centres relative to the heart's box (24 x 24), size and turn.
  static const _paws = [
    (Offset(-3, -3), 4.5, -0.5),
    (Offset(6, -9), 5.0, 0.0),
    (Offset(15, -5), 4.5, 0.4),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rise = 6 * Curves.easeOut.transform(progress);
    final opacity = (1 - progress).clamp(0.0, 1.0) * 0.8;
    final paint = Paint()..color = color.withValues(alpha: opacity);
    final scale = size.width / 24;
    for (final (centre, r, turn) in _paws) {
      canvas.save();
      canvas.translate(centre.dx * scale, (centre.dy - rise) * scale);
      canvas.rotate(turn);
      final s = r / 5;
      // Pad and four toes.
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(0, 1.6 * s), width: 4.6 * s, height: 3.9 * s),
          paint);
      for (final toe in const [
        Offset(-2.6, -0.8),
        Offset(-0.95, -2.4),
        Offset(0.95, -2.4),
        Offset(2.6, -0.8),
      ]) {
        canvas.drawCircle(toe * s, 1.0 * s, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PawsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
