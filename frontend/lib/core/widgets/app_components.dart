import 'package:flutter/material.dart';

import '../theme/app_design_tokens.dart';

/// Reusable pieces of design direction B. Photos are passed in as widgets so
/// each feature keeps using its own image loader.

/// Button sizes below the standard 52: small actions are 36 to 40 high.
class AppButtonStyles {
  const AppButtonStyles._();

  /// 40 high: profile buttons, inline actions.
  static ButtonStyle small(BuildContext context) => _sized(
        context,
        AppSizes.buttonSmall,
      );

  /// 36 high: the action inside an alert row or a preview card.
  static ButtonStyle compact(BuildContext context) => _sized(
        context,
        AppSizes.buttonCompact,
      );

  static ButtonStyle _sized(BuildContext context, double height) => ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(0, height)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
        textStyle: WidgetStatePropertyAll(
          Theme.of(context).textTheme.labelLarge,
        ),
        // The visible pill is short; the tap target stays at least 48 high.
        tapTargetSize: MaterialTapTargetSize.padded,
      );
}

/// Status badge: 26 high, radius 9, Nunito 12 px extra-bold uppercase. Solid for the
/// urgent "lost" state, tinted otherwise. The colour never stands alone: the
/// badge is the word itself.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.status,
    this.solid = false,
    this.icon,
  });

  final String label;
  final AppStatus status;
  final bool solid;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tone = AppColors.of(context).tone(status);
    final foreground = solid ? tone.onSolid : tone.onTint;
    return Container(
      constraints: const BoxConstraints(minHeight: AppSizes.badge),
      padding:
          EdgeInsetsDirectional.fromSTEB(icon == null ? 10 : 8, 4, 10, 4),
      decoration: BoxDecoration(
        color: solid ? tone.solid : tone.tint,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label.toUpperCase(),
              semanticsLabel: label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // Nunito 12 extra-bold, uppercase: straight and plain.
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
    );
  }
}

/// One choice of an [AppChipRow].
@immutable
class AppChipOption<T> {
  const AppChipOption({
    required this.value,
    required this.label,
    this.dotColor,
    this.chipKey,
  });

  final T value;
  final String label;

  /// Small status dot before the label (map layers).
  final Color? dotColor;
  final Key? chipKey;
}

/// A single-choice row of pill chips that scrolls sideways: feed filters,
/// forum categories, map layers. Selected is ink with white text.
class AppChipRow<T> extends StatelessWidget {
  const AppChipRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
    this.floating = false,
  });

  final List<AppChipOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;

  /// Over the map: unselected chips are paper white instead of Surface grey.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            ChoiceChip(
              key: options[i].chipKey,
              selected: options[i].value == selected,
              onSelected: (_) => onSelected(options[i].value),
              backgroundColor: floating ? scheme.surface : null,
              avatar: options[i].dotColor == null
                  ? null
                  : _Dot(color: options[i].dotColor!),
              label: Text(options[i].label),
            ),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Tinted alert row ("Потерялся рядом"): thumbnail, a status line, a name
/// with a muted detail, and one compact action.
class AlertRow extends StatelessWidget {
  const AlertRow({
    super.key,
    required this.status,
    required this.title,
    required this.name,
    this.detail,
    this.thumbnail,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  final AppStatus status;

  /// The status line, in the status text colour ("Потерялся рядом").
  final String title;
  final String name;

  /// Muted text after the name ("1,2 км").
  final String? detail;
  final Widget? thumbnail;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = AppColors.of(context).tone(status);
    final base = theme.textTheme.labelLarge?.copyWith(height: 1.3);
    return Material(
      color: tone.tint,
      borderRadius: BorderRadius.circular(AppRadii.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              if (thumbnail != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.photo),
                  child: SizedBox(width: 48, height: 48, child: thumbnail),
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: base?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tone.onTint,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: name,
                        children: [
                          if (detail != null)
                            TextSpan(
                              text: ' · $detail',
                              style: TextStyle(
                                fontWeight: FontWeight.w400,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: base,
                    ),
                  ],
                ),
              ),
              if (actionLabel != null) ...[
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  onPressed: onAction,
                  style: AppButtonStyles.compact(context),
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round photo pin for the map: 44 with a white ring; a status ring for
/// lost and needs-help; the selected pin grows to 64 with a stem.
class PhotoPin extends StatelessWidget {
  const PhotoPin({
    super.key,
    required this.photo,
    this.status,
    this.selected = false,
  });

  static const size = 44.0;
  static const selectedSize = 64.0;
  static const stemHeight = 12.0;

  /// The photo, or a placeholder icon when the publication has none.
  final Widget photo;
  final AppStatus? status;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    // A selected pin without a status gets an ink ring and stem: white would be
    // lost on the light map tiles.
    final ring = status != null
        ? colors.tone(status!).solid
        : (selected ? AppPalette.ink : Colors.white);
    final diameter = selected ? selectedSize : size;
    final circle = Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: selected && status != null
                ? ring.withValues(alpha: 0.35)
                : const Color(0x2E000000),
            blurRadius: selected ? 14 : 8,
            offset: Offset(0, selected ? 4 : 2),
          ),
        ],
      ),
      // The ring is painted over the photo, so the photo fills the circle.
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: selected ? 4 : 3),
      ),
      clipBehavior: Clip.antiAlias,
      child: photo,
    );
    if (!selected) return circle;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        circle,
        Container(width: 4, height: stemHeight, color: ring),
      ],
    );
  }
}

/// Cluster of publications on the map: a black circle with a white count.
class ClusterPin extends StatelessWidget {
  const ClusterPin({super.key, required this.label, this.size = 44});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppPalette.ink,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
      ),
      child: Text(
        label,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          height: 1,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// A place on the map (vet, shop, pharmacy): a quiet grey dot, so places do
/// not drown the cats. The tap target is supplied by the marker around it.
class PlaceDot extends StatelessWidget {
  const PlaceDot({super.key, this.selected = false, this.icon});

  final bool selected;

  /// Shown inside the enlarged dot of the selected place.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final diameter = selected ? 28.0 : 12.0;
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        color: selected ? AppPalette.ink : colors.placeDot,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: selected && icon != null
          ? Icon(icon, size: 16, color: Colors.white)
          : null,
    );
  }
}

/// The floating preview card over the map: photo on the left, a status line,
/// the name, a muted line, and one compact action.
class PreviewCard extends StatelessWidget {
  const PreviewCard({
    super.key,
    required this.title,
    this.photo,
    this.eyebrow,
    this.status,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.onTap,
    this.trailing,
  });

  static const height = 132.0;

  final Widget? photo;

  /// Uppercase status line above the title ("ПОТЕРЯЛСЯ · 5 ДНЕЙ").
  final String? eyebrow;

  /// Colours the eyebrow; without it the eyebrow is muted.
  final AppStatus? status;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  /// Top-right corner, usually a close button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final eyebrowColor =
        status == null ? scheme.onSurfaceVariant : colors.tone(status!).onTint;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.preview),
        boxShadow: colors.floatingShadow,
      ),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.preview),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: height),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (photo != null) SizedBox(width: 124, child: photo),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (eyebrow != null)
                            Text(
                              eyebrow!.toUpperCase(),
                              semanticsLabel: eyebrow,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                                color: eyebrowColor,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontSize: 18),
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          const Spacer(),
                          if (actionLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: FilledButton(
                                onPressed: onAction,
                                style: AppButtonStyles.compact(context),
                                child: Text(actionLabel!),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill search field, 48 high. Surface grey inside a page; paper white with
/// the floating shadow over the map.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.readOnly = false,
    this.floating = false,
    this.autofocus = false,
    this.suffix,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final bool readOnly;
  final bool floating;
  final bool autofocus;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      borderSide: BorderSide.none,
    );
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onTap: onTap,
      readOnly: readOnly,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w500,
        height: 1.2,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        isDense: true,
        filled: true,
        fillColor: floating ? scheme.surface : scheme.surfaceContainer,
        constraints: const BoxConstraints(minHeight: AppSizes.searchField),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        prefixIconConstraints:
            const BoxConstraints(minWidth: 44, minHeight: 44),
        suffixIcon: suffix,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.onSurface, width: 1.5),
        ),
      ),
    );
    if (!floating) return field;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        boxShadow: AppColors.of(context).floatingShadow,
      ),
      child: field,
    );
  }
}

/// Round paper-white icon button: back and share over a photo, the filter and
/// "my location" buttons over the map.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.floating = false,
    this.size = 44,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Adds the soft map shadow.
  final bool floating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        disabledBackgroundColor: scheme.surface,
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        iconSize: 20,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      icon: Icon(icon),
    );
    if (!floating) return button;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: AppColors.of(context).floatingShadow,
      ),
      child: button,
    );
  }
}

/// The "1 / 3" counter over a photo.
class PhotoCounter extends StatelessWidget {
  const PhotoCounter({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.photoScrim,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: colors.onPhotoScrim,
            ),
      ),
    );
  }
}

/// One line of a hairline detail list: muted label on the left, the value in
/// semibold on the right, a hairline above. Tappable rows get a chevron.
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.last = false,
  });

  final String label;
  final String value;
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Both sides flex, so a long label cannot squeeze the value out.
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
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
    return InkWell(onTap: onTap, child: row);
  }
}
