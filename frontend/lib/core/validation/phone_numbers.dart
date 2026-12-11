const uzbekPhoneFormat = '+998 XX XXX XXXX';
const invalidUzbekPhoneMessage =
    'Use Uzbekistan phone format: +998 XX XXX XXXX.';

String? normalizeDialablePhoneNumber(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty || RegExp(r'[A-Za-z]').hasMatch(trimmed)) {
    return null;
  }

  final hasInternationalPrefix = trimmed.startsWith('+');
  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 5 || digits.length > 15) {
    return null;
  }

  return hasInternationalPrefix ? '+$digits' : digits;
}

Uri? publicPhoneUri(String? value) {
  final dialable = normalizeDialablePhoneNumber(value);
  return dialable == null ? null : Uri(scheme: 'tel', path: dialable);
}

/// Accepts an Uzbekistan number as people type it (E2E-17): international (+998 90 777 11 22),
/// without the plus (998 90 777 11 22) or local, nine digits (90 777 11 22). Returns it in the
/// stored form `+998 XX XXX XXXX`, '' for an empty value, or null when it is not such a number.
String? normalizeUzbekPhoneNumber(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  if (RegExp(r'[A-Za-z]').hasMatch(trimmed)) {
    return null;
  }

  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  final String national;
  if (digits.length == 12 && digits.startsWith('998')) {
    national = digits.substring(3);
  } else if (digits.length == 9 && !trimmed.startsWith('+')) {
    national = digits;
  } else {
    return null;
  }

  return '+998 ${national.substring(0, 2)} ${national.substring(2, 5)} ${national.substring(5, 9)}';
}

bool isValidUzbekPhoneNumber(String value) {
  return normalizeUzbekPhoneNumber(value) != null;
}

String dialablePhoneNumber(String value) {
  return value.replaceAll(RegExp(r'\s+'), '');
}
