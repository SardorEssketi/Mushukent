import 'package:flutter/material.dart';

import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';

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

/// One layer switch over the map: a 40 high Nunito pill, apricot when the
/// layer is shown and paper when it is hidden, with an optional status dot or
/// icon and a small shadow (floating chrome).
class MapLayerPill extends StatelessWidget {
  const MapLayerPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
    this.dotColor,
    this.squareDot = false,
    this.icon,
  });

  static const height = 40.0;

  final String label;
  final bool selected;
  final ValueChanged<bool> onChanged;
  final Color? dotColor;

  /// The dot as a small place tile (a rounded square with a white ring), the
  /// legend of the place markers.
  final bool squareDot;
  final IconData? icon;

  /// The border of a selected light pill (#F3C3AA on apricot).
  static const _selectedLine = Color(0xFFF3C3AA);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = scheme.onSurface;
    return Semantics(
      button: true,
      checked: selected,
      label: label,
      excludeSemantics: true,
      onTap: () => onChanged(!selected),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!selected),
        // The pill is 40 high; the tap target is 48.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: height),
              padding: const EdgeInsets.symmetric(horizontal: 15),
              decoration: ShapeDecoration(
                color: selected ? colors.activePill : scheme.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: selected && !dark
                        ? _selectedLine
                        : scheme.outlineVariant,
                    width: selected ? 1.5 : 1,
                  ),
                ),
                // Static, small and unblurred enough to stay inside the
                // 48 px row; none in the dark theme.
                shadows: dark
                    ? null
                    : const [
                        BoxShadow(
                          color: Color(0x29221A14),
                          blurRadius: 3,
                          offset: Offset(0, 1),
                        ),
                      ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: ink),
                    const SizedBox(width: 7),
                  ] else if (dotColor != null) ...[
                    Container(
                      width: squareDot ? 12 : 9,
                      height: squareDot ? 12 : 9,
                      decoration: squareDot
                          ? BoxDecoration(
                              color: dotColor,
                              borderRadius: BorderRadius.circular(3.5),
                              border:
                                  Border.all(color: Colors.white, width: 1.5),
                            )
                          : BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                    ),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontFamily: AppTheme.displayFamily,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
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
