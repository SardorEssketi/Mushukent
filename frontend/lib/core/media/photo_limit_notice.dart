import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../localization/app_strings.dart';

/// Says so when a picker returned more photos than the form has room for (QA P12): the extra ones
/// used to be dropped without a word. [room] is how many could still be added; [max] the form's cap.
void showDroppedPhotosNotice(
  BuildContext context, {
  required int picked,
  required int room,
  required int max,
}) {
  if (picked <= room) return;
  final strings =
      ProviderScope.containerOf(context, listen: false).read(appStringsProvider);
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(strings.photoLimitNotice(max))));
}
