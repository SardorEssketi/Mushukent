import 'package:flutter/material.dart';

import '../localization/app_strings.dart';

/// Eye button of a password field. Its tooltip, which is also its accessible
/// name, says what pressing it does: "Show password" while the text is masked,
/// "Hide password" while it is visible. The password itself is never exposed.
class PasswordVisibilityButton extends StatelessWidget {
  const PasswordVisibilityButton({
    super.key,
    required this.obscured,
    required this.onPressed,
    required this.strings,
  });

  final bool obscured;
  final VoidCallback? onPressed;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: obscured ? strings.showPassword : strings.hidePassword,
      onPressed: onPressed,
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      ),
    );
  }
}

/// The small X on a selected photo of a publication draft. Each button is
/// named by the photo's position ("Remove photo 2 of 3"), so assistive
/// technology can tell several of them apart.
class PhotoRemoveButton extends StatelessWidget {
  const PhotoRemoveButton({
    super.key,
    required this.position,
    required this.total,
    required this.onPressed,
    required this.strings,
  });

  /// One-based position of the photo in the draft.
  final int position;
  final int total;
  final VoidCallback? onPressed;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    // UX-11: a small dark circle over the photo's corner, so it covers little of the
    // thumbnail; the tap target stays 48 px (padded around the circle).
    return IconButton.filled(
      tooltip: strings.removePhotoNumber(position, total),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.6),
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.black.withValues(alpha: 0.3),
        disabledForegroundColor: Colors.white70,
        fixedSize: const Size.square(26),
        minimumSize: const Size.square(26),
        padding: EdgeInsets.zero,
        iconSize: 16,
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      ),
      icon: const Icon(Icons.close),
    );
  }
}

/// A photo error shown right under the photo picker (UX-11), not at the end of the form where
/// it was missed. Announced by screen readers when it appears.
class PhotoPickerErrorText extends StatelessWidget {
  const PhotoPickerErrorText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          key: const ValueKey('photo-picker-error'),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.error),
        ),
      ),
    );
  }
}
