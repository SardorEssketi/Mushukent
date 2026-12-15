import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../moderation_labels.dart';

/// A compact, labelled status badge. Colour is never the only signal: every
/// badge carries an icon and the word.
///
/// With a [status] it is the shared [StatusBadge] (tinted). Without one it is
/// the same shape in neutral grey, for states that are not a warning.
class ModerationBadge extends StatelessWidget {
  const ModerationBadge({
    super.key,
    required this.label,
    required this.icon,
    this.status,
  });

  final String label;
  final IconData icon;
  final AppStatus? status;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    if (status != null) {
      return StatusBadge(label: label, status: status, icon: icon);
    }
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurface;
    return Container(
      constraints: const BoxConstraints(minHeight: AppSizes.badge),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label.toUpperCase(),
              semanticsLabel: label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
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

class ReportStatusBadge extends StatelessWidget {
  const ReportStatusBadge({
    super.key,
    required this.status,
    required this.strings,
  });

  final String status;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    // Open waits for a moderator (amber), resolved is done (green), dismissed
    // is neutral.
    final (icon, tone) = switch (status) {
      'open' => (Icons.flag_outlined, AppStatus.help),
      'resolved' => (Icons.check_circle_outline, AppStatus.home),
      _ => (Icons.do_not_disturb_on_outlined, null),
    };
    return ModerationBadge(
      label: reportStatusLabel(strings, status),
      icon: icon,
      status: tone,
    );
  }
}

class ReportTargetStateBadge extends StatelessWidget {
  const ReportTargetStateBadge({
    super.key,
    required this.state,
    required this.strings,
  });

  final ReportTargetState state;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    // Removed and suspended are red; the other states are neutral.
    final (icon, tone) = switch (state) {
      ReportTargetState.visible => (Icons.visibility_outlined, null),
      ReportTargetState.private => (Icons.lock_outline, null),
      ReportTargetState.deleted => (Icons.delete_outline, AppStatus.lost),
      ReportTargetState.suspended => (Icons.block_outlined, AppStatus.lost),
      ReportTargetState.unavailable => (Icons.help_outline, null),
    };
    return ModerationBadge(
      label: reportTargetStateLabel(strings, state),
      icon: icon,
      status: tone,
    );
  }
}
