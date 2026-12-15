import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A search-and-replace once left U+0001 in place of letters in Uzbek words
/// ("maʼlumot", "eʼlon"), which the app drew as an empty box.
void main() {
  test('no source file contains a stray control character', () {
    final control = RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (control.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
