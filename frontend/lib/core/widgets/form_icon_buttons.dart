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
