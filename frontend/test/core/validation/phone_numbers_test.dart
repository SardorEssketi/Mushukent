import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/validation/phone_numbers.dart';

void main() {
  test('accepts the international, no-plus and local forms (E2E-17)', () {
    for (final input in [
      '+998 90 777 11 22',
      '+998907771122',
      '998 90 777 11 22',
      '90 777 11 22',
      '907771122',
      '(90) 777-11-22',
    ]) {
      expect(normalizeUzbekPhoneNumber(input), '+998 90 777 1122',
          reason: input);
    }
  });

  test('rejects numbers that are not from Uzbekistan or are incomplete', () {
    for (final input in [
      '+7 912 345 67 89',
      '+90 777 11 22',
      '90 777 11 2',
      '998 90 777 11 2',
      '+998 90 777 11 223',
      'call me',
    ]) {
      expect(normalizeUzbekPhoneNumber(input), isNull, reason: input);
    }
  });

  test('an empty field stays empty', () {
    expect(normalizeUzbekPhoneNumber('   '), '');
  });
}
