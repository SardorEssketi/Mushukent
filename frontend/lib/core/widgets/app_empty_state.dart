import 'package:flutter/material.dart';

import '../theme/app_design_tokens.dart';
import 'app_mascot.dart';
import 'serious_mode.dart';
import 'sticker.dart';

/// The one empty state of the app («Соседи»): an oat note card with the
/// title (Nunito) and a muted message, an optional action, and, when
/// [playful], the mascot peeking over the note's top edge with up to three
/// stickers around it.
///
/// Empty only: load errors and loading stay serious ([AppStatePanel] and a
/// progress indicator). Pass `playful: false` for lost-pet and help lists: the
/// note then shows [icon] instead of the mascot and no stickers. Inside
/// [SeriousMode] the state is never playful.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    this.message,
    this.action,
    this.icon,
    this.playful = true,
    this.stickers = true,
    this.compact = false,
    this.fillWidth = false,
  });

  /// The visible height of the peeking mascot: its head and paws.
  static const peekHeight = 90.0;

  /// The mascot's full height; only the top [peekHeight] shows.
  static const mascotHeight = 150.0;

  final String title;
  final String? message;
  final Widget? action;

  /// Shown in the note when the state is not playful.
  final IconData? icon;

  /// The mascot peek (and the stickers). False for lost-pet and help lists.
  final bool playful;

  /// The stickers around the mascot. False where the screen already has its
  /// own stickers (at most three per screen).
  final bool stickers;

  /// A small inline note (for example "No comments yet" under a post): the
  /// title only in muted body text, no mascot, icon or stickers.
  final bool compact;

  /// Fills the width of its column, from the same left edge as the screen's
  /// other content (filters, list cards), instead of a centred 420 px card.
  /// The caller supplies the column's padding.
  final bool fillWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mascot = playful && !compact && !SeriousMode.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );

    final note = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(compact ? AppRadii.card : 26),
      ),
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg, vertical: AppSpacing.md)
            : const EdgeInsets.fromLTRB(
                AppSpacing.xl, 28, AppSpacing.xl, AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mascot && !compact && icon != null) ...[
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 28, color: colors.onSurface),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: compact
                  ? muted
                  : theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
            ),
            if (message != null && !compact) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(message!, textAlign: TextAlign.center, style: muted),
            ],
            if (action != null && !compact) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
    if (compact) return note;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mascot) _MascotPeek(stickers: stickers),
        note,
      ],
    );
    if (fillWidth) return content;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: content,
        ),
      ),
    );
  }
}

/// The mascot's head and paws above the note, with the stickers around it.
class _MascotPeek extends StatelessWidget {
  const _MascotPeek({required this.stickers});

  final bool stickers;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppEmptyState.peekHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (stickers) ...const [
            Align(
              alignment: Alignment(-0.86, -0.55),
              child: Sticker(StickerKind.bubble, size: 36, angle: -6),
            ),
            Align(
              alignment: Alignment(-0.6, 0.6),
              child: Sticker(StickerKind.heart, size: 28, angle: 8),
            ),
            Align(
              alignment: Alignment(0.8, -0.35),
              child: Sticker(StickerKind.paw, size: 34, angle: 10),
            ),
          ],
          const Align(
            alignment: Alignment.bottomCenter,
            child: ClipRect(
              child: SizedBox(
                width: AppEmptyState.mascotHeight * AppMascot.aspectRatio,
                height: AppEmptyState.peekHeight,
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: AppEmptyState.mascotHeight,
                  child: AppMascot(height: AppEmptyState.mascotHeight),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
