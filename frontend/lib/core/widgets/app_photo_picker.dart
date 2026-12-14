import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../theme/app_design_tokens.dart';
import 'form_icon_buttons.dart';

/// The one photo picker of every form: a wrapping row of square thumbnails,
/// each with an optional small remove button, followed by an add tile of the
/// same size (tonal fill, dashed outline, an icon and the count "2/5").
///
/// It is presentational only: the form picks the files and owns the list.
///
/// ```dart
/// AppPhotoPicker(
///   thumbnails: [
///     for (final photo in photos)
///       Image.memory(photo.bytes, fit: BoxFit.cover),
///   ],
///   limit: 5,
///   addLabel: '${strings.addPhotos} (${photos.length}/5)',
///   onPickGallery: _pickFromGallery,
///   onPickCamera: _takePhoto, // omit where the camera is not offered
///   galleryLabel: strings.chooseFromGallery,
///   cameraLabel: strings.takeAPhoto,
///   onRemove: _removePhotoAt,
///   removeLabel: (index) =>
///       strings.removePhotoNumber(index + 1, photos.length),
///   enabled: !locked,
///   busy: _picking,
///   errorText: _photoError,
/// )
/// ```
///
/// The add tile calls [onPickGallery] directly when [onPickCamera] is null;
/// otherwise it opens a bottom sheet with the two sources. The tile is hidden
/// once [limit] photos are there (the count then shows as a caption), unless
/// [keepAddTileWhenFull] is set: an edit form whose tile replaces the photos
/// sets it, together with its own [addLabel], [addIcon] and [addCaption].
class AppPhotoPicker extends StatelessWidget {
  const AppPhotoPicker({
    super.key,
    required this.thumbnails,
    required this.limit,
    required this.addLabel,
    required this.onPickGallery,
    this.onPickCamera,
    this.galleryLabel,
    this.cameraLabel,
    this.onRemove,
    this.removeLabel,
    this.count,
    this.enabled = true,
    this.busy = false,
    this.errorText,
    this.addIcon = Icons.add_photo_alternate_outlined,
    this.addCaption,
    this.keepAddTileWhenFull = false,
    this.addTileKey,
    this.galleryOptionKey,
    this.cameraOptionKey,
  })  : assert(limit > 0),
        assert(
          onPickCamera == null || (galleryLabel != null && cameraLabel != null),
          'The source sheet needs galleryLabel and cameraLabel.',
        ),
        assert(
          onRemove == null || removeLabel != null,
          'Remove buttons need removeLabel.',
        );

  /// Side of a thumbnail and of the add tile.
  static const double thumbnailSize = 80;

  /// One widget per photo, in order. Each is stretched over its square and
  /// clipped to the photo radius: pass an image with `fit: BoxFit.cover`
  /// (`Image.memory` for picked bytes, `AppRemoteImage` for uploaded ones).
  final List<Widget> thumbnails;

  /// The most photos the form accepts.
  final int limit;

  /// Accessible name and tooltip of the add tile, e.g. "Add photos (2/5)".
  final String addLabel;

  /// Opens the gallery.
  final VoidCallback onPickGallery;

  /// Opens the camera. Null where only the gallery is offered: the add tile
  /// then opens the gallery at once, without the source sheet.
  final VoidCallback? onPickCamera;

  /// The two rows of the source sheet; needed with [onPickCamera].
  final String? galleryLabel;
  final String? cameraLabel;

  /// Removes the photo at the index. Null: thumbnails have no remove button.
  final ValueChanged<int>? onRemove;

  /// Accessible name and tooltip of the remove button of the photo at the
  /// index, e.g. "Remove photo 2 of 3"; needed with [onRemove].
  final String Function(int index)? removeLabel;

  /// The number of photos, when it differs from `thumbnails.length`.
  final int? count;

  /// False while the form is locked (publishing, saving): nothing responds.
  final bool enabled;

  /// True while picked photos are being prepared: the add tile shows a
  /// spinner and does not respond; remove buttons stay available.
  final bool busy;

  /// A photo error, shown right under the row and announced when it appears.
  final String? errorText;

  /// Icon of the add tile.
  final IconData addIcon;

  /// Text under the icon of the add tile. Defaults to the count, "2/5".
  final String? addCaption;

  /// Keeps the add tile when [limit] is reached (a "replace photos" tile).
  final bool keepAddTileWhenFull;

  /// Keys for tests: the add tile and the two rows of the source sheet.
  final Key? addTileKey;
  final Key? galleryOptionKey;
  final Key? cameraOptionKey;

  Future<void> _add(BuildContext context) async {
    final takePhoto = onPickCamera;
    if (takePhoto == null) {
      onPickGallery();
      return;
    }
    final source = await showModalBottomSheet<_PhotoSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: galleryOptionKey,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(galleryLabel!),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_PhotoSource.gallery),
              ),
              const Divider(),
              ListTile(
                key: cameraOptionKey,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(cameraLabel!),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_PhotoSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
    // The sheet is closed before a source opens, so the system picker never
    // sits on top of it.
    switch (source) {
      case _PhotoSource.gallery:
        onPickGallery();
      case _PhotoSource.camera:
        takePhoto();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = count ?? thumbnails.length;
    final full = total >= limit;
    final showAddTile = !full || keepAddTileWhenFull;
    final countText = '$total/$limit';
    final remove = onRemove;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (var index = 0; index < thumbnails.length; index++)
              _Thumbnail(
                onRemove:
                    remove == null || !enabled ? null : () => remove(index),
                removeLabel: remove == null ? null : removeLabel!(index),
                child: thumbnails[index],
              ),
            if (showAddTile)
              _AddTile(
                key: addTileKey,
                label: addLabel,
                caption: addCaption ?? countText,
                icon: addIcon,
                busy: busy,
                onTap: enabled && !busy ? () => _add(context) : null,
              ),
          ],
        ),
        if (!showAddTile)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(countText, style: theme.textTheme.bodySmall),
          ),
        if (errorText != null) PhotoPickerErrorText(errorText!),
      ],
    );
  }
}

enum _PhotoSource { gallery, camera }

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.child,
    required this.onRemove,
    required this.removeLabel,
  });

  final Widget child;
  final VoidCallback? onRemove;

  /// Null: no remove button at all. With a label and no [onRemove] the
  /// button is shown disabled.
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final label = removeLabel;
    return SizedBox.square(
      dimension: AppPhotoPicker.thumbnailSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.photo),
            child: ColoredBox(
              color: scheme.surfaceContainer,
              child: child,
            ),
          ),
          if (label != null)
            Positioned(
              top: 0,
              right: 0,
              // A small dark circle in the photo's corner; the button around
              // it is the full 44 px touch target.
              child: IconButton(
                tooltip: label,
                onPressed: onRemove,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(AppSizes.touch),
                  minimumSize: const Size.square(AppSizes.touch),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                ),
                icon: SizedBox.square(
                  dimension: AppSizes.touch,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.all(AppSpacing.xs),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.photoScrim
                            .withValues(alpha: onRemove == null ? 0.4 : null),
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: colors.onPhotoScrim,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    super.key,
    required this.label,
    required this.caption,
    required this.icon,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final String caption;
  final IconData icon;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(AppRadii.photo);
    final enabled = onTap != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: SizedBox.square(
            dimension: AppPhotoPicker.thumbnailSize,
            child: Material(
              color: scheme.surfaceContainer,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: CustomPaint(
                  painter: _DashedBorderPainter(
                    color: scheme.outline,
                    radius: AppRadii.photo,
                  ),
                  child: Opacity(
                    opacity: enabled || busy ? 1 : 0.5,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      // Scales down as one piece at large text sizes, so the
                      // count never leaves the tile.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (busy)
                              const SizedBox.square(
                                dimension: AppSizes.icon,
                                child: Padding(
                                  padding: EdgeInsets.all(2),
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            else
                              Icon(icon,
                                  size: AppSizes.icon, color: scheme.onSurface),
                            const SizedBox(height: AppSpacing.xs),
                            Text(caption, style: theme.textTheme.labelSmall),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dashed rounded outline just inside the tile's edge.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  static const _strokeWidth = 1.5;
  static const _dash = 5.0;
  static const _gap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth;
    final outline = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(_strokeWidth / 2),
        Radius.circular(radius - _strokeWidth / 2),
      ));
    for (final PathMetric metric in outline.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += _dash + _gap) {
        canvas.drawPath(metric.extractPath(start, start + _dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
