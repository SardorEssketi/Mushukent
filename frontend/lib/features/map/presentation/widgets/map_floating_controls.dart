import 'package:flutter/material.dart';

import '../../../../core/theme/app_design_tokens.dart';

/// Round paper-white button floating over the map, 48 across. The shared
/// `CircleIconButton` has no place for a count badge or a progress ring, so
/// the map keeps its own.
class _FloatingCircle extends StatelessWidget {
  const _FloatingCircle({required this.onTap, required this.child});

  static const size = 48.0;

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: AppColors.of(context).floatingShadow,
      ),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(dimension: size, child: child),
        ),
      ),
    );
  }
}

class MapLayersControl extends StatelessWidget {
  const MapLayersControl({
    super.key,
    required this.label,
    required this.selectedCount,
    required this.totalCount,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final int selectedCount;
  final int totalCount;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final filtered = selectedCount != totalCount;
    return Semantics(
      button: true,
      label: '$label · $selectedCount/$totalCount',
      child: Tooltip(
        message: '$label · $selectedCount/$totalCount',
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _FloatingCircle(
              onTap: onPressed,
              child: Stack(alignment: Alignment.center, children: [
                Icon(Icons.tune_rounded, size: 20, color: colors.onSurface),
                if (loading)
                  const SizedBox.square(
                    dimension: 37,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ]),
            ),
            // How many layers are on, when some are hidden.
            if (filtered)
              Positioned(
                top: -2,
                right: -2,
                child: IgnorePointer(
                  child: Container(
                    constraints:
                        const BoxConstraints(minWidth: 20, minHeight: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: ShapeDecoration(
                      color: colors.primary,
                      shape: StadiumBorder(
                        side: BorderSide(color: colors.surface, width: 2),
                      ),
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        '$selectedCount',
                        textScaler: TextScaler.noScaling,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: colors.onPrimary,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class MapLocationControl extends StatelessWidget {
  const MapLocationControl({
    super.key,
    required this.label,
    required this.active,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool active;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: _FloatingCircle(
          onTap: busy ? null : onPressed,
          child: Stack(alignment: Alignment.center, children: [
            // Filled once the map knows where the user is.
            Icon(
              active ? Icons.near_me : Icons.near_me_outlined,
              size: 22,
              color: colors.onSurface,
            ),
            if (busy)
              const SizedBox.square(
                dimension: 37,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ]),
        ),
      ),
    );
  }
}

/// One layer switch over the map: a pill that is ink when the layer is shown
/// and paper white when it is hidden, with an optional status dot.
class MapLayerPill extends StatelessWidget {
  const MapLayerPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onChanged;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = selected ? colors.onPrimary : colors.onSurface;
    return Semantics(
      button: true,
      checked: selected,
      label: label,
      excludeSemantics: true,
      onTap: () => onChanged(!selected),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!selected),
        // The pill is 36 high; the tap target is 48.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: AppSizes.chip),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: ShapeDecoration(
                color: selected ? colors.primary : colors.surface,
                shape: const StadiumBorder(),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (dotColor != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: ink,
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
