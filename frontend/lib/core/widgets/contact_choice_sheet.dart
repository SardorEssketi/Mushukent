import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/app_strings.dart';
import 'marker_detail_actions.dart';

/// After the owner's contact is revealed: the number and the ways to use it, instead of leaving
/// for the dialer on the first tap (QA P26). Call, Telegram (when the owner has it) and Copy.
Future<void> showContactChoiceSheet(
  BuildContext context, {
  required AppStrings strings,
  required String phone,
  String? telegramUsername,
  required Future<void> Function(String username) openTelegram,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final choice = await showModalBottomSheet<_ContactChoice>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.contactOwner, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SelectableText(
                phone,
                key: const ValueKey('contact-sheet-phone'),
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const ValueKey('contact-sheet-call'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.phone_outlined),
                title: Text(strings.call),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ContactChoice.call),
              ),
              if (telegramUsername != null)
                ListTile(
                  key: const ValueKey('contact-sheet-telegram'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.alternate_email),
                  title: Text('Telegram @$telegramUsername'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_ContactChoice.telegram),
                ),
              ListTile(
                key: const ValueKey('contact-sheet-copy'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_outlined),
                title: Text(strings.copyPhoneNumber),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ContactChoice.copy),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case _ContactChoice.call:
      await launchPublicPhone(context, phone: phone, strings: strings);
    case _ContactChoice.telegram:
      await openTelegram(telegramUsername!);
    case _ContactChoice.copy:
      await Clipboard.setData(ClipboardData(text: phone));
      messenger?.showSnackBar(
          SnackBar(content: Text(strings.phoneNumberCopied)));
  }
}

enum _ContactChoice { call, telegram, copy }
