import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_strings.dart';
import 'language_controller.dart';

/// A language switch for guests, who have no Settings page: lists every language by its own name
/// and applies the choice at once (the app saves it on this device; an account created afterwards
/// starts in that language).
class LanguagePickerButton extends ConsumerWidget {
  const LanguagePickerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return IconButton(
      key: const ValueKey('guest-language'),
      icon: const Icon(Icons.translate_outlined),
      tooltip: strings.language,
      onPressed: () async {
        final current = ref.read(appLanguageProvider);
        final chosen = await showDialog<AppLanguage>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(strings.language),
            children: [
              for (final language in AppLanguage.pickerOrder)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, language),
                  child: Row(
                    children: [
                      Icon(
                        language == current
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Text(language.label),
                    ],
                  ),
                ),
            ],
          ),
        );
        if (chosen != null) {
          ref.read(appLanguageProvider.notifier).state = chosen;
        }
      },
    );
  }
}
