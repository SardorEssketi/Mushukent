// Source files carry no invisible control characters. A bulk replacement once
// wrote U+0001 instead of the letter before an Uzbek ʼ; it is invisible in
// most editors.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib sources have no control characters', () {
    final control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
    final found = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (control.hasMatch(lines[i])) found.add('${file.path}:${i + 1}');
      }
    }
    expect(found, isEmpty);
  });
}
