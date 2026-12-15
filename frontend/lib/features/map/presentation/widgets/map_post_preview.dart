import 'package:flutter/material.dart';

import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';

/// What a marker's post card shows. The marker itself knows only a little
/// (name, date); the rest arrives once the post has been loaded.
class MapPostPreviewData {
  const MapPostPreviewData({
    required this.title,
    this.dateLine,
    this.statusLabel,
    this.status,
    this.photoUrl,
    this.description,
    this.authorName,
    this.likeCount,
    this.commentCount,
    this.viewCount,
  });

  final String title;

  /// For example "Last seen: Nov 7, 2026".
  final String? dateLine;

  /// The kind of post ("Lost pet"), shown as the uppercase line above the
  /// title when it adds something. [status] gives it its colour.
  final String? statusLabel;
  final AppStatus? status;
  final String? photoUrl;
  final String? description;
  final String? authorName;
  final int? likeCount;
  final int? commentCount;

  /// The view count as a widget, so its number can update while the card is
  /// open. It inherits the text style of the other counts.
  final Widget? viewCount;
}

/// The floating card that opens from a cat or Lost Pet marker: a short
/// preview of the post, which opens in full when tapped.
///
/// It follows the shared `PreviewCard` (rounded 24, the photo inset on the
/// left, a straight solid status badge, the name in Nunito, a muted line, one
/// full-width ink action) and adds what that card has no room for: the post's
/// text and its counts. Lost and help cards carry nothing playful.
class MapPostPreview extends StatelessWidget {
  const MapPostPreview({
    super.key,
    required this.data,
    required this.fallbackIcon,
    required this.openLabel,
    required this.likesLabel,
    required this.commentsLabel,
    required this.viewsLabel,
    required this.onOpen,
  });

  final MapPostPreviewData data;

  /// Shown in place of the photo when the post has none or it fails to load.
  final IconData fallbackIcon;
  final String openLabel;
  final String likesLabel;
  final String commentsLabel;
  final String viewsLabel;
  final VoidCallback onOpen;

  static const _photoWidth = PreviewCard.photoWidth;
  static const _inset = PreviewCard.inset;

  static IconData? _statusIcon(AppStatus? status) => switch (status) {
        AppStatus.lost => Icons.search_rounded,
        AppStatus.help => Icons.warning_amber_rounded,
        AppStatus.home => Icons.home_outlined,
        null => null,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final description = data.description?.trim();
    final statusLabel = data.statusLabel?.trim();
    final meta = [
      data.dateLine?.trim(),
      data.authorName?.trim(),
    ].where((part) => part != null && part.isNotEmpty).join(' · ');
    final fallback = ColoredBox(
      color: scheme.surfaceContainer,
      child: Center(
        child: Icon(fallbackIcon, size: 36, color: scheme.onSurfaceVariant),
      ),
    );
    final photoUrl = data.photoUrl?.trim();
    final stats = <Widget>[
      if (data.likeCount != null)
        _Stat(Icons.favorite_border, Text('${data.likeCount}'), likesLabel),
      if (data.commentCount != null)
        _Stat(
          Icons.chat_bubble_outline,
          Text('${data.commentCount}'),
          commentsLabel,
        ),
      if (data.viewCount != null)
        _Stat(Icons.visibility_outlined, data.viewCount!, viewsLabel),
    ];
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (statusLabel != null &&
            statusLabel.isNotEmpty &&
            data.status != null)
          StatusBadge(
            label: statusLabel,
            status: data.status!,
            solid: true,
            icon: _statusIcon(data.status),
          )
        else if (statusLabel != null && statusLabel.isNotEmpty)
          Text(
            statusLabel.toUpperCase(),
            semanticsLabel: statusLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: scheme.onSurfaceVariant,
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            data.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: AppTheme.displayFamily,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
        ),
        if (meta.isNotEmpty)
          Text(
            meta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.bodyText,
            ),
          ),
        ],
        if (stats.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: stats,
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onOpen,
            style: _openButtonStyle(theme),
            child: Text(openLabel),
          ),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.preview),
        boxShadow: colors.floatingShadow,
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.preview),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: PreviewCard.height),
            // The text sets the card's height; the inset photo fills its left
            // side.
            child: Stack(
              children: [
                Positioned(
                  left: _inset,
                  top: _inset,
                  bottom: _inset,
                  width: _photoWidth,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.mattedPhoto),
                    child: photoUrl == null || photoUrl.isEmpty
                        ? fallback
                        : AppRemoteImage(
                            photoUrl,
                            width: _photoWidth,
                            height: PreviewCard.height,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => fallback,
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    _inset + _photoWidth + AppSpacing.md,
                    14,
                    14,
                    AppSpacing.md,
                  ),
                  child: text,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Full width, 44 high, ink (the theme's primary) with Nunito 800 15.
  static ButtonStyle _openButtonStyle(ThemeData theme) => ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18),
        ),
        textStyle: WidgetStatePropertyAll(
          theme.textTheme.labelLarge?.copyWith(
            fontFamily: AppTheme.displayFamily,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.count, this.label);

  final IconData icon;
  final Widget count;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    // Read aloud as "Views 31": the label, then the number.
    return MergeSemantics(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color, semanticLabel: label),
        const SizedBox(width: AppSpacing.xs),
        DefaultTextStyle.merge(
          style: theme.textTheme.labelLarge?.copyWith(
            fontFamily: AppTheme.displayFamily,
            fontWeight: FontWeight.w700,
            color: color,
          ),
          child: count,
        ),
      ]),
    );
  }
}
