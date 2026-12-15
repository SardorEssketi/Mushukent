import 'package:flutter/material.dart';

import '../theme/app_design_tokens.dart';

/// The wordmark: "Mushukistan" with the accent dot. The dot is decoration, so
/// assistive technology hears only the name.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.fontSize = 21, this.compact = false});

  final double fontSize;

  /// Only the initial and the dot, for the collapsed navigation rail.
  final bool compact;

  /// The wordmark's text style at [fontSize]: Nunito black, as on the
  /// «Соседи» header.
  static TextStyle? styleOf(BuildContext context, double fontSize) =>
      Theme.of(context).textTheme.titleLarge?.copyWith(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            height: 1.2,
          );

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: compact ? 'M' : 'Mushukistan',
        children: [
          TextSpan(
            text: '.',
            style: TextStyle(color: AppColors.of(context).accent),
          ),
        ],
      ),
      semanticsLabel: 'Mushukistan',
      maxLines: 1,
      softWrap: false,
      style: styleOf(context, fontSize),
    );
  }
}

/// Brand lockup used at the top of entry screens (sign in, register, etc.).
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(child: BrandWordmark()),
        const SizedBox(height: AppSpacing.xl),
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.headlineMedium),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            subtitle!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
