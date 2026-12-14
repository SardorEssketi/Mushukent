import 'package:flutter/material.dart';

/// Share of the limit from which a text field's counter is shown.
const appFieldCounterThreshold = 0.8;

/// True when a counter belongs under a field holding [currentLength] of
/// [maxLength] characters: within the last 20% of the limit, or over it.
bool appFieldCounterVisible({
  required int currentLength,
  required int? maxLength,
}) {
  if (maxLength == null || maxLength <= 0) return false;
  return currentLength >= maxLength * appFieldCounterThreshold;
}

/// The shared character counter of a text field, for `buildCounter`.
///
/// Nothing is shown while the text is shorter than 80% of the limit; from
/// there on the field shows "n/limit", in the error colour once the text is
/// over the limit. Screen readers hear how many characters remain, as with
/// the standard counter.
///
/// The one form-field rule: a persistent label (`labelText`, kept floated by
/// the theme), an optional example as `hintText`, and this counter on every
/// field with a `maxLength`:
///
/// ```dart
/// TextFormField(
///   controller: _title,
///   maxLength: 120,
///   buildCounter: appFieldCounter,
///   decoration: InputDecoration(
///     labelText: strings.title,
///     hintText: strings.titleExample, // optional
///   ),
/// )
/// ```
///
/// A field without a visible label (search, the comment composer) keeps its
/// `hintText` alone.
Widget? appFieldCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) {
  if (!appFieldCounterVisible(
      currentLength: currentLength, maxLength: maxLength)) {
    return null;
  }
  final limit = maxLength!;
  final theme = Theme.of(context);
  final remaining = (limit - currentLength).clamp(0, limit);
  return Semantics(
    container: true,
    liveRegion: isFocused,
    child: Text(
      '$currentLength/$limit',
      semanticsLabel: MaterialLocalizations.of(context)
          .remainingTextFieldCharacterCount(remaining),
      style: theme.textTheme.bodySmall?.copyWith(
        color: currentLength > limit ? theme.colorScheme.error : null,
      ),
    ),
  );
}
